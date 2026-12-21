import { Eye, SlidersHorizontal } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useState, type ReactNode } from 'react';
import { Link } from 'react-router';
import { useTranslation } from 'react-i18next';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { productName } from '../../../shared/product-name';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { ProductIdentity } from '../../../shared/ui/ProductIdentity';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import cardStyles from '../../../shared/ui/RecordCards.module.css';
import type { Product } from '../../catalog/catalog-api';
import { formatStockCount } from '../stock-count';
import type { StockRow } from '../warehouse-api';
import { StockAdjustmentDialog } from './StockAdjustmentDialog';
import styles from './StockTable.module.css';

type StockRecord = StockRow & { id: string };
type StockView = 'balances' | 'movements' | 'age';

const actionId = (row: StockRecord) => 'stock-actions-' + encodeURIComponent(row.id);

export function StockTable({ records, products, kind, onClear }: {
  records: StockRow[];
  products: ReadonlyMap<string, Product>;
  kind: StockView;
  onClear?: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const scope = useWarehouseScope();
  const [adjusting, setAdjusting] = useState<StockRecord | null>(null);
  const label = t(kind);
  const rows = records.map(row => ({ ...row, id: row.id ?? JSON.stringify([
    kind, row.customerId, row.supplierId, row.brand, row.productId, row.receiptId, row.receiptNo, row.createdAt,
  ]) }));

  const product = (row: StockRecord) => {
    const item = products.get(row.productId ?? '');
    return { ...item, ...row.product, modelNo: row.product.modelNo || item?.modelNo };
  };
  const identity = (row: StockRecord) => <ProductIdentity product={product(row)} previewPhoto />;
  const customer = (row: StockRecord) => <><bdi>{row.customerName || '—'}</bdi>
    {row.customerMark && <bdi className="secondary-line">{row.customerMark}</bdi>}</>;
  const movement = (row: StockRecord) => <><strong>{t(row.kind ?? 'movement')}</strong>
    <bdi className="secondary-line">{format.dateTime(row.createdAt ?? null)}</bdi></>;
  const quantity = (count: number | string | null) => formatStockCount(count, format.language);
  const metrics = [
    { key: 'cartons', value: (row: StockRecord) => quantity(row.cartons) },
    { key: 'units', value: (row: StockRecord) => quantity(row.qty) },
    { key: 'volume', value: (row: StockRecord) => format.volume(row.cbm) },
  ];
  const details = [
    { key: 'customer', value: customer },
    { key: 'supplier', value: (row: StockRecord) => <bdi>{row.supplierName || '—'}</bdi> },
    { key: 'brand', value: (row: StockRecord) => <bdi>{row.brand || '—'}</bdi> },
  ];

  function destination(row: StockRecord) {
    if (row.receiptId) {
      const warehouse = scope.warehouseId ? '?' + new URLSearchParams({ warehouseId: scope.warehouseId }) : '';
      return { to: '/receipts/' + encodeURIComponent(row.receiptId) + warehouse, label: t('viewReceipt'), reference: row.receiptNo };
    }
    if (row.dispatchId) {
      return { to: '/dispatch/' + encodeURIComponent(row.dispatchId), label: t('dispatchDetails'), reference: row.dispatchNo };
    }
    return undefined;
  }

  const reference = (row: StockRecord) => {
    if (row.adjustmentNo || row.adjustmentReason) return <><bdi>{row.adjustmentNo}</bdi>
      <bdi className="secondary-line">{row.adjustmentReason}</bdi></>;
    const target = destination(row);
    return target
      ? <Link className="record-link" to={target.to}><bdi>{target.reference || target.label}</bdi></Link>
      : <bdi>{row.receiptNo || '—'}</bdi>;
  };
  const days = (row: StockRecord) => quantity(row.daysInStorage ?? null);

  function actions(row: StockRecord) {
    const target = kind === 'balances' ? undefined : destination(row);
    if (kind !== 'balances' && !target) return null;
    const item = product(row);
    const name = productName(item, format.language) || item.modelNo || t('product');
    return <RowMenu id={actionId(row)} label={t('recordActions', { name })}>
      {target ? <DropdownMenu.Item asChild>
        <Link className="menu-item" to={target.to}><Eye size={16} aria-hidden="true" />{target.label}</Link>
      </DropdownMenu.Item> : <DropdownMenu.Item className="menu-item" onSelect={() => setAdjusting(row)}>
        <SlidersHorizontal size={16} aria-hidden="true" />{t('adjustStock')}
      </DropdownMenu.Item>}
    </RowMenu>;
  }

  const column = (key: string, value: (row: StockRecord) => ReactNode): RecordColumn<StockRecord> => ({
    id: key, header: t(key), cell: ({ row }) => value(row.original),
  });
  const columns: RecordColumn<StockRecord>[] = [
    ...(kind === 'movements' ? [column('movement', movement)] : []),
    column('product', identity),
    ...details.map(({ key, value }) => column(key, value)),
    ...metrics.map(({ key, value }): RecordColumn<StockRecord> => ({
      id: key, header: () => <span className="numeric-value">{t(key)}</span>,
      cell: ({ row }) => <bdi className="numeric-value">{value(row.original)}</bdi>,
    })),
    ...(kind === 'age' ? [column('receipt', reference), column('daysInStorage', days)] : []),
    ...(kind === 'movements' ? [column('reference', reference)] : []),
    column('actions', actions),
  ];

  const cards = (items: readonly StockRecord[]) => <ul className={cardStyles.cards} aria-label={label}>
    {items.map(row => <li key={row.id}>
      <div className={cardStyles.heading}>{identity(row)}{actions(row)}</div>
      <dl className={cardStyles.metadata}>
        {kind === 'movements' && <div><dt>{t('movement')}</dt><dd>{movement(row)}</dd></div>}
        {kind === 'age' && <div><dt>{t('daysInStorage')}</dt><dd><bdi>{days(row)}</bdi></dd></div>}
        {kind !== 'balances' && <div><dt>{t(kind === 'age' ? 'receipt' : 'reference')}</dt><dd>{reference(row)}</dd></div>}
        {details.map(({ key, value }) => <div key={key}><dt>{t(key)}</dt><dd>{value(row)}</dd></div>)}
      </dl>
      <dl className={cardStyles.metrics}>{metrics.map(({ key, value }) => <div key={key}>
        <dt>{t(key)}</dt><dd><bdi>{value(row)}</bdi></dd>
      </div>)}</dl>
    </li>)}
  </ul>;

  return <>
    {rows.length
      ? <div className={styles.list}><DataTable records={rows} columns={columns} label={label} renderCards={cards} /></div>
      : <RecordState state={onClear ? 'noResults' : 'empty'} action={onClear} />}
    {adjusting && <StockAdjustmentDialog returnFocus={() => document.getElementById(actionId(adjusting))}
      stock={adjusting} scope={scope} onClose={() => setAdjusting(null)} />}
  </>;
}
