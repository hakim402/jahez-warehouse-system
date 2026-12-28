import { useEffect, useRef, useState, type FormEvent } from 'react';
import { useMutation } from '@tanstack/react-query';
import { Check, FileText } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { internationalNumber } from '../../../shared/phone-number';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { productName } from '../../../shared/product-name';
import { RecordState } from '../../../shared/ui/RecordState';
import { partyName, useCatalog } from '../../catalog/catalog-api';
import type { OfficeFile } from '../../files/files-api';
import type { FullOrder } from '../../orders/order-api';
import type { ReceiptDetail } from '../receiving-api';
import { ApprovalChecks, approvalChecks } from './ApprovalChecks';
import { ApprovalConsent } from './ApprovalConsent';
import { ApprovedDelivery, DeliveryTotals } from './ApprovedDelivery';
import {
  approvalCurrencies, approvalRate, approveReceipt, deliveryTotals, useRefreshAfterApproval,
  type ApprovalCommand, type ApprovalInput, type VoucherContact,
} from './approval-api';
import type { ReceiptReview } from './review-api';
import { VoucherPreview } from './VoucherPreview';
import styles from './ReceiptApproval.module.css';

const contactFields = [
  ['customerName', 'approvalCustomerName'], ['whatsAppNumber', 'approvalNumber'], ['sender', 'approvalSender'],
  ['recipient', 'approvalRecipient'], ['receivingArea', 'approvalArea'], ['shippingMark', 'shippingMark'],
] as const;

type ApprovalProps = {
  review: ReceiptReview; scope: WarehouseScope; order?: FullOrder; receipt: ReceiptDetail; files?: OfficeFile[];
  canEdit: boolean; active: boolean; openIssue: (id: string) => void; openEvidence: () => void;
  reload: () => Promise<ReceiptReview>; refreshEvidence: () => void;
};

export function ReceiptApproval(props: ApprovalProps) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const { review, order } = props;
  const catalog = useCatalog();
  const direct = review.source === 'customer_delivery';
  const remaining = order?.lines.every(line => line.remainingUnits !== undefined)
    ? order.lines.reduce((sum, line) => sum + (line.remainingUnits ?? 0), 0) : null;
  if (review.stockState === 'posted') return <RecordState state="empty" message={t('approvalHistorical')} />;
  if (!catalog.data && !catalog.isError && review.stockState === 'held') return <RecordState state="loading" />;
  const parties = catalog.data?.parties ?? [];
  const customer = parties.find(party => party.id === (direct ? review.confirmedCustomerId : order?.customerId));
  const supplier = parties.find(party => party.id === order?.supplierId);
  const delivery = props.receipt.delivery;
  return <ApprovalWorkspace {...props} remaining={remaining} products={catalog.data?.products ?? []}
    initialContact={{
      customerEmail: customer?.email ?? '', customerName: partyName(customer, format.language) || delivery?.proposedCustomerName || '', whatsAppNumber: customer?.defaultWhatsAppNumber ?? '',
      sender: delivery?.sender ?? partyName(supplier, format.language), recipient: '',
      receivingArea: delivery?.receivingArea ?? props.scope.active.warehouse?.name ?? '',
      shippingMark: delivery?.shippingMark ?? customer?.shippingMark ?? '', customerNotes: '',
    }} />;
}

