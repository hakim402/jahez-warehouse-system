import { useMutation } from '@tanstack/react-query';
import { ContactRound, Search } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { useRecordFormat } from '../../../shared/format-record';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { partyName, useCatalog } from '../../catalog/catalog-api';
import { CatalogEditor } from '../../catalog/pages/catalog/CatalogEditor';
import type { ReceiptDetail } from '../receiving-api';
import { confirmReceiptCustomer, useRefreshReviews, type ReceiptReview } from './review-api';
import styles from './ReviewDetail.module.css';

export function DeliveryCustomer({ review, delivery, canEdit, reload }: {
  review: ReceiptReview; delivery: ReceiptDetail['delivery']; canEdit: boolean; reload: () => Promise<ReceiptReview>;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const catalog = useCatalog();
  const refresh = useRefreshReviews();
  const [mode, setMode] = useState<'match' | 'create'>();
  const [search, setSearch] = useState('');
  const [customerId, select] = useState('');
  const [base, setBase] = useState(review.revision);
  const [attempt, setAttempt] = useState<Parameters<typeof confirmReceiptCustomer>[1]>();
  const save = useMutation({
    mutationFn: (command: NonNullable<typeof attempt>) => confirmReceiptCustomer(review, command),
    onSuccess: async () => { await refresh(); setAttempt(undefined); setMode(undefined); },
    onError: error => {
      if (error instanceof ApiError && error.status < 500 && ![408, 429].includes(error.status)) setAttempt(undefined);
    },
  });
  const reconcile = useMutation({ mutationFn: reload, onSuccess: current => { setBase(current.revision); save.reset(); } });
  const customers = catalog.data?.parties.filter(party => party.type === 'customer') ?? [];
  const reported = customers.find(party => party.id === delivery?.customerId);
  const confirmed = customers.find(party => party.id === review.confirmedCustomerId);
  const reportedName = delivery?.proposedCustomerName || partyName(reported, format.language) || t('reviewNotObserved');
  const confirmedName = partyName(confirmed, format.language);
  const stale = !attempt && (base !== review.revision ||
    save.error instanceof ApiError && save.error.details.code === 'STALE_REVIEW');
  const busy = save.isPending || reconcile.isPending;
  const locked = busy || Boolean(attempt);
  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy || stale || !customerId || review.stockState !== 'held') return;
    const command = attempt ?? { customerId, expectedRevision: base, clientOperationId: crypto.randomUUID() };
    setAttempt(command);
    save.mutate(command);
  }
  return <section className={styles.panel}>
    <div className={styles.panelHeading}><h2 className={styles.deliveryHeading}>
      <span className={styles.itemIcon}><ContactRound size={18} aria-hidden="true" /></span>{t('directCustomerMatch')}
    </h2>
      {canEdit && review.stockState === 'held' && <button className={review.confirmedCustomerId ? "button" : "button button-primary"} type="button" onClick={() => {
        setBase(review.revision); select(review.confirmedCustomerId ?? delivery?.customerId ?? '');
        setSearch(''); save.reset(); setMode('match');
      }}>{t('directConfirmCustomer')}</button>}
    </div>
    <dl className={styles.deliveryFields}>
      <div><dt>{t('directReportedCustomer')}</dt><dd><bdi>{reportedName}</bdi></dd></div>
      <div><dt>{t('directStockCustomer')}</dt><dd className={!review.confirmedCustomerId ? styles.pending : undefined}>
        <bdi>{confirmedName || t(review.confirmedCustomerId ? 'reviewNotObserved' : 'directCustomerPending')}</bdi></dd></div>
      {([['sender', 'approvalSender'], ['carrier', 'directCarrier'], ['trackingReference', 'directTracking']] as const).map(([key, label]) =>
        delivery?.[key] && <div key={key}><dt>{t(label)}</dt><dd><bdi>{delivery[key]}</bdi></dd></div>)}
    </dl>
    {mode === 'match' && <OfficeDialog icon={ContactRound} className={styles.deliveryDialog} title={t('directConfirmCustomer')}
      busy={busy} closeDisabled={locked} onClose={() => setMode(undefined)}>
      <form onSubmit={submit}>
        <div className="office-dialog-body">
          <dl className={styles.matchContext}><div><dt>{t('directReportedCustomer')}</dt><dd><bdi>{reportedName}</bdi></dd></div>
            {delivery?.shippingMark && <div><dt>{t('shippingMark')}</dt><dd><bdi>{delivery.shippingMark}</bdi></dd></div>}
          </dl>
          <LabeledField label={t('directSearchCustomers')} icon={Search} placeholder={t('directCustomerSearchHint')}>
            {attrs => <input {...attrs} value={search} dir="auto" disabled={locked} onChange={event => setSearch(event.target.value)} />}
          </LabeledField>
          <LabeledField control="native" label={t('customer')}>{attrs => <select {...attrs} required value={customerId}
            disabled={locked || !catalog.data || catalog.isError} onChange={event => select(event.target.value)}>
            <option value="">{t('directChooseCustomer')}</option>
            {customers.filter(party => party.id === customerId ||
              [party.name, party.nameCn, party.shippingMark].some(value => value?.toLocaleLowerCase().includes(search.trim().toLocaleLowerCase())))
              .map(party => <option key={party.id} value={party.id}>{partyName(party, format.language)}{party.shippingMark ? ' · ' + party.shippingMark : ''}</option>)}
          </select>}</LabeledField>
          {catalog.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
          {stale && <p role="alert">{t('reviewDraftPreserved')} <button className="button" type="button" disabled={busy}
            onClick={() => reconcile.mutate()}>{t('reviewReloadLatest')}</button></p>}
          {reconcile.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
          {save.isError && !stale && <p className="field-error" role="alert">{t(attempt ? 'unexpectedReplay' : 'approvalError')}</p>}
        </div>
        <div className="office-dialog-actions">
          <button className={styles.addCustomer + ' button'} type="button" disabled={locked} onClick={() => setMode('create')}>{t('addCustomer')}</button>
          <button className="button" type="button" disabled={locked} onClick={() => setMode(undefined)}>{t('cancel')}</button>
          <button className="button button-primary" type="submit" disabled={busy || stale || (!attempt && (!customerId || !catalog.data || catalog.isError))}>
            {t(attempt ? 'retry' : 'directConfirmCustomer')}
          </button>
        </div>
      </form>
    </OfficeDialog>}
    {mode === 'create' && <CatalogEditor editor={{ kind: 'customer' }} queryKey={catalog.queryKey}
      onClose={() => setMode('match')} onSaved={record => select(record.id)}
      initialFields={{ name: delivery?.proposedCustomerName ?? '', shippingMark: delivery?.shippingMark ?? '' }} />}
  </section>;
}
