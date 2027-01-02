import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { FileText, Image, ListFilter as TypeIcon, Package, RotateCcw, Tag, Trash2, Truck, UserRound } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../api/client';
import { authenticatedJson, useSession } from '../../app/session';
import { useRecordFormat } from '../../shared/format-record';
import { DataTable, type RecordColumn } from '../../shared/ui/DataTable';
import { ClearFilters } from '../../shared/ui/ListControls';
import { ListFilter, ListFilterBar, ListSearch } from '../../shared/ui/ListFilterBar';
import { OfficeDialog } from '../../shared/ui/OfficeDialog';
import { RecordState } from '../../shared/ui/RecordState';
import { RowMenu } from '../../shared/ui/RowMenu';
import styles from './TrashPage.module.css';

const definitions = {
  product: { label: 'product', Icon: Package },
  customer: { label: 'customer', Icon: UserRound },
  supplier: { label: 'supplier', Icon: Truck },
  product_photo: { label: 'productPhoto', Icon: Image },
  party_photo: { label: 'contactPhoto', Icon: Image },
  invoice_import: { label: 'trashInvoiceImport', Icon: FileText },
  expense: { label: 'expense', Icon: FileText },
  expense_category: { label: 'expenseCategory', Icon: Tag },
} as const;

type TrashItem = { id: string; name: string; kind: keyof typeof definitions; deletedAt: string; expiresAt: string };
type TrashPageResult = { items: TrashItem[]; hasMore: boolean };
type TrashAction = { item: TrashItem; command: 'restore' | 'delete' };
const menuId = (id: string) => 'trash-actions-' + id;

function TrashIdentity({ item }: { item: TrashItem }) {
  const { Icon } = definitions[item.kind];
  return <div className={styles.identity}>
    <span className={styles.icon}><Icon size={17} aria-hidden="true" /></span>
    <strong><bdi>{item.name}</bdi></strong>
  </div>;
}