function ApprovalWorkspace({
  review, scope, receipt, files, active, canEdit, remaining, initialContact, products, reload, refreshEvidence, openIssue, openEvidence,
}: ApprovalProps & { remaining: number | null; initialContact: VoucherContact; products: NonNullable<ReturnType<typeof useCatalog>['data']>['products'] }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const refresh = useRefreshAfterApproval(scope, review);
  const [contactEdits, setContactEdits] = useState<Partial<VoucherContact>>({});
  const contact = { ...initialContact, ...contactEdits };
  const direct = review.source === 'customer_delivery';
  const [rowNotes, setRowNotes] = useState<Record<string, string>>({});
  const [pricing, setPricing] = useState<{ decision: '' | 'priced' | 'unpriced'; currency: string; rate: string }>({ decision: '', currency: '', rate: '' });
  const [base, setBase] = useState(review);
  const [view, setView] = useState<'form' | 'preview'>('form');
  const [attempt, setAttempt] = useState<ApprovalCommand>();
  const [acknowledged, setAcknowledged] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  const previewTrigger = useRef<HTMLButtonElement>(null);
  const previewFocus = useRef<HTMLDivElement>(null);
  const shouldFocusTrigger = useRef(false);
  useEffect(() => {
    if (view === 'preview') previewFocus.current?.focus();
    if (view === 'form' && shouldFocusTrigger.current) {
      previewTrigger.current?.focus();
      shouldFocusTrigger.current = false;
    }
  }, [view]);
  const submit = useMutation({
    mutationFn: (command: ApprovalCommand) => approveReceipt(review, command),
    onSuccess: () => { setAcknowledged(true); setAttempt(undefined); void refresh(); },
    onError: (error: unknown) => {
      if (error instanceof ApiError && error.status < 500 && ![408, 429].includes(error.status)) {
        setAttempt(undefined);
        if (error.details.code === 'REQUIRED_RECEIPT_EVIDENCE') refreshEvidence();
      }
    },
  });
  const reloadReview = useMutation({
    mutationFn: reload,
    onSuccess: current => { setBase(current); submit.reset(); refreshEvidence(); },
  });

  const errorCode = submit.error instanceof ApiError ? submit.error.details.code : undefined;
  const busy = submit.isPending || reloadReview.isPending;
  const replay = Boolean(attempt && submit.isError);
  const stale = !attempt && (base.revision !== review.revision || errorCode === 'STALE_REVIEW');
  const lines = base.actualRevisions.at(-1)?.lines ?? [];
  const totals = deliveryTotals(lines);
  const checks = approvalChecks(base, files);
  const ready = checks.evidenceReady && !checks.customerMissing && !checks.issues.length && !checks.missing.length && !checks.unexpected.length && lines.length > 0;
  const number = contact.whatsAppNumber.trim();
  const customerEmail = contact.customerEmail?.trim() ?? '';
  const emailInvalid = Boolean(customerEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/u.test(customerEmail));
  const numberInvalid = number ? !internationalNumber.test(number) : !direct && (!customerEmail || emailInvalid);
  const price = Number(pricing.rate);
  const validRate = approvalRate.test(pricing.rate) && price > 0;
  const knownCbm = totals.cbm !== null;
  const priced = pricing.decision === 'priced';
  const validPricing = pricing.decision === 'unpriced' || priced && approvalCurrencies.includes(pricing.currency) && validRate && knownCbm;
  const requiredField = (key: typeof contactFields[number][0]) =>
    key === 'customerName' || !direct && (key !== 'whatsAppNumber' || !customerEmail);
  const invalidField = (key: typeof contactFields[number][0]) =>
    key === 'whatsAppNumber' ? numberInvalid : requiredField(key) && !contact[key].trim();
  const invalidContact = contactFields.some(([key]) => invalidField(key));
  const estimatedTotal = priced && knownCbm && validRate ? totals.cbm! * price : null;
  const charges = priced && pricing.currency && estimatedTotal !== null
    ? { rate: pricing.currency + ' ' + pricing.rate, estimate: pricing.currency + ' ' + format.amount(estimatedTotal) } : undefined;

  if (!attempt && (acknowledged || review.stockState === 'released')) {
    return <ApprovedDelivery review={review} scope={scope} remaining={remaining} active={active} />;
  }
  if (!canEdit) return <RecordState state="empty" message={t('approvalAssignedOnly')} />;

  function approve(event: FormEvent) {
    event.preventDefault();
    if (busy) return;
    if (attempt) { submit.mutate(attempt); return; }
    setSubmitted(true);
    if (stale || !ready || invalidContact || emailInvalid || !validPricing) return;
    const approval: ApprovalInput = {
      customerEmail: customerEmail || null, customerName: contact.customerName.trim(), whatsAppNumber: number, sender: contact.sender.trim(),
      recipient: contact.recipient.trim(), receivingArea: contact.receivingArea.trim(),
      shippingMark: contact.shippingMark.trim(), customerNotes: contact.customerNotes.trim(),
      ...(direct ? { lineDetails: lines.flatMap(line => {
        const customerNote = rowNotes[line.receiptLineId]?.trim();
        return customerNote ? [{ receiptLineId: line.receiptLineId, customerNote }] : [];
      }) } : {}),
      pricing: priced ? { decision: 'priced', currency: pricing.currency, ratePerCbm: pricing.rate } : { decision: 'unpriced' },
    };
    const command = { approval, expectedRevision: base.revision, clientOperationId: crypto.randomUUID() };
    setAttempt(command);
    submit.mutate(command);
  }

  if (view === 'preview') return <div tabIndex={-1} ref={previewFocus}>
    <VoucherPreview receiptNo={receipt.receiptNo} arrivedAt={review.arrivedAt} contact={contact} lines={lines}
      products={products} direct={direct} rowNotes={rowNotes} charges={charges} unpriced={pricing.decision === 'unpriced'}
      close={() => { shouldFocusTrigger.current = true; setView('form'); }} />
  </div>;

  const locked = busy || Boolean(attempt);
  return <form noValidate className={styles.stack} onSubmit={approve}>
    {stale && <div className={styles.alert} role="alert"><strong>{t('reviewDraftStale')}</strong><p>{t('reviewDraftPreserved')}</p>
      <button type="button" className="button" disabled={busy} onClick={() => reloadReview.mutate()}>{t('reviewReloadLatest')}</button>
    </div>}
    {reloadReview.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
    {replay && <p className={styles.alert} role="alert">{t('approvalReplayMessage')}</p>}
    {submit.isError && !replay && !stale && <p className={styles.alert} role="alert">{
      errorCode === 'REQUIRED_RECEIPT_EVIDENCE' ? t('approvalEvidenceServer') :
        errorCode === 'CUSTOMER_REQUIRED' ? t('directConfirmCustomer') :
        errorCode === 'GOODS_IDENTITY_REQUIRED' ? t('directGoodsMapping') :
        errorCode === 'APPROVAL_CBM_REQUIRED' ? t('approvalCbmRequired') :
          submit.error instanceof ApiError && [403, 404].includes(submit.error.status) ? t('approvalAssignedOnly') : t('approvalError')
    }</p>}
    {submitted && (invalidContact || emailInvalid || !validPricing) && <p className="field-error" role="alert">{t('approvalCheckFields')}</p>}
    {lines.some(line => line.unexpectedKind) && <section className={'surface workspace-panel ' + styles.panel}>
      <h2>{t('approvalToRelease')}</h2>
      <div className="table-scroll" tabIndex={0} role="region" aria-label={t('approvalToRelease')}><table className="records-table">
        <thead><tr><th scope="col">{t('product')}</th><th scope="col">{t('reviewStatus')}</th><th scope="col">{t('cartons')}</th><th scope="col">{t('reviewTotalPieces')}</th></tr></thead>
        <tbody>{lines.map(line => <tr key={line.receiptLineId}><th scope="row"><bdi>{productName(products.find(item => item.id === line.productId), format.language) || line.observedName || line.modelNo}</bdi></th>
          <td>{t(!line.unexpectedKind ? 'unexpectedOrdered' : !line.productId || line.disposition !== 'accepted' ? 'unexpectedApprovalBlocked' : 'unexpectedSeparateStock')}</td>
          <td>{format.quantity(line.cartons)}</td><td>{format.quantity(line.totalUnits)}</td></tr>)}</tbody>
      </table></div>
      <h3>{t('unexpectedOrderBalance')}</h3>
      {remaining !== null && <p>{t('approvalPiecesOpen', { pieces: format.quantity(remaining) })}</p>}
      <p className="secondary-line">{t('unexpectedSeparate')}</p>
    </section>}
    <div className={styles.columns}>
      <div className={styles.stack}>
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('approvalCustomerDetails')}</h2>
          <div className={styles.fields}>
            {contactFields.map(([key, label]) => <LabeledField key={key} label={t(label)} error={submitted &&
              invalidField(key)
              ? t(key === 'whatsAppNumber' ? 'approvalNumberError' : 'required') : undefined}>
              {attrs => <input {...attrs} value={contact[key]} required={requiredField(key)} maxLength={key === 'whatsAppNumber' ? 16 : 200}
                type={key === 'whatsAppNumber' ? 'tel' : 'text'} dir={key === 'whatsAppNumber' ? 'ltr' : 'auto'} disabled={locked}
                onChange={event => setContactEdits({ ...contactEdits, [key]: event.target.value })} />}
            </LabeledField>)}
            <LabeledField label={t('approvalCustomerEmail')} hint={t(direct ? 'optional' : 'approvalCustomerEmailHelp')}
              error={submitted && emailInvalid ? t('approvalCheckFields') : undefined}>
              {attrs => <input {...attrs} type="email" dir="ltr" maxLength={254} value={contact.customerEmail ?? ''}
                disabled={locked} onChange={event => setContactEdits({ ...contactEdits, customerEmail: event.target.value })} />}
            </LabeledField>
            <div className={styles.wide}><LabeledField label={t('approvalCustomerNotes')} hint={t('optional')}>
              {attrs => <textarea {...attrs} value={contact.customerNotes} maxLength={2000} rows={2} disabled={locked}
                onChange={event => setContactEdits({ ...contactEdits, customerNotes: event.target.value })} />}
            </LabeledField></div>
          </div>
        </section>
        {direct && <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('directRowNotes')}</h2>
          {lines.map(line => <LabeledField key={line.receiptLineId} label={line.observedName || t('product')} hint={t('optional')}>
            {attrs => <textarea {...attrs} rows={2} maxLength={2000} disabled={locked}
              value={rowNotes[line.receiptLineId] ?? ''}
              onChange={event => setRowNotes({ ...rowNotes, [line.receiptLineId]: event.target.value })} />}
          </LabeledField>)}
        </section>}
        {!direct && number && <ApprovalConsent review={review} number={number} customer={contact.customerName} active={active} canRecord={!locked} />}
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('approvalCharges')}</h2>
          <fieldset className={styles.choices} disabled={locked}>
            <legend className="sr-only">{t('approvalCharges')}</legend>
            {(['priced', 'unpriced'] as const).map(decision => <label key={decision}>
              <input type="radio" name="approval-price" checked={pricing.decision === decision}
                onChange={() => setPricing({ ...pricing, decision })} />{t('approvalPrice_' + decision)}
            </label>)}
          </fieldset>
          {priced && <>
            <div className={styles.fields}>
              <LabeledField control="native" label={t('currency')} error={submitted && !pricing.currency ? t('required') : undefined}>
                {attrs => <select {...attrs} value={pricing.currency} required disabled={locked}
                  onChange={event => setPricing({ ...pricing, currency: event.target.value })}>
                  <option value="">{t('approvalSelectCurrency')}</option>
                  {approvalCurrencies.map(currency => <option key={currency} value={currency}>{currency}</option>)}
                </select>}
              </LabeledField>
              <LabeledField label={t('approvalRate')} error={submitted && !validRate ? t('approvalRateError') : undefined}>
                {attrs => <input {...attrs} value={pricing.rate} inputMode="decimal" dir="ltr" maxLength={14} required disabled={locked}
                  onChange={event => setPricing({ ...pricing, rate: event.target.value })} />}
              </LabeledField>
            </div>
            {!knownCbm && <p className={styles.alert}>{t('approvalCbmRequired')}</p>}
            {charges && <div className={styles.estimate}><span>{t('approvalEstimate')}</span><strong><bdi>{charges.estimate}</bdi></strong></div>}
          </>}
        </section>
      </div>
      <aside className={styles.stack}>
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('approvalToRelease')}</h2><DeliveryTotals {...totals} />
          {remaining !== null && remaining > 0 && <p className="secondary-line">{t('approvalPiecesOpen', { pieces: format.quantity(remaining) })}</p>}
        </section>
        <ApprovalChecks checks={checks} revision={base.revision} openIssue={openIssue} openEvidence={openEvidence}>
          <button type="submit" className="button button-primary" disabled={busy || !replay && (!ready || stale || priced && !knownCbm)}>
            <Check size={16} aria-hidden="true" />{t(submit.isPending ? 'saving' : replay ? 'approvalRetry' : 'approvalRelease')}
          </button>
        </ApprovalChecks>
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('approvalVoucher')}</h2>
          <button type="button" ref={previewTrigger} className="button" disabled={locked} onClick={() => setView('preview')}>
            <FileText size={16} aria-hidden="true" />{t('approvalVoucherPreview')}
          </button>
        </section>
      </aside>
    </div>
  </form>;
}
