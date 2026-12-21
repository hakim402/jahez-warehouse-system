import { Eye, FileText, Pencil, Plus, Trash2 } from 'lucide-react';
import { useMemo, useState } from 'react';
import { Link, useSearchParams } from 'react-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { useOfficeRecordWarehouseScope, type WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { ClearFilters, SearchField } from '../../../shared/ui/ListControls';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { WarehouseState } from '../../../shared/ui/WarehouseState';
import { useSession, authenticatedJson } from '../../../app/session';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import actions from '../../../shared/ui/RowActions.module.css';
import { PrivateFileDialog } from '../../files/components/PrivateFileDialog';
import { listOfficeFiles, useOfficeFile } from '../../files/files-api';
import { ImportedRecordLink } from '../components/ImportedRecordLink';
import { DeliveryNoteAction } from '../components/DeliveryNoteAction';
import { ImportDialog } from '../components/ImportDialog';
import { importDetailPath, useImportCounts, importKinds, importStatuses, uploadPurpose, useDeliveryNotes, useImports, type InvoiceImport } from '../imports-api';
import styles from './Imports.module.css';

type ImportRow = Pick<InvoiceImport, 'id' | 'sourceFileId' | 'kind' | 'createdAt' | 'committedEntityId'> & {
  sourceType?: InvoiceImport['sourceType'] | 'supplier_invoice';
  status: InvoiceImport['status'] | 'uploaded' | 'attached';
  originalName?: string | null;
};
const filterKinds = [...importKinds, 'delivery_note', 'supplier_invoice'] as const;
const filterStatuses = ['uploaded', 'attached', ...importStatuses] as const;
const rowKind = (row: ImportRow) => row.sourceType && row.sourceType !== 'invoice' ? row.sourceType : row.kind;

export default function ImportsPage() {
  const scope = useOfficeRecordWarehouseScope(true);
  const { t } = useTranslation();
  return scope.warehouseId ? <ImportHistory key={scope.queryKey('imports').join('/')} scope={scope} /> : <>
    <div className="workspace-heading"><h1>{t('invoiceImports')}</h1></div>
    <section className="surface workspace-panel"><WarehouseState active={scope.active} /></section>
  </>;
}

