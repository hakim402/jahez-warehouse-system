import { History, Package, Paperclip, Search } from 'lucide-react';
import { useState, type FormEvent, type ReactNode } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { useRecordFormat } from '../../../shared/format-record';
import { productName } from '../../../shared/product-name';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { ProductPhoto } from '../../../shared/ui/ProductPhoto';
import { useProducts } from '../../catalog/catalog-api';
import { identifyReceiptProduct, useRefreshReviews, type ActualReviewLine, type IdentityCommand, type ReceiptReview } from './review-api';
import styles from './ReviewDetail.module.css';

export function UnexpectedProducts({ review, canEdit, reload, openIssue, openEvidence, returnLine, submission }: {
  review: ReceiptReview; canEdit: boolean; reload: () => Promise<ReceiptReview>;
  openIssue: (id: string) => void; openEvidence: (lineId?: string) => void; returnLine?: (id: string) => void; submission?: ReactNode;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const products = useProducts();
  const refresh = useRefreshReviews();
  const [selected, setSelected] = useState<ActualReviewLine>();
  const direct = review.source === 'customer_delivery';
  const latest = review.actualRevisions.at(-1);
  const lines = latest?.lines.filter(line => line.unexpectedKind || line.deliveryGoods) ?? [];
  if (!lines.length) return null;
  return <section className={styles.panel + (direct ? ' ' + styles.goodsPanel : '')} aria-label={t(direct ? 'directGoodsMapping' : 'unexpectedProducts')}>
    <div className={styles.panelHeading}>
      <h2 className={styles.deliveryHeading}>{t(direct ? 'directGoodsMapping' : 'unexpectedProducts')} <span className={styles.count}>{format.quantity(lines.length)}</span></h2>
      {direct && latest && <span className={styles.revision}><History size={15} aria-hidden="true" />
        {latest === review.actualRevisions[0] && <span>{t('reviewOriginal')} · </span>}{t('reviewRevisionNumber', { revision: latest.revision })}
      </span>}
    </div>
    {!direct && <p className="secondary-line">{t('unexpectedSeparate')}</p>}
    {lines.map((line, index) => {
      const product = products.data?.find(item => item.id === line.productId);
      const name = (direct ? line.observedName : productName(product, format.language)) || line.observedName || t('unexpectedUnidentified');
      const issue = review.issues.find(item => item.receiptLineId === line.receiptLineId && item.status !== 'resolved');
      const status = !line.productId ? 'unexpectedUnidentified' : line.disposition === 'accepted' ? 'unexpectedSeparateStock' : 'unexpectedHold';
      return <div className={styles.unexpectedItem} key={line.receiptLineId}>
        {direct ? <>
          <div className={styles.goodsRow}>
            <div className={styles.identity}>
              {product?.photoUrl ? <ProductPhoto photoUrl={product.photoUrl} previewName={name} /> :
                <span className={styles.itemIcon}><Package size={18} aria-hidden="true" /></span>}
              <div>
                <span className={styles.muted}>{t('directRowNumber', { number: format.quantity(index + 1) })}
                  {line.modelNo && <> · {t('reviewModel')} <bdi>{line.modelNo}</bdi></>}</span>
                <h3><bdi>{name}</bdi></h3>
                {product && <span className={styles.muted}><bdi>{productName(product, format.language)}</bdi></span>}
              </div>
            </div>
            <span className={styles.issueStatus} data-status={line.disposition === 'accepted' && line.productId ? 'resolved' : 'returned'}>
              {t(!line.productId ? 'directProductPending' : status)}
            </span>
          </div>
          <GoodsMeasurements line={line} />
        </> : <>
          <div className={styles.identity}><ProductPhoto photoUrl={product?.photoUrl} previewName={name} />
            <div><strong><bdi>{name}</bdi></strong><span className="secondary-line">{t(line.unexpectedKind === 'wrong' ? 'unexpectedWrong' : 'unexpectedAdditional')} · {t(status)}</span></div>
          </div>
          <p><bdi>{format.quantity(line.cartons)}</bdi> {t('cartons')} · <bdi>{format.quantity(line.totalUnits)}</bdi> {t('reviewTotalPieces')}</p>
        </>}
        <div className={styles.unexpectedActions}>
          {canEdit && review.stockState === 'held' && <button type="button" className="button" onClick={() => setSelected(line)}>{t('unexpectedResolve')}</button>}
          {direct && returnLine && review.workerId && canEdit && review.stockState === 'held' && !issue &&
            <button type="button" className={styles.textAction} onClick={() => returnLine(line.receiptLineId)}>{t('reviewReturnIssue')}</button>}
          {issue && <button type="button" className={styles.textAction} onClick={() => openIssue(issue.id)}>{t('reviewOpenIssue')}</button>}
          <button type="button" className={styles.textAction} onClick={() => openEvidence(direct ? line.receiptLineId : undefined)}>{direct && <Paperclip size={15} aria-hidden="true" />}{t(direct ? 'directViewRowEvidence' : 'reviewViewEvidence')}</button>
        </div>
      </div>;
    })}
    {submission && <details className={styles.workerSubmission}>
      <summary>{t('directFullSubmission')}</summary>
      {submission}
    </details>}
    {selected && <ProductResolution key={selected.receiptLineId} review={review} line={selected} reload={reload}
      onClose={() => setSelected(undefined)} onSaved={() => { setSelected(undefined); void refresh(); }} />}
  </section>;
}

function GoodsMeasurements({ line }: { line: ActualReviewLine }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const goods = line.deliveryGoods;
  const missing = t('reviewNotObserved');
  const dimensions = [line.lengthCm, line.widthCm, line.heightCm];
  const volumeBasis = goods?.cbmBasis === 'per_carton' ? t('directVolumeFromCarton') :
    goods?.cbmBasis ? t('directBasis_' + goods.cbmBasis) : missing;
  const weightBasis = goods?.weightBasis === 'per_carton' ? t('directWeightFromCarton') :
    goods?.weightBasis ? t('directBasis_' + goods.weightBasis) : missing;
  return <>
    <dl className={styles.goodsMetrics}>
      <div><dt>{t('directCountedCartons')}</dt><dd>{format.quantity(line.cartons)}</dd></div>
      <div><dt>{t('directRowVolume')}</dt><dd><bdi>{line.cbm == null ? '—' : format.volume(line.cbm) + ' m³'}</bdi></dd>
        <span>{volumeBasis}</span></div>
      <div><dt>{t('directRowWeight')}</dt><dd><bdi>{line.weightKg == null ? '—' : format.quantity(line.weightKg) + ' kg'}</bdi></dd>
        <span>{weightBasis}</span></div>
    </dl>
    <dl className={styles.deliveryFields}>
      <div><dt>{t('direct_declaredCartons')}</dt><dd>{goods?.declaredCartons == null ? missing : format.quantity(goods.declaredCartons)}</dd></div>
      <div><dt>{t('direct_carrierLabel')}</dt><dd><bdi>{goods?.carrierLabel || missing}</bdi></dd></div>
      {goods?.cbmBasis === 'per_carton_dimensions' && <div><dt>{t('directBasis_per_carton_dimensions')}</dt>
        <dd><bdi>{dimensions.every(value => value != null) ? dimensions.map(format.quantity).join(' × ') + ' cm' : missing}</bdi></dd></div>}
      <div><dt>{t('condition')}</dt><dd>{line.condition ? t(line.condition) : missing}</dd></div>
    </dl>
  </>;
}

function ProductResolution({ review, line, reload, onClose, onSaved }: {
  review: ReceiptReview; line: ActualReviewLine; reload: () => Promise<ReceiptReview>; onClose: () => void; onSaved: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const products = useProducts();
  const cache = useQueryClient();
  const [base, setBase] = useState(review);
  const [mode, setMode] = useState<'match' | 'create'>('match');
  const [productId, setProductId] = useState(line.productId ?? '');
  const [search, setSearch] = useState('');
  const [fields, setFields] = useState({ nameAr: '', nameEn: line.observedName ?? '', nameCn: '', modelNo: line.modelNo ?? '', sku: '' });
  const direct = review.source === 'customer_delivery';
  const [disposition, setDisposition] = useState<'held' | 'accepted'>(direct ? 'accepted' : line.disposition ?? 'held');
  const [note, setNote] = useState('');
  const [invalid, setInvalid] = useState(false);
  const [attempt, setAttempt] = useState<IdentityCommand>();
  const save = useMutation({
    mutationFn: (command: IdentityCommand) => identifyReceiptProduct(review, command),
    onSuccess: () => { void cache.invalidateQueries({ queryKey: ['catalog'] }); onSaved(); },
    onError: (error: unknown) => {
      if (error instanceof ApiError && error.status < 500 && ![408, 429].includes(error.status)) setAttempt(undefined);
    },
  });
  const refresh = useMutation({ mutationFn: reload, onSuccess: current => { setBase(current); save.reset(); setAttempt(undefined); } });
  const stale = !attempt && (base.revision !== review.revision || save.error instanceof ApiError && save.error.details.code === 'STALE_REVIEW');
  const busy = save.isPending || refresh.isPending;
  const locked = busy || Boolean(attempt);
  const allowed = base.stockState === 'held';
  const hasIdentity = mode === 'match' ? Boolean(productId) : [fields.nameAr, fields.nameEn, fields.nameCn].some(value => value.trim());
  function submit(event: FormEvent) {
    event.preventDefault();
    if (busy || stale || !allowed) return;
    if (attempt) { save.mutate(attempt); return; }
    setInvalid(true);
    if (!note.trim() || disposition === 'accepted' && !hasIdentity || mode === 'create' && !hasIdentity) return;
    const command: IdentityCommand = {
      expectedRevision: base.revision, clientOperationId: crypto.randomUUID(), receiptLineId: line.receiptLineId,
      disposition, note: note.trim(), ...(mode === 'create' ? { newProduct: fields } : { productId: productId || null }),
    };
    setAttempt(command);
    save.mutate(command);
  }
  const filtered = products.data?.filter(item => item.id === productId || Object.values(item).some(value => typeof value === 'string' && value.toLocaleLowerCase().includes(search.toLocaleLowerCase()))) ?? [];
  return <OfficeDialog title={t('unexpectedResolve')} icon={direct ? Package : undefined} className={direct ? styles.deliveryDialog : undefined} busy={busy} closeDisabled={Boolean(attempt)} onClose={onClose}>
    <form className={direct ? undefined : "office-dialog-body"} onSubmit={submit} noValidate>
      <div className={direct ? "office-dialog-body" : undefined}>
        {direct ? <dl className={styles.matchContext}>
          <div><dt>{t('directDescription')}</dt><dd><bdi>{line.observedName || t('reviewNotObserved')}</bdi></dd></div>
          <div><dt>{t('receivedCartons')}</dt><dd>{format.quantity(line.cartons)}</dd></div>
          {line.modelNo && <div><dt>{t('reviewModel')}</dt><dd><bdi>{line.modelNo}</bdi></dd></div>}
        </dl> : <><strong><bdi>{line.observedName}</bdi></strong><p className="secondary-line">{t('unexpectedSeparate')}</p></>}
        {stale && <div role="alert" className={styles.callout}><div><strong>{t('reviewDraftStale')}</strong><p>{t('reviewDraftPreserved')}</p>
          <button className="button" type="button" disabled={busy} onClick={() => refresh.mutate()}>{t('reviewReloadLatest')}</button></div></div>}
        {refresh.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
        {!allowed && <p role="status">{t('reviewActionUnavailable')}</p>}
        <fieldset className={direct ? styles.matchOptions : styles.choices} disabled={locked}><legend>{t(direct ? 'directResolutionMethod' : 'unexpectedResolve')}</legend>
          {(['match', 'create'] as const).map(value => <label key={value}><input type="radio" name="identity" checked={mode === value} onChange={() => setMode(value)} />{t(value === 'match' ? 'unexpectedMatch' : 'unexpectedCreate')}</label>)}
        </fieldset>
        {mode === 'match' ? <>
          <LabeledField label={t(direct ? 'directSearchProducts' : 'search')} icon={direct ? Search : undefined}
            placeholder={direct ? t('directProductSearchHint') : undefined}>
            {attrs => <input {...attrs} value={search} dir="auto" disabled={locked} onChange={event => setSearch(event.target.value)} />}
          </LabeledField>
          <LabeledField control="native" label={t('product')} error={invalid && disposition === 'accepted' && !productId ? t('required') : undefined}>
            {attrs => <select {...attrs} value={productId} disabled={locked || products.isError} onChange={event => setProductId(event.target.value)}>
              <option value="">{t(direct ? 'directChooseProduct' : 'unexpectedUnidentified')}</option>{filtered.map(item => <option key={item.id} value={item.id}>{productName(item, format.language)}{(item.modelNo || item.sku) && ' · ' + (item.modelNo || item.sku)}</option>)}
            </select>}
          </LabeledField>
          {products.isError && <p className="field-error" role="alert">{t('loadFailed')} <button type="button" className="button" onClick={() => { void products.refetch(); }}>{t('retry')}</button></p>}
        </> : Object.entries(fields).map(([key, value]) => <LabeledField key={key} label={t(key)} error={invalid && key === 'nameEn' && !hasIdentity ? t('required') : undefined}>
          {attrs => <input {...attrs} value={value} maxLength={key === 'sku' ? 128 : 2000} dir="auto" disabled={locked} onChange={event => setFields({ ...fields, [key]: event.target.value })} />}
        </LabeledField>)}
        {!direct && <fieldset className={styles.choices} disabled={locked}><legend>{t('reviewStatus')}</legend>
          {(['accepted', 'held'] as const).map(value => <label key={value}><input type="radio" name="disposition" checked={disposition === value} onChange={() => setDisposition(value)} />{t(value === 'accepted' ? 'unexpectedAccept' : 'unexpectedHold')}</label>)}
        </fieldset>}
        <LabeledField label={t('resolutionNote')} error={invalid && !note.trim() ? t('reviewNoteRequired') : undefined}>
          {attrs => <textarea {...attrs} required dir="auto" value={note} maxLength={2000} rows={3} disabled={locked} onChange={event => setNote(event.target.value)} />}
        </LabeledField>
        {attempt && save.isError && <p className="field-error" role="alert">{t('unexpectedReplay')}</p>}
        {save.isError && !attempt && !stale && <p className="field-error" role="alert">{t('unexpectedSaveFailed')}</p>}
      </div>
      <div className="office-dialog-actions"><button type="button" className="button" disabled={locked} onClick={onClose}>{t('cancel')}</button>
        <button type="submit" className="button button-primary" disabled={busy || stale || !allowed}>{t(busy ? 'saving' : attempt ? 'retry' : 'unexpectedSave')}</button></div>
    </form>
  </OfficeDialog>;
}
