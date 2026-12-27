import { BadRequestException } from '@nestjs/common';
import { isUuid } from '../tenancy/types';
import { normalizeSignInEmail } from '../auth/sign-in-email';

const evidencePurposes = ['receipt_photo', 'piece_photo', 'damage_photo', 'carton_label', 'customer_mark', 'supplier_receipt', 'supplier_invoice'] as const;
const currencies = new Set(Intl.supportedValuesOf('currency'));

export function requestedEvidence(value: unknown): string[] | undefined {
  if (value === undefined) return undefined;
  if (!Array.isArray(value) || value.length > evidencePurposes.length ||
      value.some(purpose => !evidencePurposes.includes(purpose))) {
    throw new BadRequestException('requiredEvidence must contain supported receipt evidence purposes');
  }
  return [...new Set<string>(value)].sort();
}

export function approvalDetails(value: unknown, direct: boolean) {
  const input = fields(value, [
    'customerName', 'customerEmail', 'whatsAppNumber', 'sender', 'recipient', 'receivingArea', 'shippingMark', 'customerNotes', 'pricing', ...(direct ? ['lineDetails'] : []),
  ]);
  const email = input.customerEmail == null || input.customerEmail === '' ? null : normalizeSignInEmail(input.customerEmail);
  if (!email && input.customerEmail != null && input.customerEmail !== '') {
    throw new BadRequestException('Enter a valid customer email or leave it blank');
  }
  const whatsAppNumber = (email || direct) && (input.whatsAppNumber == null || input.whatsAppNumber === '') ? '' :
    text(input.whatsAppNumber, 'whatsAppNumber');
  if (whatsAppNumber && !/^\+[1-9]\d{6,14}$/.test(whatsAppNumber)) {
    throw new BadRequestException('whatsAppNumber must use international E.164 format');
  }
  const logistics = (key: string) => direct && (input[key] == null || input[key] === '') ? '' : text(input[key], key);
  return {
    ...(input.lineDetails === undefined ? {} : { lineDetails: voucherLines(input.lineDetails) }),
    // Preserve the old serialized approval input for replay when the optional field was omitted.
    ...(input.customerEmail !== undefined && { customerEmail: email }),
    customerName: text(input.customerName, 'customerName'), whatsAppNumber,
    sender: logistics('sender'), recipient: logistics('recipient'),
    receivingArea: logistics('receivingArea'), shippingMark: logistics('shippingMark'),
    customerNotes: input.customerNotes == null || input.customerNotes === '' ? null : text(input.customerNotes, 'customerNotes', 2000),
    pricing: pricing(input.pricing),
  };
}

export type ApprovalDetails = ReturnType<typeof approvalDetails>;

function voucherLines(value: unknown) {
  if (!Array.isArray(value) || value.length > 250) throw new BadRequestException('Invalid approval line details');
  const ids = new Set<string>();
  return value.map(entry => {
    const line = fields(entry, ['receiptLineId', 'description', 'customerNote']);
    if (!isUuid(line.receiptLineId)) throw new BadRequestException('Voucher row requires a receipt line ID');
    const receiptLineId = line.receiptLineId.toLowerCase();
    if (ids.has(receiptLineId)) throw new BadRequestException('Duplicate voucher row');
    ids.add(receiptLineId);
    return { receiptLineId, description: line.description == null ? null : text(line.description, 'description', 2000),
      customerNote: line.customerNote == null || line.customerNote === '' ? null : text(line.customerNote, 'customerNote', 2000) };
  });
}

function pricing(value: unknown) {
  const input = fields(value, ['decision', 'currency', 'ratePerCbm']);
  if (input.decision === 'unpriced') {
    if (input.currency != null || input.ratePerCbm != null) {
      throw new BadRequestException('Unpriced approvals must leave the currency and rate blank');
    }
    return { decision: 'unpriced' as const, currency: null, ratePerCbm: null };
  }
  if (input.decision !== 'priced') throw new BadRequestException('Pricing decision must be priced or unpriced');
  if (typeof input.currency !== 'string' || !currencies.has(input.currency)) {
    throw new BadRequestException('A supported ISO currency code is required');
  }
  if (typeof input.ratePerCbm !== 'string' || !/^\d{1,9}(\.\d{1,4})?$/.test(input.ratePerCbm) || Number(input.ratePerCbm) <= 0) {
    throw new BadRequestException('ratePerCbm must be a positive decimal string with at most four decimal places');
  }
  const [whole, decimal = ''] = input.ratePerCbm.split('.');
  return { decision: 'priced' as const, currency: input.currency, ratePerCbm: `${BigInt(whole)}.${decimal.padEnd(4, '0')}` };
}

function text(value: unknown, label: string, max = 200): string {
  if (typeof value !== 'string' || !value.trim() || value.trim().length > max || value.includes('\0')) {
    throw new BadRequestException(`${label} must contain between 1 and ${max} characters`);
  }
  return value.trim();
}

function fields(value: unknown, allowed: string[]): Record<string, unknown> {
  if (typeof value !== 'object' || !value || Array.isArray(value) ||
      Object.keys(value).some(key => !allowed.includes(key))) {
    throw new BadRequestException('Invalid approval or pricing fields');
  }
  return value as Record<string, unknown>;
}