export default function TrashPage() {
  const { t, i18n } = useTranslation();
  const format = useRecordFormat();
  const { session } = useSession();
  const cache = useQueryClient();
  const heading = useRef<HTMLHeadingElement>(null);
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState('');
  const [kind, setKind] = useState('');
  const [deleting, setDeleting] = useState<TrashItem>();
  const [notice, setNotice] = useState('');
  const queryKey = ['trash', session?.user.tenantId, session?.user.id] as const;
  const params = new URLSearchParams({ page: String(page) });
  if (kind) params.set('kind', kind);
  if (search.trim()) params.set('search', search.trim());
  const pageKey = [...queryKey, params.toString()];
  const query = useQuery({
    queryKey: pageKey,
    queryFn: ({ signal }) => authenticatedJson<TrashPageResult>('/trash?' + params, { signal }),
  });
  const action = useMutation({
    mutationFn: ({ item, command }: TrashAction) => {
      const path = '/trash/' + encodeURIComponent(item.id);
      return command === 'restore'
        ? authenticatedJson(path + '/restore', { method: 'POST' })
        : authenticatedJson(path, { method: 'DELETE' });
    },
    onSuccess: async (_, { item, command }) => {
      await cache.invalidateQueries({ queryKey });
      if (command === 'restore') {
        const related = item.kind === 'expense' ? ['expenses', 'exports', 'order-expense-packet'] : item.kind === 'expense_category' ? ['expense-categories'] :
          item.kind === 'invoice_import' ? ['imports', 'import-counts', 'delivery-notes', 'staff-inbox'] : ['catalog'];
        await Promise.all(related.map(key => cache.invalidateQueries({ queryKey: [key] })));
        heading.current?.focus();
      }
      if (page > 1 && !cache.getQueryData<TrashPageResult>(pageKey)?.items.length) setPage(page - 1);
      setNotice(command === 'restore' ? 'trashRestored' : 'trashDeleted');
      setDeleting(undefined);
    },
    onError: async (error) => {
      if (error instanceof ApiError && error.status === 404) {
        const result = await query.refetch();
        if (page > 1 && !result.data?.items.length) setPage(page - 1);
        setDeleting(undefined);
      }
    },
  });
  const unavailable = action.error instanceof ApiError && action.error.status === 404;
  const photo = action.variables?.item.kind === 'product_photo' || action.variables?.item.kind === 'party_photo';
  const failure = unavailable ? 'trashUnavailable' : action.variables?.command === 'delete' ? 'trashDeleteFailed' :
    action.error instanceof ApiError && action.error.status === 409 && photo ? 'trashPhotoConflict' : 'trashRestoreFailed';
  const filtered = Boolean(search.trim() || kind);
  function resetFeedback() { action.reset(); setNotice(''); }
  function paginate(to: number) { resetFeedback(); setPage(to); }
  function clearFilters() { setSearch(''); setKind(''); paginate(1); }

  const renderMenu = (item: TrashItem) => <RowMenu id={menuId(item.id)} label={t('recordActions', { name: item.name })} disabled={action.isPending}>
    <DropdownMenu.Item className="menu-item" onSelect={() => { resetFeedback(); action.mutate({ item, command: 'restore' }); }}>
      <RotateCcw size={16} aria-hidden="true" />{t('trashRestore')}
    </DropdownMenu.Item>
    <DropdownMenu.Separator />
    <DropdownMenu.Item className="menu-item" data-danger onSelect={() => { resetFeedback(); setDeleting(item); }}>
      <Trash2 size={16} aria-hidden="true" />{t('trashDeletePermanently')}
    </DropdownMenu.Item>
  </RowMenu>;

  const columns: RecordColumn<TrashItem>[] = [
    { id: 'name', header: t('name'), cell: ({ row }) => <TrashIdentity item={row.original} /> },
    { id: 'type', header: t('trashKind'), cell: ({ row }) => t(definitions[row.original.kind].label) },
    { id: 'deleted', header: t('trashDeletedAt'), cell: ({ row }) => format.dateTime(row.original.deletedAt) },
    { id: 'expires', header: t('trashExpiresAt'), cell: ({ row }) => format.dateTime(row.original.expiresAt) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => renderMenu(row.original) },
  ];

  return <>
    <div className="workspace-heading"><div>
      <h1 ref={heading} tabIndex={-1}>{t('trash')}</h1>
      <p className="muted-text">{t('trashRetention')}</p>
    </div></div>
    <section className="surface workspace-panel" aria-label={t('trash')}>
      <ListFilterBar>
        <ListSearch label={t('trashSearch')} value={search} onChange={value => { setSearch(value.slice(0, 200)); paginate(1); }}
          disabled={action.isPending} />
        <ListFilter icon={TypeIcon} label={t('trashKind')} value={kind} onChange={value => { setKind(value); paginate(1); }}
          disabled={action.isPending} options={[{ value: '', label: t('trashAllTypes') }, ...Object.entries(definitions).map(([value, type]) => ({
            value, label: t(type.label),
          }))]} />
        {filtered && !action.isPending && <ClearFilters onClear={clearFilters} />}
      </ListFilterBar>
      {notice && <p className="table-toolbar muted-text" role="status">{t(notice)}</p>}
      {action.error && !deleting && <p className="table-toolbar field-error" role="alert">{t(failure)}</p>}
      {query.isError ? <RecordState state="error" action={() => { void query.refetch(); }} /> :
        !query.data ? <RecordState state="loading" /> : query.data.items.length
          ? <DataTable records={query.data.items} columns={columns} label={t('trash')} paginate={false}
            renderCards={items => <ul className={styles.cards}>{items.map(item => <li key={item.id}>
              <div className={styles.cardHeading}><TrashIdentity item={item} />{renderMenu(item)}</div>
              <span className="secondary-line">{t(definitions[item.kind].label)}</span>
              <dl>
                <div><dt>{t('trashDeletedAt')}</dt><dd>{format.dateTime(item.deletedAt)}</dd></div>
                <div><dt>{t('trashExpiresAt')}</dt><dd>{format.dateTime(item.expiresAt)}</dd></div>
              </dl>
            </li>)}</ul>} />
          : <RecordState state={filtered ? 'noResults' : 'empty'} message={filtered ? undefined : t('trashEmpty')} />}
      {(page > 1 || query.data?.hasMore) && <div className="table-footer">
        <span>{t('pageNumber', { number: new Intl.NumberFormat(i18n.resolvedLanguage).format(page) })}</span>
        <nav className={styles.pageActions} aria-label={t('pagination')}>
          <button type="button" className="button" disabled={page === 1 || action.isPending} onClick={() => paginate(page - 1)}>{t('previousPage')}</button>
          <button type="button" className="button" disabled={!query.data?.hasMore || action.isPending} onClick={() => paginate(page + 1)}>{t('nextPage')}</button>
        </nav>
      </div>}
    </section>
    {deleting && <OfficeDialog title={t('trashDeletePermanently')} icon={Trash2} busy={action.isPending}
      returnFocus={() => document.getElementById(menuId(deleting.id)) ?? heading.current}
      onClose={() => { resetFeedback(); setDeleting(undefined); }}>
      <div className={'office-dialog-body ' + styles.confirm}>
        <TrashIdentity item={deleting} />
        <p>{t(deleting.kind === 'expense' ? 'trashDeleteExpenseHelp' : deleting.kind === 'invoice_import' ? 'trashDeleteInvoiceHelp' : 'trashDeleteHelp')}</p>
        {action.error && <p className="field-error" role="alert">{t(failure)}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={action.isPending} onClick={() => { resetFeedback(); setDeleting(undefined); }}>{t('cancel')}</button>
        <button type="button" className="button button-danger" disabled={action.isPending}
          onClick={() => action.mutate({ item: deleting, command: 'delete' })}>{t(action.isPending ? 'saving' : 'trashDeletePermanently')}</button>
      </div>
    </OfficeDialog>}
  </>;
}
