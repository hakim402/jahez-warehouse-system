import { GitCompareArrows, TriangleAlert } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../shared/format-record';
import { productName } from '../../../shared/product-name';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { RecordState } from '../../../shared/ui/RecordState';
import { useProducts } from '../../catalog/catalog-api';
import type { ActualReviewLine, ExpectedReviewLine, ReceiptReview } from './review-api';
import styles from './ReviewDetail.module.css';

type Pack = { key: string; expected?: ExpectedReviewLine; original?: ActualReviewLine; revised?: ActualReviewLine; number: number; count: number };
type Values = Array<{ label: string; expected: string; original: string; revised: string; difference?: string }>;

export function ReviewComparison({ review, note, embedded = false }: { review: ReceiptReview; note?: string; embedded?: boolean }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const products = useProducts();
  const [selection, setSelection] = useState('');
  const [packSelection, setPackSelection] = useState('');
  const original = review.actualRevisions[0];
  const latest = review.actualRevisions.at(-1);
  const revised = review.actualRevisions.find(item => String(item.revision) === selection) ?? latest;
  if (!original || !revised) return <RecordState state="empty" />;

  const direct = review.source === 'customer_delivery';
  const packs = comparePacks(review.expectedLines, original.lines, revised.lines);
  const pack = packs.find(item => item.key === packSelection) ?? packs[0];
  if (!pack) return <RecordState state="empty" />;
  const name = (item: Pack) => {
    const id = item.revised?.productId ?? item.original?.productId ?? item.expected?.productId;
    const product = products.data?.find(product => product.id === id);
    return (direct ? item.revised?.observedName : productName(product, format.language)) || item.revised?.observedName || item.original?.observedName || item.revised?.modelNo || item.original?.modelNo || item.expected?.modelNo || t('product');
  };
  const missing = t('reviewNotOnOrder');
  const unobserved = t('reviewNotObserved');
  const expected = pack.expected;
  const { number, count } = pack;
  const source = (line: ActualReviewLine | undefined, field: keyof ActualReviewLine) => line?.[field] == null ? unobserved : String(line[field]);
  const numeric = (value: number | null | undefined, fallback: string, unit?: string) =>
    value == null ? fallback : format.quantity(value) + (unit ? ' ' + unit : '');
  const total = (line: ActualReviewLine | undefined) => line?.totalUnits == null ? unobserved :
    line.totalUnitsObserved === false ? t('reviewInferredValue', { value: format.quantity(line.totalUnits) }) : format.quantity(line.totalUnits);
  const packSize = (line: ActualReviewLine | undefined) =>
    line?.unitsPerCarton == null && line?.totalUnitsObserved === false && line.totalUnits != null && expected?.unitsPerCarton != null
      ? t('reviewInferredValue', { value: format.quantity(expected.unitsPerCarton) })
      : numeric(line?.unitsPerCarton, unobserved);
  const difference = (actual: number | null | undefined, ordered: number | null | undefined) => {
    if (actual == null || ordered == null || actual === ordered) return undefined;
    return (actual < ordered ? '−' : '+') + format.quantity(Math.abs(actual - ordered));
  };
  const values: Values = [
    ...(direct ? [
      { label: t('directDescription'), expected: '', original: source(pack.original, 'observedName'), revised: source(pack.revised, 'observedName') },
      ...(['declaredCartons', 'carrierLabel', 'shippingMark', 'material', 'cbmBasis', 'weightBasis'] as const).map(field => {
        const value = (line?: ActualReviewLine) => {
          const observed = line?.deliveryGoods?.[field];
          return observed == null ? unobserved : field.endsWith('Basis') ? t('directBasis_' + observed) :
            typeof observed === 'number' ? format.quantity(observed) : observed;
        };
        return { label: t('direct_' + field), expected: '', original: value(pack.original), revised: value(pack.revised) };
      }),
    ] : []),
    { label: t(direct ? 'receivedCartons' : 'cartons'), expected: count > 1 ? '—' : numeric(expected?.cartons, missing), original: numeric(pack.original?.cartons, unobserved), revised: numeric(pack.revised?.cartons, unobserved),
      difference: count === 1 ? difference(pack.revised?.cartons, expected?.cartons) : undefined },
    { label: t('unitsPerCarton'), expected: numeric(expected?.unitsPerCarton, missing), original: packSize(pack.original), revised: packSize(pack.revised),
      difference: difference(pack.revised?.unitsPerCarton, expected?.unitsPerCarton) },
    { label: t('reviewTotalPieces'), expected: count > 1 ? '—' : numeric(expected?.totalUnits, missing), original: total(pack.original), revised: total(pack.revised),
      difference: count === 1 && pack.revised?.totalUnitsObserved !== false ? difference(pack.revised?.totalUnits, expected?.totalUnits) : undefined },
    { label: t('reviewModel'), expected: expected?.modelNo ?? missing, original: source(pack.original, 'modelNo'), revised: source(pack.revised, 'modelNo') },
    ...([['lengthCm', 'reviewLength'], ['widthCm', 'reviewWidth'], ['heightCm', 'reviewHeight']] as const).map(([field, label]) => ({
      label: t(label), expected: numeric(expected?.[field], missing, 'cm'),
      original: numeric(pack.original?.[field], unobserved, 'cm'), revised: numeric(pack.revised?.[field], unobserved, 'cm'),
    })),
    { label: t('volume'), expected: numeric(expected?.cbm, missing, 'm³'), original: numeric(pack.original?.cbm, unobserved, 'm³'), revised: numeric(pack.revised?.cbm, unobserved, 'm³') },
    { label: t('weightKg'), expected: numeric(expected?.weightKg, missing, 'kg'), original: numeric(pack.original?.weightKg, unobserved, 'kg'), revised: numeric(pack.revised?.weightKg, unobserved, 'kg') },
    { label: t('condition'), expected: '—', original: pack.original && t(pack.original.condition) || unobserved, revised: pack.revised && t(pack.revised.condition) || unobserved },
    { label: t('reviewWorkerNotes'), expected: '—', original: pack.original?.observation || '—', revised: pack.revised?.observation || '—' },
  ];
  const inferred = [pack.original, pack.revised].some(item => item?.totalUnits != null && item.totalUnitsObserved === false);
  const showChanges = revised.revision !== original.revision;
  const hasChanges = showChanges && values.some(value => value.original !== value.revised);

  return <section className={styles.comparisonPanel + ' ' + (embedded ? styles.embeddedComparison : styles.panel)} aria-label={t('reviewComparison')}>
    {revised.lines.some(line => line.unexpectedKind) && <div className={styles.comparisonControls}>
      <h2>{t('unexpectedOrdered')} / {t('unexpectedPhysical')}</h2>
      <div className="table-scroll" tabIndex={0} role="region" aria-label={t('unexpectedOrderBalance')}><table className="records-table">
        <thead><tr><th scope="col">{t('product')}</th><th scope="col">{t('ordered')}</th><th scope="col">{t('reviewTotalPieces')}</th></tr></thead>
        <tbody>{review.expectedLines.map(line => <tr key={line.orderLineId}>
          <th scope="row"><bdi>{productName(products.data?.find(item => item.id === line.productId), format.language) || line.modelNo}</bdi></th><td>{format.quantity(line.totalUnits)}</td>
          <td>{format.quantity(revised.lines.filter(actual => !actual.unexpectedKind && actual.orderLineId === line.orderLineId && actual.productId === line.productId).reduce((sum, actual) => sum + (actual.totalUnits ?? 0), 0))}</td>
        </tr>)}{revised.lines.filter(line => line.unexpectedKind).map(line => <tr key={line.receiptLineId}>
          <th scope="row"><bdi>{productName(products.data?.find(item => item.id === line.productId), format.language) || line.observedName}</bdi><span className="secondary-line">{t(line.unexpectedKind === 'wrong' ? 'unexpectedWrong' : 'unexpectedAdditional')}</span></th>
          <td>—</td><td>{format.quantity(line.totalUnits)}</td></tr>)}</tbody>
      </table></div>
      <p className="secondary-line">{t('unexpectedSeparate')}</p>
    </div>}
    <div className={styles.panelHeading + ' ' + styles.comparisonControls}>
      <div><h2><bdi>{name(pack)}</bdi></h2>{count > 1 && expected && <p className="secondary-line">
        {t('reviewSplitOrdered', { cartons: format.quantity(expected.cartons), pack: format.quantity(expected.unitsPerCarton), units: format.quantity(expected.totalUnits) })}
      </p>}</div>
      {review.actualRevisions.length > 1 && <FilterSelect label={t('reviewRevision')} value={String(revised.revision)}
        options={review.actualRevisions.map(item => ({ value: String(item.revision), label: t(item === latest ? 'reviewLatestRevision' : 'reviewRevisionNumber', { revision: item.revision }) }))}
        onChange={setSelection} />}
    </div>
    {packs.length > 1 && <div className={styles.packs} role="group" aria-label={t('reviewReceiptLines')}>
      {packs.map(item => {
        const observed = item.revised ?? item.original;
        return <button type="button" key={item.key} className="button" aria-pressed={pack.key === item.key} onClick={() => setPackSelection(item.key)}>
          <span><strong><bdi>{name(item)}</bdi></strong>{item.count > 1 && ' · ' + t('reviewPackNumber', { number: item.number })}</span>
          <span>{observed ? t('reviewPackCartons', { count: observed.cartons }) : t('reviewNotReceived')} · {total(observed)}</span>
        </button>;
      })}
    </div>}
    {inferred && <p className={styles.notice}><TriangleAlert size={16} aria-hidden="true" />{t('reviewPackingInferred')}</p>}
    <div className="table-scroll" tabIndex={0} role="region" aria-label={t('reviewComparison')}>
      <table className={'records-table ' + styles.comparison}>
        <thead><tr><th scope="col">{t('reviewField')}</th>{!direct && <th scope="col">{t('ordered')}</th>}
          <th scope="col" data-latest={!showChanges}>{t('reviewOriginal')}<span className="secondary-line">{format.dateTime(original.createdAt)}</span></th>
          {showChanges && <th scope="col" data-latest>{t('reviewRevisionNumber', { revision: revised.revision })}<span className="secondary-line">{format.dateTime(revised.createdAt)}</span></th>}
        </tr></thead>
        <tbody>{values.map(value => <tr key={value.label}>
          <th scope="row">{value.label}</th>{!direct && <td><bdi>{value.expected}</bdi></td>}
          {showChanges && <td><bdi>{value.original}</bdi></td>}
          <td data-changed={showChanges && value.original !== value.revised}>
            <span className={styles.comparisonValue}><bdi>{showChanges ? value.revised : value.original}</bdi>
              {value.difference && <bdi className={styles.difference} aria-label={t('reviewDifferenceValue', { value: value.difference })}>{value.difference}</bdi>}</span>
            {showChanges && value.original !== value.revised && <span className="sr-only">{t('reviewChangedValue')}</span>}
          </td>
        </tr>)}</tbody>
      </table>
    </div>
    {(values.some(value => value.difference) || hasChanges) && <div className={styles.comparisonNotes}>
      {values.some(value => value.difference) && <p>{t('reviewDifferenceLegend')}</p>}
      {hasChanges && <p className={styles.changeKey}><GitCompareArrows size={15} aria-hidden="true" />{t('reviewChangesSinceOriginal')}</p>}
    </div>}
    {note && <p className={styles.receiptNote}><strong>{t('reviewSubmissionNote')}</strong><br /><bdi>{note}</bdi></p>}
  </section>;
}

