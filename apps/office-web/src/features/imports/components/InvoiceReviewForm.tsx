import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useNavigate } from 'react-router';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { officeLanguage } from '../../../app/i18n';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { QueryState } from '../../../shared/ui/QueryState';
import { partyName, productName, useParties, useProducts } from '../../catalog/catalog-api';
import { categoryName, useExpenseCategories } from '../../expenses/expenses-api';
import { commitImport, importedRecordPath, previewInvoiceReconciliation, saveReview, type Field, type InvoiceImport, type LineKey } from '../imports-api';
import { expenseFields, invoiceDateFields, lineKeys, linePath, numericField, prepareReview, valueText, type ReviewForm } from '../review-model';
import { DeliveryNoteAction } from './DeliveryNoteAction';
import { InvoiceReconciliationPanel } from './InvoiceReconciliationPanel';
import styles from '../pages/Imports.module.css';

const emptyForm: ReviewForm = { edits: {}, matches: {}, products: {}, reviewed: [] };
const selectKeys = { supplierId: 'supplier', customerId: 'customer', categoryId: 'category' } as const;
type MatchKey = keyof typeof selectKeys;
type Options = { id: string; label: string }[];

export function InvoiceReviewForm({ item, scope, source }: { item: InvoiceImport; scope: WarehouseScope; source: ReactNode }) {
  const { t, i18n } = useTranslation();
  const language = officeLanguage(i18n.resolvedLanguage);
  const format = useRecordFormat();
  const confidence = new Intl.NumberFormat(language, { style: 'percent' });
  const cache = useQueryClient();
  const navigate = useNavigate();
  const parties = useParties();
  const products = useProducts();
  const categories = useExpenseCategories();
  const [form, setForm] = useState(emptyForm);
  const [acknowledgment, setAcknowledgment] = useState<string | null>();
  const [busy, setBusy] = useState(false);
  const locked = useRef(false);
  const [message, setMessage] = useState<{ key: string; detail?: string; error?: boolean }>();
  const purchase = item.kind === 'purchase';
  const deliveryNote = item.sourceType === 'delivery_note';
  const purchaseInvoice = purchase && !deliveryNote;
  const result = prepareReview(item, form);
  const matches = { ...item.draft.review, ...form.matches };
  const originalLines = item.draft.lines ?? [];
  const originalHeader = item.draft.header ?? {};
  const options: Record<MatchKey, Options> = {
    supplierId: parties.data?.filter(party => party.type === 'supplier').map(party => ({ id: party.id, label: partyName(party, language) })) ?? [],
    customerId: parties.data?.filter(party => party.type === 'customer').map(party => ({
      id: party.id, label: [partyName(party, language), party.shippingMark].filter(Boolean).join(' · '),
    })) ?? [],
    categoryId: categories.data?.filter(category => category.active).map(category => ({ id: category.id, label: categoryName(category, language) })) ?? [],
  };
  const productOptions = products.data?.map(product => ({
    id: product.id, label: [productName(product, language), product.modelNo].filter(Boolean).join(' · '),
  })) ?? [];
  const matchValid = (key: MatchKey) => options[key].some(option => option.id === matches[key]);
  const matchesValid = purchase
    ? matchValid('supplierId') && matchValid('customerId') &&
      Array.from({ length: Math.max(1, originalLines.length) }, (_, index) =>
        productOptions.some(option => option.id === (form.products[index] ?? originalLines[index]?.productId)),
      ).every(Boolean)
    : matchValid('categoryId') && (!matches.customerId || matchValid('customerId'));
  const invalidEdit = Object.keys(result.errors).some(path => path in form.edits);
  const previewBody = JSON.stringify({ header: result.patch.header, lines: result.patch.lines });
  const [requestedPreview, setRequestedPreview] = useState(previewBody);
  useEffect(() => {
    const timer = window.setTimeout(() => setRequestedPreview(previewBody), 250);
    return () => window.clearTimeout(timer);
  }, [previewBody]);
  const previewNeeded = purchaseInvoice && !invalidEdit && Object.keys(form.edits).length > 0;
  const preview = useQuery({
    queryKey: scope.queryKey('import', item.id, 'reconciliation', item.draft, requestedPreview),
    queryFn: ({ signal }) => previewInvoiceReconciliation(item.id, requestedPreview, signal),
    enabled: previewNeeded && requestedPreview === previewBody,
    gcTime: 0,
  });
  const reconciliation = previewNeeded ? (requestedPreview === previewBody ? preview.data : undefined) : item.reconciliation;
  const acknowledged = Boolean(reconciliation?.reviewKey) && (acknowledgment === undefined
    ? Boolean(reconciliation?.acknowledged)
    : acknowledgment === reconciliation?.reviewKey);
  const reconciliationReady = !purchaseInvoice || Boolean(reconciliation &&
    !reconciliation.issues.some(issue => issue.blocking) && (!reconciliation.reviewKey || acknowledged));
  const canCreate = result.ready && matchesValid && reconciliationReady;

  async function submit(create: boolean) {
    if (locked.current || invalidEdit || (create && !canCreate)) return;
    locked.current = true;
    setBusy(true);
    setMessage(undefined);
    const queryKey = scope.queryKey('import', item.id);
    try {
      await cache.cancelQueries({ queryKey });
      const updated = await saveReview(item.id, {
        ...result.patch,
        review: {
          ...result.patch.review,
          ...(purchaseInvoice ? { reconciliationKey: acknowledged ? reconciliation?.reviewKey : null } : {}),
        },
      });
      cache.setQueryData(queryKey, updated);
      setForm(emptyForm);
      setAcknowledgment(undefined);
      if (!create) { setMessage({ key: 'importSaved' }); return; }
      const response = await commitImport(item.id);
      const id = purchase ? response.orderId : response.expenseId;
      if (!id) throw new Error('Missing imported record');
      await cache.invalidateQueries({ queryKey: scope.queryKey(purchase ? 'orders' : 'expenses') });
      void navigate(importedRecordPath(item.kind, id), { replace: true });
    } catch (error) {
      setMessage({
        key: 'importSaveError', error: true,
        detail: error instanceof ApiError && [400, 409].includes(error.status) ? error.validationMessage : undefined,
      });
    } finally {
      void cache.invalidateQueries({ queryKey });
      void cache.invalidateQueries({ queryKey: scope.queryKey('imports') });
      void cache.invalidateQueries({ queryKey: scope.queryKey('import-counts') });
      locked.current = false;
      setBusy(false);
    }
  }

  function sourceLabel(source: Field['source'] | undefined) {
    if (source === 'xlsx_inferred') return t('importSourceInferredCartons');
    if (source === 'xlsx_quantity_review') return t('importSourceQuantityReview');
    return source;
  }

  function field(key: string, original: Field | undefined, path: string, header = false) {
    const value = form.edits[path] ?? valueText(original);
    const label = t(purchase && key === 'amount' ? 'importSourceAmount' : 'importField.' + key);
    const flagged = item.unreviewedFields.includes(path);
    const date = invoiceDateFields.includes(key);
    return <div key={path}>
      <LabeledField control={date ? 'native' : 'text'} label={label} error={result.errors[path] && t(result.errors[path])}>
        {props => <input {...props} value={value} type={date ? 'date' : 'text'} inputMode={numericField(key) ? 'decimal' : undefined}
          maxLength={key === 'currency' ? 3 : undefined} onChange={event => {
            const next = event.currentTarget.value;
            setForm(current => ({ ...current, edits: { ...current.edits, [path]: next } }));
          }} />}
      </LabeledField>
      {(flagged || original?.source || (header && date && value)) && <small className="muted-text">
        <bdi>{[valueText(original), sourceLabel(original?.source)].filter(Boolean).join(' · ')}</bdi>
      </small>}
    </div>;
  }

  function match(key: MatchKey) {
    const value = matches[key] ?? '';
    return <SelectField key={key} label={t(selectKeys[key])} value={value} options={options[key]} onChange={value =>
      setForm(current => ({ ...current, matches: { ...current.matches, [key]: value || null } }))} />;
  }

  return <>
    <div className="workspace-heading">
      <h1>{t(deliveryNote ? 'deliveryNoteReview' : 'importReviewTitle')}</h1>
      <div className="workspace-actions">
        <button className="button" disabled={busy || invalidEdit} onClick={() => void submit(false)}>{t('importSave')}</button>
        <button className="button button-primary" disabled={busy || !canCreate} onClick={() => void submit(true)}>
          {t(purchase ? 'importCreateOrder' : 'importCreateExpense')}
        </button>
        {deliveryNote && <DeliveryNoteAction scope={scope} fileId={item.sourceFileId}
          importId={item.id} action="retake" disabled={busy} />}
      </div>
    </div>
    <div className={styles.split}>
      {source}
      <div className={styles.review}>
        {message && <p role={message.error ? 'alert' : 'status'} className={message.error ? 'field-error' : undefined}>
          {t(message.key)} {message.detail && <bdi>{message.detail}</bdi>}
        </p>}
        <fieldset className={styles.review} disabled={busy}>
          <section className={'surface ' + styles.panel}>
            <h2>{t('importDraft')}</h2>
            {parties.isError && <QueryState query={parties}>{null}</QueryState>}
            {!purchase && <QueryState query={categories}>{null}</QueryState>}
            <div className={styles.grid}>
              {purchase ? match('supplierId') : match('categoryId')}
              {match('customerId')}
              {(deliveryNote ? ['orderDate'] : purchase ? ['orderDate', 'expectedDate', 'currency'] : expenseFields)
                .map(key => field(key, originalHeader[key], 'header.' + key, true))}
            </div>
            {purchase && <details className={styles.extracted}>
              <summary>{t('importExtractedDetails')}</summary>
              <div className={styles.grid}>
                {['supplierName', 'customerName'].map(key => field(key, originalHeader[key], 'header.' + key, true))}
              </div>
            </details>}
          </section>
          {purchase && <section className={'surface ' + styles.panel}>
            <h2>{t('importLines')}</h2>
            <QueryState query={products}>{null}</QueryState>
            {Array.from({ length: Math.max(1, originalLines.length) }, (_, index) => {
              const line = originalLines[index];
              return <div className={styles.line} key={index}>
                <h3>{t('importLine', { number: format.quantity(index + 1) })}</h3>
                <SelectField label={t('product')} options={productOptions} value={form.products[index] ?? line?.productId ?? ''}
                  onChange={value => setForm(current => ({ ...current, products: { ...current.products, [index]: value } }))} />
                <div className={styles.lineValues}>
                  {(deliveryNote ? ['cartons', 'qtyPerCarton'] as const : ['cartons', 'qtyPerCarton', 'unitPrice', 'amount'] as const)
                    .map(key => field(key, line?.[key], linePath(index, key)))}
                </div>
                {line?.sourceTotalUnits?.value != null && <p className="muted-text">
                  {t('importSourceTotalUnits')} <bdi>{format.quantity(Number(line.sourceTotalUnits.value))}</bdi>
                </p>}
                {reconciliation?.issues.some(issue => issue.code === 'line_total_mismatch' && issue.line === index) &&
                  <p className="muted-text">{t('importReconciliationLine', {
                    source: reconciliation.source.lineAmounts[index] ?? '—',
                    calculated: reconciliation.calculated.lineAmounts[index] ?? '—',
                  })}</p>}
                <details className={styles.extracted}>
                  <summary>{t('importExtractedDetails')}</summary>
                  <div className={styles.grid}>{lineKeys.filter(key => ['description', 'brand', 'size', 'cbm'].includes(key))
                    .map(key => field(key, line?.[key], linePath(index, key)))}</div>
                </details>
              </div>;
            })}
            {deliveryNote && <p className="muted-text">{t('deliveryNoteConfirmOrder')}</p>}
          </section>}
          {purchaseInvoice && <InvoiceReconciliationPanel reconciliation={reconciliation}
            pending={previewNeeded && !reconciliation && (requestedPreview !== previewBody || !preview.isError)}
            failed={previewNeeded && requestedPreview === previewBody && preview.isError}
            retry={() => { void preview.refetch(); }} acknowledged={acknowledged}
            onAcknowledge={checked => setAcknowledgment(checked ? reconciliation?.reviewKey ?? null : null)}
            currency={form.edits['header.currency'] ?? valueText(originalHeader.currency)}>
            <div className={styles.grid}>
              {['deposit', 'freight', 'balance', 'depositDate'].map(key => field(key, originalHeader[key], 'header.' + key, true))}
            </div>
          </InvoiceReconciliationPanel>}
          {item.unreviewedFields.length > 0 && <section className={'surface ' + styles.panel}>
            <h2>{t('importUncertain')}</h2>
            <p>{t('importUncertainHelp')}</p>
            {item.unreviewedFields.map(path => {
              const line = /^lines\[(\d+)\]\.(\w+)$/.exec(path);
              const key = line?.[2] ?? path.replace(/^header\./, '');
              const value = line ? originalLines[Number(line[1])]?.[key as LineKey] : originalHeader[key];
              const corrected = !result.unreviewed.includes(path) && !form.reviewed.includes(path);
              return <label className={styles.check} key={path}>
                <input type="checkbox" checked={corrected || form.reviewed.includes(path)} disabled={corrected} onChange={event => {
                  const checked = event.currentTarget.checked;
                  setForm(current => ({ ...current, reviewed: checked ? [...current.reviewed, path] : current.reviewed.filter(value => value !== path) }));
                }} />
                <span>{line && t('importLine', { number: format.quantity(Number(line[1]) + 1) }) + ' · '}
                  {t('importField.' + key)} <bdi>{valueText(value)}</bdi>
                  {value && <small> · <bdi>{confidence.format(value.confidence)}</bdi>
                    {value.source && <> · <bdi>{sourceLabel(value.source)}</bdi></>}
                  </small>}
                </span>
              </label>;
            })}
          </section>}
        </fieldset>
        {!canCreate && <p className={'surface ' + styles.notice} role="status">{t('importReviewNeeded')}</p>}
      </div>
    </div>
  </>;
}

function SelectField({ label, value, options, onChange }: { label: string; value: string; options: Options; onChange: (value: string) => void }) {
  const { t } = useTranslation();
  return <LabeledField control="native" label={label}>{props => <select {...props} value={value} onChange={event => onChange(event.currentTarget.value)}>
    <option value="">{t('importSelect')}</option>
    {value && !options.some(option => option.id === value) && <option value={value}>{t('importMissingMatch')}</option>}
    {options.map(option => <option value={option.id} key={option.id}>{option.label}</option>)}
  </select>}</LabeledField>;
}