function ImportHistory({ scope }: { scope: WarehouseScope }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [upload, setUpload] = useState(false);
  const [search, setSearch] = useState('');
  const [kind, setKind] = useState('');
  const [status, setStatus] = useState('');
  const { session } = useSession();
  const cache = useQueryClient();
  const [params, setParams] = useSearchParams();
  const selectedFileId = params.get('file') ?? '';
  const preview = useOfficeFile(scope, selectedFileId);
  const [deleting, setDeleting] = useState<ImportRow>();
  const counts = useImportCounts(scope.warehouseId);
  const closePreview = () => setParams(previous => { previous.delete('file'); return previous; });
  const showFile = (id: string) => setParams(previous => { previous.set('file', id); return previous; });
  const remove = useMutation({
    mutationFn: (id: string) => authenticatedJson('/imports/' + encodeURIComponent(id), { method: 'DELETE' }),
    onSuccess: async () => {
      setDeleting(undefined);
      await Promise.all(['imports', 'delivery-notes', 'import-counts', 'trash', 'staff-inbox'].map(resource =>
        cache.invalidateQueries({ queryKey: [resource] })));
    },
  });
  const history = useImports(scope);
  const notes = useDeliveryNotes(scope);
  const sources = useQuery({
    queryKey: scope.queryKey('import-files'),
    queryFn: async ({ signal }) => {
      const groups = await Promise.allSettled([...Object.values(uploadPurpose), 'delivery_note', 'supplier_invoice'].map(purpose =>
        listOfficeFiles(scope.warehouseId!, { purpose }, signal),
      ));
      if (groups.every(group => group.status === 'rejected')) throw groups[0].reason;
      return groups.flatMap(group => group.status === 'fulfilled' && group.value.warehouseId === scope.warehouseId
        ? group.value.files : []);
    },
  });
  const files = useMemo(() => new Map(sources.data?.map(file => [file.id, file])), [sources.data]);
  const records = useMemo(() => {
    const imports = history.data ?? [];
    const imported = new Set(imports.map(item => item.sourceFileId));
    const pending = (notes.data ?? []).filter(note => note.status === 'uploaded' && !imported.has(note.fileId));
    const rows: ImportRow[] = [
      ...imports,
      ...Array.from(files.values()).filter(file => file.purpose === 'supplier_invoice').map((file): ImportRow => ({
        id: file.id, sourceFileId: file.id, sourceType: 'supplier_invoice', kind: 'purchase', status: 'attached',
        createdAt: file.createdAt, committedEntityId: null, originalName: file.originalName,
      })),
      ...pending.map((note): ImportRow => ({
        id: note.fileId, sourceFileId: note.fileId, sourceType: 'delivery_note', kind: 'purchase',
        createdAt: note.createdAt, committedEntityId: null, status: 'uploaded', originalName: note.originalName,
      })),
    ];
    const needle = search.trim().toLocaleLowerCase();
    return rows.filter(item => (!kind || kind === rowKind(item)) && (!status || status === item.status) &&
      (!needle || (files.get(item.sourceFileId)?.originalName ?? item.originalName ?? '')
        .toLocaleLowerCase().includes(needle)))
      .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  }, [history.data, notes.data, files, kind, status, search]);
  const clear = () => { setSearch(''); setKind(''); setStatus(''); };
  const filtered = Boolean(search || kind || status);
  const columns: RecordColumn<ImportRow>[] = [
    { id: 'file', header: t('importSource'), cell: ({ row }) => {
      const file = files.get(row.original.sourceFileId);
      return <div className={styles.file}><FileText size={18} aria-hidden="true" /><span>
        <strong><bdi>{file?.originalName || row.original.originalName || t(
          row.original.sourceType === 'delivery_note' ? 'deliveryNoteSource' : 'importSource',
        )}</bdi></strong>
        {file && <small>{t('importFileSize', { value: format.quantity(Math.ceil(file.sizeBytes / 1024)) })}</small>}
      </span></div>;
    } },
    { id: 'kind', header: t('importType'), cell: ({ row }) => t('importKind.' + rowKind(row.original)) },
    { id: 'created', header: t('importUploaded'), cell: ({ row }) => format.dateTime(row.original.createdAt) },
    { id: 'status', header: t('status'), cell: ({ row }) =>
      <span className={styles.badge} data-status={row.original.status}>{t('importStatus.' + row.original.status)}</span> },
    { id: 'action', header: t('actions'), cell: ({ row: { original: item } }) => {
      if (item.status === 'uploaded') {
        return <DeliveryNoteAction scope={scope} fileId={item.sourceFileId} action="start" />;
      }
      if (item.status === 'committed' && item.committedEntityId) {
        return <div className={actions.rowActions}><ImportedRecordLink kind={item.kind} id={item.committedEntityId} /></div>;
      }
      if (item.status === 'attached') return <button className={actions.edit} onClick={() => showFile(item.sourceFileId)}>
        <Eye size={15} aria-hidden="true" />{t('reviewPreview')}</button>;
      const draft = item.status === 'draft';
      const Icon = draft ? Pencil : Eye;
      const canDelete = session?.user.role === 'owner' && (draft || item.status === 'failed' || item.status === 'retake_requested');
      return <div className={actions.rowActions}>
        <Link className={actions.edit} to={importDetailPath(item.id, scope.warehouseId!)}>
          <Icon size={15} aria-hidden="true" />{t(draft ? 'edit' : item.status === 'failed' ? 'reportViewError' : 'importViewStatus')}</Link>
        {canDelete && <button className={'icon-button ' + actions.deleteRecord} title={t('moveToTrash')}
          aria-label={t('moveToTrash') + ' · ' + (files.get(item.sourceFileId)?.originalName ?? item.id)}
          onClick={() => { remove.reset(); setDeleting(item); }}><Trash2 size={16} aria-hidden="true" /></button>}
      </div>;
    } },
  ];
  return <>
    <div className="workspace-heading"><h1>{t('invoiceImports')}</h1>
      <button className="button button-primary" onClick={() => setUpload(true)}><Plus size={16} aria-hidden="true" />{t('createImport')}</button>
    </div>
    <section className={'surface workspace-panel ' + styles.history}>
      {counts.data && <div className={styles.counts}>
        {(['total', 'draft', 'failed'] as const).map(key => <span key={key}>{t(key === 'total' ? 'importTotals' : 'importStatus.' + key)}
          <b>{format.quantity(counts.data[key])}</b></span>)}
      </div>}
      <div className="table-toolbar">
        <SearchField label={t('importSearch')} value={search} onChange={setSearch} />
        <div className="workspace-actions">
          <FilterSelect label={t('importType')} value={kind} onChange={setKind} options={[
            { value: '', label: t('importAllTypes') }, ...filterKinds.map(value => ({ value, label: t('importKind.' + value) })),
          ]} />
          <FilterSelect label={t('status')} value={status} onChange={setStatus} options={[
            { value: '', label: t('allStatuses') }, ...filterStatuses.map(value => ({ value, label: t('importStatus.' + value) })),
          ]} />
          {filtered && <ClearFilters onClear={clear} />}
        </div>
      </div>
      {sources.isError && <p className="query-warning">{t('importMetadataError')} <button className="button" onClick={() => void sources.refetch()}>{t('retry')}</button></p>}
      {notes.isError && <p className="query-warning">{t('deliveryNoteLoadError')} <button className="button" onClick={() => void notes.refetch()}>{t('retry')}</button></p>}
      <div className={styles.historyBody}><QueryState query={history}>
        {records.length ? <DataTable key={[kind, status, search].join('|')} records={records} columns={columns} label={t('invoiceImports')} /> :
          <RecordState state={filtered ? 'noResults' : 'empty'} action={filtered ? clear : undefined} />}
      </QueryState></div>
      {history.data?.length === 100 && <p className={'muted-text ' + styles.notice}>{t('importHistoryLimit')}</p>}
    </section>
    {deleting && <OfficeDialog title={t('importDeleteTitle')} busy={remove.isPending} onClose={() => setDeleting(undefined)}>
      <div className="office-dialog-body"><strong><bdi>{files.get(deleting.sourceFileId)?.originalName ?? deleting.id}</bdi></strong>
        <p>{t('importDeleteWarning')}</p>{remove.isError && <p role="alert" className="field-error">{t('importDeleteError')}</p>}</div>
      <div className="office-dialog-actions">
        <button className="button" disabled={remove.isPending} onClick={() => setDeleting(undefined)}>{t('cancel')}</button>
        <button className="button button-danger" disabled={remove.isPending} onClick={() => remove.mutate(deleting.id)}>{t('moveToTrash')}</button>
      </div></OfficeDialog>}
    {selectedFileId && (preview.data && ['supplier_invoice', 'delivery_note'].includes(preview.data.purpose)
      ? <PrivateFileDialog scope={scope} fileId={selectedFileId} name={preview.data.originalName ?? t('importSource')} onClose={closePreview} />
      : <OfficeDialog title={t('importOpenDocument')} onClose={closePreview}><div className="office-dialog-body"><RecordState
        state={preview.isError || preview.data ? 'error' : 'loading'} /></div></OfficeDialog>)}
    {upload && <ImportDialog scope={scope} onClose={() => setUpload(false)} />}
  </>;
}
