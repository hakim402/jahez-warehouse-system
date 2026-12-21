import { Plus } from 'lucide-react';
import { useMemo, useRef, useState, useSyncExternalStore } from 'react';
import { useSearchParams } from 'react-router';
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
import { PrivateFileDialog } from '../../files/components/PrivateFileDialog';
import { listOfficeFiles, useOfficeFile } from '../../files/files-api';
import { ImportActions } from '../components/ImportActions';
import { InvoiceThumbnail } from '../components/InvoiceThumbnail';
import { ImportDialog } from '../components/ImportDialog';
import { importDetailPath, useImportCounts, importKinds, importStatuses, uploadPurpose, useDeliveryNotes, useImports, type InvoiceImport } from '../imports-api';
import styles from './Imports.module.css';

type ImportRow = Pick<InvoiceImport, 'id' | 'sourceFileId' | 'kind' | 'createdAt' | 'committedEntityId'> & {
  sourceType?: InvoiceImport['sourceType'] | 'supplier_invoice';
  status: InvoiceImport['status'] | 'uploaded' | 'attached';
  originalName?: string | null;
};
const sourcePurposes = [...Object.values(uploadPurpose), 'delivery_note', 'supplier_invoice'];
const filterKinds = [...importKinds, 'delivery_note', 'supplier_invoice'] as const;
const filterStatuses = ['uploaded', 'attached', ...importStatuses] as const;
const cardLayout = window.matchMedia('(max-width: 700px)');
function subscribeToCardLayout(onChange: () => void) {
  cardLayout.addEventListener('change', onChange);
  return () => cardLayout.removeEventListener('change', onChange);
}
const isCardLayout = () => cardLayout.matches;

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
  const mobile = useSyncExternalStore(subscribeToCardLayout, isCardLayout);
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
  const dialogTriggerId = useRef('');
  const returnFocus = () => document.getElementById(dialogTriggerId.current);
  const showFile = (id: string, trigger: HTMLElement | null) => {
    dialogTriggerId.current = trigger?.id ?? '';
    setParams(previous => { previous.set('file', id); return previous; });
  };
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
      const groups = await Promise.allSettled(sourcePurposes.map(purpose =>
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
  const sourceName = (item: ImportRow) => files.get(item.sourceFileId)?.originalName || item.originalName ||
    t(item.sourceType === 'delivery_note' ? 'deliveryNoteSource' : 'importSource');
  const typeLabel = (item: ImportRow) => t('importKind.' + rowKind(item));
  const statusBadge = (item: ImportRow) =>
    <span className={styles.badge} data-status={item.status}>{t('importStatus.' + item.status)}</span>;
  const uploadedAt = (item: ImportRow) => <time dateTime={item.createdAt}>{format.dateTime(item.createdAt)}</time>;

  function source(item: ImportRow, includeType = false) {
    const file = files.get(item.sourceFileId);
    const name = sourceName(item);
    const size = file ? t('importFileSize', { value: format.quantity(Math.ceil(file.sizeBytes / 1024)) }) : '';
    const metadata = includeType ? [typeLabel(item), size].filter(Boolean).join(' · ') : size;
    return <div className={styles.file}>
      <InvoiceThumbnail scope={scope} fileId={item.sourceFileId} rowId={item.id} name={name}
        isImage={Boolean(file?.contentType.startsWith('image/'))}
        onPreview={trigger => showFile(item.sourceFileId, trigger)} />
      <span><strong><bdi>{name}</bdi></strong>{metadata && <small>{metadata}</small>}</span>
    </div>;
  }

  const actions = (item: ImportRow) => <ImportActions item={item} scope={scope} name={sourceName(item)}
    canDelete={session?.user.role === 'owner' && ['draft', 'failed', 'retake_requested'].includes(item.status)}
    onPreview={trigger => showFile(item.sourceFileId, trigger)}
    onDelete={trigger => { dialogTriggerId.current = trigger?.id ?? ''; remove.reset(); setDeleting(item); }} />;

  const columns: RecordColumn<ImportRow>[] = [
    { id: 'file', header: t('importSource'), cell: ({ row }) => source(row.original) },
    { id: 'kind', header: t('importType'), cell: ({ row }) => typeLabel(row.original) },
    { id: 'created', header: t('importUploaded'), cell: ({ row }) => uploadedAt(row.original) },
    { id: 'status', header: t('status'), cell: ({ row }) => statusBadge(row.original) },
    { id: 'action', header: t('actions'), cell: ({ row }) => actions(row.original) },
  ];

  const renderCards = (page: readonly ImportRow[]) => <ul className={styles.invoiceList} aria-label={t('invoiceImports')}>
    {page.map(item => <li key={item.id} className={styles.invoiceCard}>
      <div className={styles.cardHeader}>{source(item, true)}{actions(item)}</div>
      <div className={styles.cardMeta}>{statusBadge(item)}{uploadedAt(item)}</div>
    </li>)}
  </ul>;

  return <>
    <div className={'workspace-heading ' + styles.historyHeading}><h1>{t('invoiceImports')}</h1>
      <button className="button button-primary" onClick={() => setUpload(true)}><Plus size={16} aria-hidden="true" />{t('createImport')}</button>
    </div>
    <section className={'surface workspace-panel ' + styles.history}>
      {counts.data && <div className={styles.counts}>
        {(['total', 'draft', 'failed'] as const).map(key => <span key={key}>{t(key === 'total' ? 'importTotals' : 'importStatus.' + key)}
          <b>{format.quantity(counts.data[key])}</b></span>)}
      </div>}
      <div className={'table-toolbar ' + styles.historyFilters}>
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
        {records.length ? <DataTable key={[kind, status, search].join('|')} records={records} columns={columns}
          label={t('invoiceImports')} renderPage={mobile ? renderCards : undefined} /> :
          <RecordState state={filtered ? 'noResults' : 'empty'} action={filtered ? clear : undefined} />}
      </QueryState></div>
      {history.data?.length === 100 && <p className={'muted-text ' + styles.notice}>{t('importHistoryLimit')}</p>}
    </section>
    {deleting && <OfficeDialog title={t('importDeleteTitle')} busy={remove.isPending} returnFocus={returnFocus} onClose={() => setDeleting(undefined)}>
      <div className="office-dialog-body"><strong><bdi>{files.get(deleting.sourceFileId)?.originalName ?? deleting.id}</bdi></strong>
        <p>{t('importDeleteWarning')}</p>{remove.isError && <p role="alert" className="field-error">{t('importDeleteError')}</p>}</div>
      <div className="office-dialog-actions">
        <button className="button" disabled={remove.isPending} onClick={() => setDeleting(undefined)}>{t('cancel')}</button>
        <button className="button button-danger" disabled={remove.isPending} onClick={() => remove.mutate(deleting.id)}>{t('moveToTrash')}</button>
      </div></OfficeDialog>}
    {selectedFileId && (preview.data && sourcePurposes.includes(preview.data.purpose)
      ? <PrivateFileDialog scope={scope} fileId={selectedFileId} name={preview.data.originalName ?? t('importSource')} returnFocus={returnFocus} onClose={closePreview} />
      : <OfficeDialog title={t('importOpenDocument')} returnFocus={returnFocus} onClose={closePreview}><div className="office-dialog-body"><RecordState
        state={preview.isError || preview.data ? 'error' : 'loading'} /></div></OfficeDialog>)}
    {upload && <ImportDialog scope={scope} onClose={() => setUpload(false)} />}
  </>;
}