function comparePacks(expected: ExpectedReviewLine[], original: ActualReviewLine[], revised: ActualReviewLine[]): Pack[] {
  const before = new Map(original.map(line => [line.receiptLineId, line]));
  const after = new Map(revised.map(line => [line.receiptLineId, line]));
  const matched = new Map<string, Pack[]>();
  const unmatched: Pack[] = [];
  const order = new Map(expected.map(line => [line.orderLineId, line]));
  for (const key of new Set([...before.keys(), ...after.keys()])) {
    const originalLine = before.get(key);
    const revisedLine = after.get(key);
    const current = revisedLine ?? originalLine;
    const candidate = current?.orderLineId ? order.get(current.orderLineId) : undefined;
    const ordered = !current?.unexpectedKind && candidate?.productId === current?.productId ? candidate : undefined;
    const pack = { key, original: originalLine, revised: revisedLine, expected: ordered, number: 1, count: 1 };
    if (ordered) {
      const lines = matched.get(ordered.orderLineId) ?? [];
      lines.push(pack);
      matched.set(ordered.orderLineId, lines);
    } else unmatched.push(pack);
  }
  return [...expected.flatMap(line => {
    const packs = matched.get(line.orderLineId);
    return packs ? packs.map((pack, index) => ({ ...pack, number: index + 1, count: packs.length })) :
      [{ key: line.orderLineId, expected: line, number: 1, count: 1 }];
  }), ...unmatched];
}
