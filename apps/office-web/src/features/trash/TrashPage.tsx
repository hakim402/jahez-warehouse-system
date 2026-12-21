import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { RotateCcw } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../api/client';
import { authenticatedJson, useSession } from '../../app/session';
import { useRecordFormat } from '../../shared/format-record';
import { DataTable, type RecordColumn } from '../../shared/ui/DataTable';
import { RecordState } from '../../shared/ui/RecordState';

type TrashItem = {
  id: string;
  name: string;
  kind: 'product' | 'supplier' | 'customer' | 'product_photo' | 'party_photo' | 'invoice_import' | 'expense_category';
  deletedAt: string;
  expiresAt: string;
};
type TrashPageResult = { items: TrashItem[]; hasMore: boolean };
const labels = { expense_category: 'expenseCategory', invoice_import: 'invoiceImports', product: 'product', supplier: 'supplier', customer: 'customer', product_photo: 'productPhoto', party_photo: 'contactPhoto' } as const;

export default function TrashPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const { session } = useSession();
  const cache = useQueryClient();
  const [page, setPage] = useState(1);
  const queryKey = ['trash', session?.user.tenantId, session?.user.id] as const;
  const query = useQuery({
    queryKey: [...queryKey, page],
    queryFn: ({ signal }) => authenticatedJson<TrashPageResult>('/trash?page=' + page, { signal }),
  });
  const restore = useMutation({
    mutationFn: (item: TrashItem) => authenticatedJson('/trash/' + encodeURIComponent(item.id) + '/restore', { method: 'POST' }),
    onSuccess: async (_result, item) => {
      if (item.kind === 'expense_category') await cache.invalidateQueries({ queryKey: ['expense-categories'] });
      if (item.kind === 'invoice_import') await Promise.all(['imports', 'import-counts', 'delivery-notes', 'staff-inbox'].map(key => cache.invalidateQueries({ queryKey: [key] })));
      await Promise.all([cache.invalidateQueries({ queryKey }), cache.invalidateQueries({ queryKey: ['catalog'] })]);
      if (page > 1 && !cache.getQueryData<TrashPageResult>([...queryKey, page])?.items.length) setPage(page - 1);
    },
    onError: (error) => {
      if (error instanceof ApiError && error.status === 404) void query.refetch();
    },
  });
  const columns: RecordColumn<TrashItem>[] = [
    { id: 'name', header: t('name'), cell: ({ row }) => <bdi>{row.original.name}</bdi> },
    { id: 'type', header: t('trashKind'), cell: ({ row }) => t(labels[row.original.kind]) },
    { id: 'deleted', header: t('trashDeletedAt'), cell: ({ row }) => format.dateTime(row.original.deletedAt) },
    { id: 'expires', header: t('trashExpiresAt'), cell: ({ row }) => format.dateTime(row.original.expiresAt) },
    { id: 'restore', header: () => <span className="sr-only">{t('trashRestore')}</span>, cell: ({ row }) =>
      <button type="button" className="button" disabled={restore.isPending} onClick={() => restore.mutate(row.original)}>
        <RotateCcw size={15} aria-hidden="true" />{t(restore.isPending && restore.variables?.id === row.original.id ? 'trashRestoring' : 'trashRestore')}
      </button> },
  ];
  const photo = restore.variables?.kind === 'product_photo' || restore.variables?.kind === 'party_photo';
  const failure = restore.error instanceof ApiError && restore.error.status === 404 ? 'trashUnavailable' :
    restore.error instanceof ApiError && restore.error.status === 409 && photo
      ? 'trashPhotoConflict' : 'trashRestoreFailed';

  return <>
    <div className="workspace-heading"><h1>{t('trash')}</h1></div>
    <section className="surface workspace-panel" aria-label={t('trash')}>
      <div className="table-toolbar">{t('trashRetention')}</div>
      {restore.error && <p className="table-toolbar field-error" role="alert">{t(failure)}</p>}
      {query.isError ? <RecordState state="error" action={() => { void query.refetch(); }} /> :
        !query.data ? <RecordState state="loading" /> : query.data.items.length
          ? <DataTable records={query.data.items} columns={columns} label={t('trash')} footer={<></>} />
          : <RecordState state="empty" message={t('trashEmpty')} />}
      {(page > 1 || query.data?.hasMore) && <div className="table-toolbar">
        <button type="button" className="button" disabled={page === 1 || restore.isPending}
          onClick={() => { restore.reset(); setPage(page - 1); }}>{t('previousPage')}</button>
        <button type="button" className="button" disabled={!query.data?.hasMore || restore.isPending}
          onClick={() => { restore.reset(); setPage(page + 1); }}>{t('nextPage')}</button>
      </div>}
    </section>
  </>;
}
