import { warehouseBookmark } from '../../../app/workspace-routes';
import { Eye, FileCheck2 } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useState, type ReactNode } from 'react';
import { Link } from 'react-router';
import { useTranslation } from 'react-i18next';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { StatusBadge } from '../../../shared/ui/StatusBadge';
import cards from '../../../shared/ui/RecordCards.module.css';
import { OrderStatusBadge } from '../../orders/components/OrderStatusBadge';
import { formatStockCount } from '../../stock/stock-count';
import type { Finding, QueueOrder } from '../receiving-api';
import { FindingReviewDialog } from './FindingReviewDialog';
import styles from './ReceivingTables.module.css';

function column<T extends { id: string }>(id: string, header: string, render: (record: T) => ReactNode): RecordColumn<T> {
  return { id, header, cell: ({ row }) => render(row.original) };
}

const findingActionId = (finding: Finding) => 'finding-actions-' + finding.id;

export function QueueTable({ records, onClear }: { records: QueueOrder[]; onClear?: () => void }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const { warehouseId } = useWarehouseScope();
  const orderPath = (order: QueueOrder) => warehouseBookmark('/orders/' + encodeURIComponent(order.id), warehouseId);
  const label = t('expectedDeliveries');
  const identity = (order: QueueOrder) => <Link className="record-link" to={orderPath(order)}><bdi>{order.orderNo}</bdi></Link>;
  const supplier = (order: QueueOrder) => <bdi>{(format.language === 'zh-Hans' && order.supplier.nameCn) || order.supplier.name}</bdi>;
  const customer = (order: QueueOrder) => <><bdi>{order.customer.name}</bdi>
    {order.customer.shippingMark && <bdi className="secondary-line">{order.customer.shippingMark}</bdi>}</>;
  const expectedDate = (order: QueueOrder) => <bdi>{format.date(order.expectedDate)}</bdi>;
  const remaining = (order: QueueOrder) => <bdi>{format.quantity(order.remainingCartons)}</bdi>;
  const status = (order: QueueOrder) => <OrderStatusBadge status={order.status} />;
  const progress = (order: QueueOrder) => {
    const posted = order.approvedCartons ?? order.expectedCartons - order.remainingCartons;
    const held = order.pendingCartons ?? 0;
    const received = posted + held;
    return <>
      <div className={styles.progress}>
        <progress aria-label={t('cartonsReceived')} max={Math.max(1, order.expectedCartons)} value={received} />
        <bdi>{format.quantity(received)} / {format.quantity(order.expectedCartons)}</bdi>
      </div>
      <span className="secondary-line">{t('reviewOrderProgress', { held: format.quantity(held), posted: format.quantity(posted) })}</span>
    </>;
  };
  const actions = (order: QueueOrder) => <RowMenu id={'receiving-actions-' + order.id} label={t('recordActions', { name: order.orderNo })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={orderPath(order)}><Eye size={16} aria-hidden="true" />{t('openOrder', { order: order.orderNo })}</Link>
    </DropdownMenu.Item>
  </RowMenu>;
  const columns = [
    column('order', t('orderNo'), identity), column('supplier', t('supplier'), supplier),
    column('customer', t('customer'), customer), column('date', t('expectedDate'), expectedDate),
    column('progress', t('cartonsReceived'), progress), column('remaining', t('cartonsLeft'), remaining),
    column('status', t('status'), status), column('actions', t('actions'), actions),
  ];
  const renderCards = (items: readonly QueueOrder[]) => <ul className={cards.cards} aria-label={label}>
    {items.map(order => <li key={order.id}>
      <div className={cards.heading}><div>{identity(order)}<div className={styles.cardStatus}>{status(order)}</div></div>{actions(order)}</div>
      <dl className={cards.metadata}>
        <div><dt>{t('supplier')}</dt><dd>{supplier(order)}</dd></div>
        <div><dt>{t('customer')}</dt><dd>{customer(order)}</dd></div>
        <div><dt>{t('expectedDate')}</dt><dd>{expectedDate(order)}</dd></div>
        <div><dt>{t('cartonsLeft')}</dt><dd>{remaining(order)}</dd></div>
        <div className={styles.wide}><dt>{t('cartonsReceived')}</dt><dd>{progress(order)}</dd></div>
      </dl>
    </li>)}
  </ul>;

  return records.length
    ? <div className={styles.deliveries}><DataTable records={records} columns={columns} label={label} renderCards={renderCards} /></div>
    : <RecordState state={onClear ? 'noResults' : 'empty'} action={onClear} />;
}

export function FindingsTable({ records, onClear }: { records: Finding[]; onClear?: () => void }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const scope = useWarehouseScope();
  const [review, setReview] = useState<Finding | null>(null);
  const label = t('discrepancies');
  const receiptPath = (finding: Finding) => warehouseBookmark('/receipts/' + encodeURIComponent(finding.receiptId), scope.warehouseId);
  const type = (finding: Finding) => t(finding.type, { defaultValue: finding.type });
  const receipt = (finding: Finding) => <Link className="record-link" to={receiptPath(finding)}>{t('viewReceipt')}</Link>;
  const expected = (finding: Finding) => <bdi>{formatStockCount(finding.expected, format.language)}</bdi>;
  const actual = (finding: Finding) => <bdi>{formatStockCount(finding.actual, format.language)}</bdi>;
  const status = (finding: Finding) => <StatusBadge status={finding.status} />;
  const actions = (finding: Finding) => <RowMenu id={findingActionId(finding)} label={t('recordActions', { name: type(finding) })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={receiptPath(finding)}><Eye size={16} aria-hidden="true" />{t('viewReceipt')}</Link>
    </DropdownMenu.Item>
    {finding.status === 'open' && <DropdownMenu.Item className="menu-item" onSelect={() => setReview(finding)}>
      <FileCheck2 size={16} aria-hidden="true" />{t('reviewFinding')}
    </DropdownMenu.Item>}
  </RowMenu>;
  const columns = [
    column('type', t('discrepancyType'), type), column('receipt', t('receipt'), receipt),
    column('expected', t('expected'), expected), column('actual', t('actual'), actual),
    column('status', t('status'), (finding: Finding) => <>{status(finding)}
      {finding.status === 'resolved' && finding.note && <bdi className="secondary-line">{finding.note}</bdi>}</>),
    column('actions', t('actions'), actions),
  ];
  const renderCards = (items: readonly Finding[]) => <ul className={cards.cards} aria-label={label}>
    {items.map(finding => <li key={finding.id}>
      <div className={cards.heading}><div><strong>{type(finding)}</strong><div className={styles.cardStatus}>{status(finding)}</div></div>
        {actions(finding)}
      </div>
      <dl className={cards.metadata}>
        <div><dt>{t('expected')}</dt><dd>{expected(finding)}</dd></div>
        <div><dt>{t('actual')}</dt><dd>{actual(finding)}</dd></div>
        <div><dt>{t('receipt')}</dt><dd>{receipt(finding)}</dd></div>
        {finding.status === 'resolved' && finding.note && <div className={styles.wide}><dt>{t('resolutionNote')}</dt><dd><bdi>{finding.note}</bdi></dd></div>}
      </dl>
    </li>)}
  </ul>;

  return <>
    {records.length ? <DataTable records={records} columns={columns} label={label} renderCards={renderCards} />
      : <RecordState state={onClear ? 'noResults' : 'empty'} action={onClear} />}
    {review && <FindingReviewDialog finding={review} scope={scope} onClose={() => setReview(null)}
      returnFocus={() => document.getElementById(findingActionId(review))} />}
  </>;
}
