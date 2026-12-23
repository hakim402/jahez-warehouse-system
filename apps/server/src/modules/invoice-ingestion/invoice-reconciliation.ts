import { BadRequestException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { formatMoney, lineAmountInCents, MAX_QUANTITY, optionalDate, parseMoney } from '../orders/order-values';
import { DraftField, InvoiceDraft, InvoiceSource, invoiceSourceFields } from './ingestion.types';

type Issue = { code: string; blocking: boolean; line?: number };

export function purchaseInvoice(kind: unknown, sourceType: unknown) {
  return kind === 'purchase' && sourceType !== 'delivery_note';
}

function sourceValue(field?: DraftField): string | number | null {
  const value = field?.value;
  return field?.source !== 'trader' && (typeof value === 'string' || typeof value === 'number') ? value : null;
}

export function invoiceSource(draft: InvoiceDraft): InvoiceSource {
  // For older drafts an edited value is not evidence of what was on the invoice.
  return draft.invoiceSource ?? {
    ...Object.fromEntries(invoiceSourceFields.map(key => [key, sourceValue(draft.header?.[key])])),
    lineAmounts: (draft.lines ?? []).map(line => sourceValue(line.amount)),
  } as InvoiceSource;
}

export function reconcilePurchase(draft: InvoiceDraft) {
  const source = invoiceSource(draft);
  const issues: Issue[] = [];
  const add = (code: string, blocking = false, line?: number) =>
    issues.push(line === undefined ? { code, blocking } : { code, blocking, line });
  const header = draft.header;

  function money(value: unknown, scale: 2 | 4, invalid: string, blocking: boolean, line?: number) {
    try {
      const negative = (invalid === 'invalid_balance' || invalid === 'invalid_source_balance') && String(value).trim().startsWith('-');
      const units = parseMoney(negative ? String(value).trim().slice(1) : value, scale, 'Invoice amount');
      return units === null ? null : negative ? -units : units;
    } catch (error) {
      if (!(error instanceof BadRequestException)) throw error;
      add(invalid, blocking, line);
      return null;
    }
  }

  function date(value: unknown, invalid: string) {
    try { return optionalDate(value); }
    catch (error) {
      if (!(error instanceof BadRequestException)) throw error;
      add(invalid, true);
      return null;
    }
  }

  function currencyString(value: bigint | null, overflow: string, line?: number) {
    if (value === null) return null;
    try {
      const decimal = formatMoney(value < 0n ? -value : value, 2, 'Invoice amount');
      return value < 0n ? '-' + decimal : decimal;
    } catch (error) {
      if (!(error instanceof BadRequestException)) throw error;
      add(overflow, true, line);
      return null;
    }
  }

  const deposit = money(header?.deposit?.value, 2, 'invalid_deposit', true);
  const freight = money(header?.freight?.value, 2, 'invalid_freight', true);
  const balance = money(header?.balance?.value, 2, 'invalid_balance', true);
  const sourceBalance = source.balance === header?.balance?.value ? balance : money(source.balance, 2, 'invalid_source_balance', false);
  const sourceTotal = money(source.totalAmount, 2, 'invalid_source_total', false);
  const orderDate = date(header?.orderDate?.value, 'invalid_order_date');
  const expectedDate = date(header?.expectedDate?.value, 'invalid_delivery_date');
  const depositDate = date(header?.depositDate?.value, 'invalid_deposit_date');
  if (deposit === null && !issues.some(issue => issue.code === 'invalid_deposit')) add('missing_deposit');
  if (!expectedDate && !issues.some(issue => issue.code === 'invalid_delivery_date')) add('missing_delivery_date');
  if (expectedDate && orderDate && expectedDate < orderDate) add('delivery_before_order');
  if (expectedDate && depositDate && expectedDate < depositDate) add('delivery_before_deposit');
  for (const [key, reviewed] of [['deposit', deposit], ['freight', freight]] as const) {
    if (source[key] === header?.[key]?.value || issues.some(issue => issue.code === `invalid_${key}`)) continue;
    const declared = money(source[key], 2, `invalid_source_${key}`, false);
    if (declared !== null && declared !== reviewed) add(`${key}_mismatch`);
  }

  const amounts = (draft.lines ?? []).map((line, index) => {
    const priceValue: unknown = line.unitPrice?.value;
    const price = money(priceValue, 4, 'invalid_unit_price', true, index);
    const reviewed = money(line.amount?.value, 2, 'invalid_line_amount', priceValue == null || priceValue === '', index);
    const declared = source.lineAmounts[index] === line.amount?.value ? reviewed
      : money(source.lineAmounts[index], 2, 'invalid_line_amount', false, index);
    const cartons = Number(line.cartons?.value);
    const perCarton = Number(line.qtyPerCarton?.value);
    const validQuantity = Number.isSafeInteger(cartons) && cartons > 0 &&
      Number.isSafeInteger(perCarton) && perCarton > 0 && cartons * perCarton <= MAX_QUANTITY;
    const amount = !validQuantity || (price === null && priceValue != null && priceValue !== '')
      ? null : lineAmountInCents(cartons * perCarton, price, reviewed);
    if (amount !== null && [declared, reviewed].some(value => value !== null && value !== amount)) add('line_total_mismatch', false, index);
    return amount;
  });
  const total = amounts.length && amounts.every(amount => amount !== null)
    ? amounts.reduce<bigint>((running, amount) => running + (amount ?? 0n), 0n) : null;
  const paymentValid = !issues.some(issue => issue.blocking && ['invalid_deposit', 'invalid_freight'].includes(issue.code));
  const calculatedBalance = total === null || !paymentValid ? null : total - (deposit ?? 0n) + (freight ?? 0n);
  if (sourceTotal !== null && total !== null && sourceTotal !== total) add('invoice_total_mismatch');
  if (calculatedBalance !== null) {
    if (calculatedBalance < 0n) add('deposit_exceeds_payable');
    if ([balance, sourceBalance].some(value => value !== null && value !== calculatedBalance)) add('balance_mismatch');
  }
  const calculated = {
    totalAmount: currencyString(total, 'invoice_total_overflow'),
    deposit: currencyString(deposit, 'invoice_total_overflow'),
    freight: currencyString(freight, 'invoice_total_overflow'),
    balance: currencyString(calculatedBalance, 'invoice_total_overflow'),
    lineAmounts: amounts.map((amount, index) => currencyString(amount, 'line_total_overflow', index)),
  };
  const reviewKey = issues.some(issue => !issue.blocking) ? createHash('sha256')
    .update(JSON.stringify([issues, calculated, header?.balance?.value ?? null, orderDate, expectedDate, depositDate, header?.currency?.value ?? null]))
    .digest('hex') : null;
  return { source, calculated, issues, reviewKey, acknowledged: reviewKey !== null && draft.review?.reconciliationKey === reviewKey };
}
