import { useRef, useState, type FormEvent } from 'react';
import { ArrowRight, Building2, FileSpreadsheet, Plus, UsersRound } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { officeLanguage } from '../../../app/i18n';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { QueryState } from '../../../shared/ui/QueryState';
import { partyName, useParties } from '../../catalog/catalog-api';
import { useOrders } from '../../orders/order-api';
import { useApprovedReceiptOptions } from '../receipt-options';
import { useEnqueueExport } from '../exports-api';
import { reportDefinitions, reportFilters, builderReportKinds, type ReportFilters, type ReportKind } from '../report-types';
import styles from '../pages/ReportsPage.module.css';

export function ReportBuilder({ scope, initialKind, initialFilters, onGenerated }: {
  scope: WarehouseScope;
  onGenerated: () => void;
  initialKind: ReportKind;
  initialFilters: ReportFilters;
}) {
  const { t, i18n } = useTranslation();
  const writer = useEnqueueExport(scope);
  const [kind, setKind] = useState(initialKind);
  const [draft, setDraft] = useState(initialFilters);
  const [error, setError] = useState<string>();
  const [busy, setBusy] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  const submitting = useRef(false);
  const fields: readonly (keyof ReportFilters)[] = reportDefinitions[kind].fields;
  const filters = reportFilters(kind, draft);
  const parties = useParties();
  const orders = useOrders(scope, fields.includes('orderId'));
  const receipts = useApprovedReceiptOptions(scope, fields.includes('receiptId'), initialFilters.receiptId);
  const validReceipt = receipts.options.some(receipt => receipt.id === filters.receiptId);
  const invalidDate = Boolean(filters.from && filters.to && filters.from > filters.to);
  const validOrder = Boolean(orders.data?.some(order => order.id === filters.orderId));
  const language = officeLanguage(i18n.resolvedLanguage);

  function change(field: keyof ReportFilters, value: string) {
    setDraft(current => ({ ...current, [field]: value }));
    setSubmitted(false);
    setError(undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (submitting.current || !scope.warehouseId || invalidDate) return;
    if ((kind === 'purchase_order' || filters.orderId) && !validOrder) {
      setError('reportChooseOrder');
      return;
    }
    if (fields.includes('receiptId') && !validReceipt) {
      setError('reportChooseReceipt');
      return;
    }
    submitting.current = true;
    setBusy(true);
    setSubmitted(false);
    setError(undefined);
    try {
      await writer.mutateAsync({ kind, filters });
      setSubmitted(true);
      onGenerated();
    } catch (failure) {
      setError(failure instanceof ApiError && failure.status === 403 ? 'restricted' : 'reportSubmitError');
    } finally {
      submitting.current = false;
      setBusy(false);
    }
  }

  return <section className={'surface ' + styles.builder}>
    <h2>{t('reportBuilder')}</h2>
    <form onSubmit={submit} noValidate>
      <fieldset className={styles.fields} disabled={busy}>
        <LabeledField control="custom" label={t('reportType')}>
          {({ id }) => <div className={styles.picker}><FileSpreadsheet size={16} aria-hidden="true" /><FilterSelect id={id} label={t('reportType')} value={kind} onChange={value => {
            if (!builderReportKinds.some(kind => kind === value)) return;
            const next = value as ReportKind;
            setKind(next);
            setDraft(current => reportFilters(next, current));
            setError(undefined);
            setSubmitted(false);
          }} options={builderReportKinds.map(value => ({ value, label: t(reportDefinitions[value].label) }))} /></div>}
        </LabeledField>
        {fields.includes('from') && <div className={styles.datePair}>
          {(['from', 'to'] as const).map(field =>
            <LabeledField control="custom" key={field} label={t(field === 'from' ? 'fromDate' : 'toDate')}
              error={invalidDate && field === 'to' ? t('dateRangeInvalid') : undefined}>
              {props => <input {...props} type="date" value={draft[field] ?? ''}
                max={field === 'from' ? draft.to || undefined : undefined} min={field === 'to' ? draft.from || undefined : undefined}
                onChange={event => change(field, event.target.value)} />}
            </LabeledField>)}
          <ArrowRight className={styles.rangeArrow} size={14} aria-hidden="true" />
        </div>}
        {(['customer', 'supplier'] as const).map(role => {
          const field = role === 'customer' ? 'customerId' : 'supplierId';
          if (!fields.includes(field)) return null;
          const options = parties.data?.filter(party => party.type === role).map(party => ({
            value: party.id,
            label: [partyName(party, language), party.shippingMark].filter(Boolean).join(' · '),
          })) ?? [];
          const partyId = draft[field] ?? '';
          if (partyId && !options.some(option => option.value === partyId)) options.unshift({ value: partyId, label: partyId });
          const PartyIcon = role === 'customer' ? UsersRound : Building2;
          return <LabeledField control="custom" key={field} label={t(role)}>
            {({ id }) => <div className={styles.picker}><PartyIcon size={16} aria-hidden="true" />
              <FilterSelect id={id} label={t(role)} value={partyId} onChange={value => change(field, value)}
                options={[{ value: '', label: t(role === 'customer' ? 'allCustomers' : 'allSuppliers') }, ...options]} />
            </div>}
          </LabeledField>;
        })}
        {fields.includes('status') && <LabeledField control="custom" label={t('status')}>
          {props => <select {...props} value={draft.status ?? ''} onChange={event => change('status', event.target.value)}>
            <option value="">{t('allStatuses')}</option>
            {['new', 'under_review', 'returned', 'resolved', 'approved'].map(status =>
              <option key={status} value={status}>{t('reviewFilter_' + status)}</option>)}
          </select>}
        </LabeledField>}
        {fields.includes('orderId') && <LabeledField control="custom" label={t('reportOrder')}>
          {props => <select {...props} required={kind === 'purchase_order'} value={draft.orderId ?? ''}
            onChange={event => change('orderId', event.target.value)}>
            <option value="">{t(kind === 'purchase_order' ? 'reportChooseOrder' : 'reportAllOrders')}</option>
            {draft.orderId && !validOrder && <option value={draft.orderId}>{draft.orderId}</option>}
            {orders.data?.map(order => <option key={order.id} value={order.id}>{order.orderNo}</option>)}
          </select>}
        </LabeledField>}
        {fields.includes('receiptId') && <LabeledField control="custom" label={t('reportReceipt')}>
          {props => <select {...props} required value={validReceipt ? draft.receiptId : ''}
            onChange={event => change('receiptId', event.target.value)}>
            <option value="">{t('reportChooseReceipt')}</option>
            {receipts.options.map(receipt => <option key={receipt.id} value={receipt.id}>{receipt.label}</option>)}
          </select>}
        </LabeledField>}
        <button className="button button-primary" disabled={busy || invalidDate || Boolean((kind === 'purchase_order' || filters.orderId) && !validOrder)
          || fields.includes('receiptId') && !validReceipt}>
          <Plus size={16} aria-hidden="true" />{t(busy ? 'reportSubmitting' : 'reportGenerate')}
        </button>
      </fieldset>
      {fields.some(field => field === 'customerId' || field === 'supplierId') && parties.isError &&
        <QueryState query={parties}>{null}</QueryState>}
      {fields.includes('orderId') && <QueryState query={orders}>{null}</QueryState>}
      {fields.includes('receiptId') && <>
        {receipts.loading && <p role="status">{t('loadingRecords')}</p>}
        {receipts.error && <button type="button" className="button" onClick={() => void receipts.retry()}>{t('retry')}</button>}
        {receipts.next && <button type="button" className="button" disabled={receipts.loadingMore} onClick={() => void receipts.loadMore()}>
          {t('reportOlderReceipts')}
        </button>}
        {!receipts.loading && !receipts.error && !receipts.next && receipts.options.length === 0 && <p>{t('reportNoApprovedReceipts')}</p>}
      </>}
      <p className="muted-text">{t('reportScopeNote')}</p>
      {error && <p className="field-error" role="alert">{t(error)}</p>}
      {submitted && <p role="status">{t('reportSubmitted')}</p>}
    </form>
  </section>;
}
