import { PackageCheck, PackageOpen, Stamp, Tag, Truck } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useSearchParams } from 'react-router';
import { useRecordFormat } from '../../../shared/format-record';
import { ListFilter, ListFilterBar, ListSearch } from '../../../shared/ui/ListFilterBar';
import { ClearFilters, ListTabs } from '../../../shared/ui/ListControls';
import { QueryState } from '../../../shared/ui/QueryState';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { useProducts } from '../../catalog/catalog-api';
import { HeldReceipts } from '../../receiving/reviews/ReviewQueues';
import reviewStyles from '../../receiving/reviews/Reviews.module.css';
import { ExportLink } from '../../reports/components/ExportLink';
import { StockTable } from '../components/StockTable';
import { formatStockCount, sumStockCounts } from '../stock-count';
import { useWarehouseData, type Movement } from '../warehouse-api';
import styles from './InventoryPage.module.css';

const tabs = ['balances', 'held', 'movements', 'age'] as const;
type InventoryTab = typeof tabs[number];
const stockFilters = [
  { field: 'customerMark', label: 'shippingMark', all: 'allShippingMarks', icon: Stamp },
  { field: 'supplierName', label: 'supplier', all: 'allSuppliers', icon: Truck },
  { field: 'brand', label: 'brand', all: 'allBrands', icon: Tag },
] as const;
const noFilters = { customerMark: '', supplierName: '', brand: '' };

export default function InventoryPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const data = useWarehouseData(['balances', 'age', 'movements', 'queue']);
  const [params, setParams] = useSearchParams();
  const tab = tabs.find(item => item === params.get('tab')) ?? 'balances';
  const setTab = (value: InventoryTab) => {
    const next = new URLSearchParams(params);
    if (value === 'balances') next.delete('tab');
    else next.set('tab', value);
    setParams(next);
  };
  const balances = data.balances.data ?? [];
  const movements = Array.from(new Map(data.movements.data?.pages.flatMap(page => page.movements)
    .map(row => [row.id, row])).values());
  const metrics = [
    { key: 'reviewAvailableStock', Icon: PackageCheck, query: data.balances, count: sumStockCounts(balances.map(row => row.cartons)) },
    { key: 'reviewHeldStock', Icon: PackageOpen, query: data.queue, count: sumStockCounts((data.queue.data ?? []).map(order => order.pendingCartons ?? 0)) },
  ];

  return <>
    <div className="workspace-heading">
      <h1>{t('inventory')}</h1>
      {data.scope.warehouseId && <ExportLink kind={tab === 'movements' ? 'stock_movements' : 'inventory'} />}
    </div>
    <WarehouseGate scope={data.scope}>
      <div className={reviewStyles.metrics}>
        {metrics.map(({ key, Icon, query, count }) => <section key={key}
          className={['surface workspace-panel', reviewStyles.metric, styles.summaryCard].join(' ')}>
          <span className={reviewStyles.metricIcon} data-held={key === 'reviewHeldStock'}><Icon size={20} aria-hidden="true" /></span>
          <div><span>{t(key)}</span><QueryState query={query}>
            <strong>{t('reviewCartonCount', { value: formatStockCount(count, format.language) })}</strong>
          </QueryState></div>
        </section>)}
      </div>
      <section className={'surface workspace-panel ' + styles.inventory} aria-label={t('inventory')}>
        <ListTabs selected={tab} onChange={setTab} label={t('inventory')} items={tabs.map(id => ({
          id, name: t(id === 'held' ? 'reviewHeldReceipts' : id),
          count: id === 'held' ? undefined : id === 'movements' ? (data.movements.data ? movements.length : undefined) : data[id].data?.length,
          partial: id === 'movements' && data.movements.hasNextPage,
        }))} />
        {tab === 'held' ? (
          data.scope.warehouseId && <HeldReceipts warehouseId={data.scope.warehouseId} />
        ) : (
          <StockView key={JSON.stringify([data.scope.warehouseId, tab])} tab={tab} data={data} movements={movements} />
        )}
      </section>
    </WarehouseGate>
  </>;
}

function StockView({ tab, data, movements }: {
  tab: Exclude<InventoryTab, 'held'>;
  data: ReturnType<typeof useWarehouseData>;
  movements: Movement[];
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [search, setSearch] = useState('');
  const [filters, setFilters] = useState(noFilters);
  const catalog = useProducts(Boolean(data.scope.warehouseId));
  const products = new Map(catalog.data?.map(product => [product.id, product]));
  const query = data[tab];
  const records = tab === 'movements' ? movements : data[tab].data ?? [];
  const needle = search.trim().toLocaleLowerCase(format.language);
  const hasFilters = Boolean(needle || Object.values(filters).some(Boolean));
  const filtered = records.filter(row => {
    if (!stockFilters.every(({ field }) => !filters[field] || filters[field] === row[field])) return false;
    if (!needle) return true;
    const product = products.get(row.productId ?? '');
    return [...Object.values(row.product), product?.nameEn, product?.nameAr, product?.nameCn, product?.modelNo, product?.sku]
      .some(value => value?.toLocaleLowerCase(format.language).includes(needle));
  });
  const clear = () => { setSearch(''); setFilters(noFilters); };

  return <>
    <ListFilterBar>
      <ListSearch label={t('searchProducts')} value={search} onChange={setSearch} />
      {stockFilters.map(({ field, label, all, icon }) => {
        const options = [...new Set(records.flatMap(row => row[field] ? [row[field]] : []))]
          .sort((left, right) => left.localeCompare(right, format.language));
        return <ListFilter key={field} icon={icon} label={t(label)} value={filters[field]}
          onChange={value => setFilters(current => ({ ...current, [field]: value }))}
          options={[{ value: '', label: t(all) }, ...options.map(value => ({ value, label: value }))]} />;
      })}
      {hasFilters && <ClearFilters onClear={clear} />}
    </ListFilterBar>
    <QueryState query={query}>
      <StockTable key={JSON.stringify([needle, filters])} records={filtered} products={products} kind={tab}
        onClear={hasFilters ? clear : undefined} />
    </QueryState>
    {tab === 'movements' && data.movements.hasNextPage && <div className="table-footer">
      <span>{t('loadedMovements', { value: format.quantity(movements.length) })}</span>
      <button type="button" className="button" disabled={data.movements.isFetchingNextPage}
        onClick={() => void data.movements.fetchNextPage()}>{t('loadMore')}</button>
    </div>}
  </>;
}
