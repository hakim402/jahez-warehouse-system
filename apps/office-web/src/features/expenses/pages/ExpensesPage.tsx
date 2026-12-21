import { ExportLink } from '../../reports/components/ExportLink';
import { ArrowDown, ArrowUp, ClipboardList, Ellipsis, Eye, FileText, MessageSquareText, Plus, SlidersHorizontal } from 'lucide-react';
import { useId, useMemo, useRef, useState } from 'react';
import { DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { Link, useSearchParams } from 'react-router';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { useCardLayout } from '../../../shared/ui/use-card-layout';
import { DateRangeFilter } from '../../../shared/ui/DateRangeFilter';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { ClearFilters, SearchField } from '../../../shared/ui/ListControls';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { PrivateFileDialog } from '../../files/components/PrivateFileDialog';
import { ExpenseFilterSheet, defaultExpenseFilters, matchesExpense, type ExpenseFilters } from '../components/ExpenseFilterSheet';
import { ExpenseAttachment, ExpenseEvidenceCaption } from '../components/ExpenseAttachment';
import { ExpenseDialog } from '../components/ExpenseDialog';
import { categoryName, useExpenseCategories, useExpenses, type Expense } from '../expenses-api';
import styles from './ExpensesPage.module.css';

const noExpenses: Expense[] = [];

export default function ExpensesPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const scope = useWarehouseScope();
  const query = useExpenses(scope);
  const categories = useExpenseCategories();
  const [params, setParams] = useSearchParams();
  const importedId = params.get('expenseId');
  const [recording, setRecording] = useState(() => params.get('record') === '1');
  const [selection, setSelection] = useState<{ item: Expense; view: 'actions' | 'details' | 'evidence' }>();
  const dialogTrigger = useRef('');
  const returnFocus = () => document.getElementById(dialogTrigger.current);
  const open = (item: Expense, view: 'actions' | 'details' | 'evidence', triggerId: string) => {
    dialogTrigger.current = triggerId;
    setSelection({ item, view });
  };
  const close = () => setSelection(undefined);
  const mobile = useCardLayout();
  const [showSheet, setShowSheet] = useState(false);
  const [moreFilters, setMoreFilters] = useState(false);
  const filtersId = useId();
  const [search, setSearch] = useState('');
  const [filters, setFilters] = useState(defaultExpenseFilters);
  const { category, customer, evidence, from, to, oldest } = filters;
  const changeFilter = <K extends keyof ExpenseFilters>(key: K, value: ExpenseFilters[K]) =>
    setFilters(previous => ({ ...previous, [key]: value }));
  const rows = query.data ?? noExpenses;
  const needle = search.trim().toLocaleLowerCase(format.language);
  const searched = useMemo(() => rows.filter(row => (!importedId || row.id === importedId) && (!needle ||
    [row.expenseNo, row.customerName, row.customerMark, row.orderNo, row.categoryName].some(value =>
      value?.toLocaleLowerCase(format.language).includes(needle)))), [rows, importedId, needle, format.language]);
  const filtered = useMemo(() => searched.filter(row => matchesExpense(row, filters))
    .sort((a, b) => oldest ? a.expenseDate.localeCompare(b.expenseDate) : b.expenseDate.localeCompare(a.expenseDate)),
    [searched, filters, oldest]);
  const customers = Array.from(new Map(rows.filter((row) => row.customerId).map((row) => [row.customerId!, {
    value: row.customerId!, label: [row.customerName, row.customerMark].filter(Boolean).join(' · ') || row.customerId!,
  }])).values());
  const categoryOptions = categories.data?.map((item) => ({ value: item.id, label: categoryName(item, format.language) })) ??
    Array.from(new Map(rows.map((row) => [row.categoryId, { value: row.categoryId, label: row.categoryName }])).values());
  const categoryNames = useMemo(() => new Map(categories.data?.map((item) => [item.id, categoryName(item, format.language)])), [categories.data, format.language]);
  const categoryChoices = [{ value: '', label: t('expenseAllCategories') }, ...categoryOptions];
  const customerChoices = [{ value: '', label: t('allCustomers') }, ...customers];
  const evidenceChoices = [{ value: '', label: t('expenseAllEvidence') }, { value: 'invoice', label: t('expenseInvoiceAttached') },
    { value: 'exception', label: t('exceptionNoted') }];
  const clear = () => { setSearch(''); setFilters(defaultExpenseFilters); };
  const activeFilters = Object.values(filters).filter(Boolean).length;
  const hasFilters = Boolean(needle || category || customer || evidence || from || to);
  const SortIcon = oldest ? ArrowUp : ArrowDown;

  const number = new Intl.NumberFormat(format.language, { maximumFractionDigits: 2 });
  function amount(cents: bigint) {
    const fractional = number.formatToParts(Number(cents % 100n) / 100)
      .filter(part => part.type === 'decimal' || part.type === 'fraction').map(part => part.value).join('');
    return number.format(cents / 100n) + fractional;
  }
  const cents = (item: Expense) => BigInt(Math.round(item.amount * 100));
  // Each source amount has two decimals. Sum minor units so the total stays exact at the history limit.
  const totals = new Map<string, bigint>();
  for (const item of filtered) totals.set(item.currency, (totals.get(item.currency) ?? 0n) + cents(item));
  const categoryLabel = (item: Expense) => categoryNames.get(item.categoryId) || item.categoryName;
  const date = (item: Expense) => <time dateTime={item.expenseDate}>{format.date(item.expenseDate)}</time>;
  const sort = (label: string) => <button type="button" className={styles.sort} onClick={() => changeFilter('oldest', !oldest)}
    aria-label={t(oldest ? 'newestFirst' : 'oldestFirst')}>{label}<SortIcon size={13} aria-hidden="true" /></button>;
  const identity = (item: Expense, withDate = false) => <div className={styles.identity}>
    <ExpenseAttachment item={item} scope={scope} onPreview={trigger => open(item, 'evidence', trigger.id)} />
    <span><strong>{categoryLabel(item)}</strong><span className={styles.secondary}><bdi>{item.expenseNo}</bdi>{withDate && <> · {date(item)}</>}</span></span>
  </div>;
  const figure = (item: Expense) => <bdi className={styles.amount}><small>{item.currency}</small> <strong>{amount(cents(item))}</strong></bdi>;
  const order = (item: Expense) => item.orderId ? <Link className={styles.orderLink} to={'/orders/' + item.orderId}>
    <bdi>{item.orderNo || t('orderDetails')}</bdi></Link> : null;
  const buyer = (item: Expense) => <div className={styles.buyer}>
    <bdi>{item.customerName || '—'}</bdi>
    {item.customerMark && <bdi className={styles.secondary}>{item.customerMark}</bdi>}{order(item)}
  </div>;
  const evidenceBadge = (item: Expense) => {
    const Icon = item.invoiceFileId ? FileText : MessageSquareText;
    const id = 'expense-evidence-' + item.id;
    return <button id={id} type="button" className={item.invoiceFileId ? styles.invoice : styles.exception}
      onClick={() => open(item, 'evidence', id)}><Icon size={14} aria-hidden="true" />
      {t(item.invoiceFileId ? 'expenseInvoiceAttached' : 'exceptionNoted')}</button>;
  };

  function actions(item: Expense) {
    const id = 'expense-actions-' + item.id;
    if (mobile) return <button id={id} type="button" className={'icon-button ' + styles.menuTrigger}
      aria-haspopup="dialog" aria-label={t('expenseActions', { name: item.expenseNo })}
      onClick={() => open(item, 'actions', id)}><Ellipsis size={20} aria-hidden="true" /></button>;
    return <DropdownMenu.Root>
      <DropdownMenu.Trigger id={id} className={'icon-button ' + styles.menuTrigger} aria-label={t('expenseActions', { name: item.expenseNo })}>
        <Ellipsis size={20} aria-hidden="true" />
      </DropdownMenu.Trigger>
      <DropdownMenu.Portal>
        <DropdownMenu.Content className={'menu-content ' + styles.menu} align="end" sideOffset={5} collisionPadding={10}>
          <DropdownMenu.Item className="menu-item" onSelect={() => open(item, 'details', id)}>
            <Eye size={16} aria-hidden="true" />{t('expenseView')}
          </DropdownMenu.Item>
          <DropdownMenu.Item className="menu-item" onSelect={() => open(item, 'evidence', id)}>
            {item.invoiceFileId ? <FileText size={16} aria-hidden="true" /> : <MessageSquareText size={16} aria-hidden="true" />}
            {t(item.invoiceFileId ? 'viewInvoice' : 'expenseViewException')}
          </DropdownMenu.Item>
          {item.orderId && <DropdownMenu.Item asChild><Link className="menu-item" to={'/orders/' + item.orderId}>
            <ClipboardList size={16} aria-hidden="true" />{t('expenseOpenOrder')}
          </Link></DropdownMenu.Item>}
        </DropdownMenu.Content>
      </DropdownMenu.Portal>
    </DropdownMenu.Root>;
  }

  const columns: RecordColumn<Expense>[] = [
    { id: 'expense', header: t('expenseNo'), cell: ({ row }) => identity(row.original) },
    { id: 'date', header: () => sort(t('expenseDate')), cell: ({ row }) => date(row.original) },
    { id: 'customer', header: t('expenseCustomerOrder'), cell: ({ row }) => buyer(row.original) },
    { id: 'evidence', header: t('invoiceEvidence'), cell: ({ row }) => evidenceBadge(row.original) },
    { id: 'amount', header: () => <span className={styles.amount}>{t('amount')}</span>, cell: ({ row }) => figure(row.original) },
    { id: 'actions', header: () => <span className="sr-only">{t('actions')}</span>, cell: ({ row }) => actions(row.original) },
  ];

  const renderCards = (page: readonly Expense[]) => <ul className={styles.expenseList} aria-label={t('expenses')}>
    {page.map(item => <li className={styles.expenseCard} key={item.id}>
      <div className={styles.cardHeader}>{identity(item, true)}{actions(item)}</div>
      <div className={styles.cardMeta}>
        <div><bdi>{item.customerName || '—'}</bdi><ExpenseEvidenceCaption item={item} scope={scope} /></div>
        {figure(item)}
      </div>
    </li>)}
  </ul>;
  const summary = <div className={styles.summary} aria-live="polite">
        <div>{t('expenseMatching')} <strong>{format.quantity(filtered.length)}</strong></div>
        {totals.size > 0 && <div>{t('expenseCurrencyTotals')} {[...totals].sort(([a], [b]) => a.localeCompare(b)).map(([currency, total]) =>
          <bdi key={currency}><small>{currency}</small> <strong>{amount(total)}</strong></bdi>)}</div>}
      </div>;
  const selected = selection?.item;
  return <>
    <div className={'workspace-heading ' + styles.heading}>
      <h1>{t('expenses')}</h1>
      <div className="workspace-actions">
        {scope.warehouseId && <ExportLink kind="expenses" filters={{ from, to, customerId: customer }} />}
        <button type="button" className="button button-primary" disabled={!scope.warehouseId} onClick={() => setRecording(true)}>
          <Plus size={16} aria-hidden="true" />{t('recordExpense')}
        </button>
      </div>
    </div>
    <section className={'surface workspace-panel ' + styles.history}><WarehouseGate scope={scope}><QueryState query={query}>
      {importedId && <div className="table-toolbar"><Link className="button" to="/expenses">{t('importAllExpenses')}</Link></div>}
      {!mobile && summary}
      <div className={'table-toolbar ' + styles.toolbar}>
        <SearchField label={t(mobile ? 'expenseSearchShort' : 'searchExpenses')} value={search} onChange={setSearch} />
        {!mobile && <>
          <FilterSelect label={t('category')} value={category} onChange={value => changeFilter('category', value)} options={categoryChoices} />
          <FilterSelect label={t('invoiceEvidence')} value={evidence} onChange={value => changeFilter('evidence', value)} options={evidenceChoices} />
        </>}
        <button type="button" className="button" aria-haspopup={mobile ? 'dialog' : undefined}
          aria-expanded={mobile ? showSheet : moreFilters} aria-controls={mobile ? undefined : filtersId}
          onClick={() => mobile ? setShowSheet(true) : setMoreFilters(!moreFilters)}>
          <SlidersHorizontal size={15} aria-hidden="true" />{t('expenseMoreFilters')}
          {mobile && activeFilters > 0 && <span className={styles.filterCount}>{format.quantity(activeFilters)}</span>}
        </button>
      </div>
      {mobile && summary}
      {!mobile && moreFilters && <div id={filtersId} className={'table-toolbar ' + styles.extraFilters}>
        <FilterSelect label={t('customer')} value={customer} onChange={value => changeFilter('customer', value)} options={customerChoices} />
        <DateRangeFilter label={t('expenseDate')} from={from} to={to} onFromChange={value => changeFilter('from', value)}
          onToChange={value => changeFilter('to', value)} />
        {sort(t(oldest ? 'newestFirst' : 'oldestFirst'))}
      </div>}
      {hasFilters && <div className={styles.clear}><ClearFilters onClear={clear} /></div>}
      {filtered.length ? <DataTable key={[importedId, search, category, evidence, customer, from, to, oldest].join('|')}
        records={filtered} columns={columns} label={t('expenses')} renderCards={renderCards} /> :
        <RecordState state={hasFilters ? 'noResults' : 'empty'} action={hasFilters ? clear : undefined} />}
      <p className={styles.limit}>{t('expenseLimit')}</p>
    </QueryState></WarehouseGate></section>
    {showSheet && <ExpenseFilterSheet initial={filters} rows={searched} categories={categoryChoices}
      customers={customerChoices} evidenceOptions={evidenceChoices} onClose={() => setShowSheet(false)}
      onApply={next => { setFilters(next); setShowSheet(false); }} />}
    {selected && selection.view === 'actions' && <OfficeDialog bottomSheet title={selected.expenseNo} onClose={close} returnFocus={returnFocus}>
      <div className={styles.sheetActions}>
        <button type="button" onClick={() => setSelection({ item: selected, view: 'details' })}>
          <Eye size={18} />{t('expenseView')}</button>
        <button type="button" onClick={() => setSelection({ item: selected, view: 'evidence' })}>
          {selected.invoiceFileId ? <FileText size={18} /> : <MessageSquareText size={18} />}
          {t(selected.invoiceFileId ? 'viewInvoice' : 'expenseViewException')}</button>
        {selected.orderId && <Link to={'/orders/' + selected.orderId}><ClipboardList size={18} />{t('expenseOpenOrder')}</Link>}
      </div>
    </OfficeDialog>}
    {recording && <ExpenseDialog scope={scope} onClose={() => { setRecording(false); if (params.has('record')) setParams({}, { replace: true }); }} />}
    {selected && selection.view === 'evidence' && (selected.invoiceFileId
      ? <PrivateFileDialog scope={scope} fileId={selected.invoiceFileId} name={selected.expenseNo + '-invoice'}
          onClose={close} returnFocus={returnFocus} />
      : <OfficeDialog title={t('noInvoiceNote')} onClose={close} returnFocus={returnFocus}>
        <div className={'office-dialog-body ' + styles.note}><strong>{selected.expenseNo}</strong><p>{selected.noInvoiceNote}</p></div>
      </OfficeDialog>)}
    {selected && selection.view === 'details' && <OfficeDialog title={selected.expenseNo} onClose={close} returnFocus={returnFocus}>
      <dl className={'office-dialog-body ' + styles.detail}>
        <div><dt>{t('category')}</dt><dd>{categoryLabel(selected)}</dd></div>
        <div><dt>{t('amount')}</dt><dd>{figure(selected)}</dd></div>
        <div><dt>{t('expenseDate')}</dt><dd>{date(selected)}</dd></div>
        <div><dt>{t('expenseCustomerOrder')}</dt><dd>{buyer(selected)}</dd></div>
      </dl>
    </OfficeDialog>}
  </>;
}
