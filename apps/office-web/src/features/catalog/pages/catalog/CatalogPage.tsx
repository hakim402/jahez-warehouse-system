import { Pencil, Plus, Trash2, UserRound } from 'lucide-react';
import { useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useSession } from '../../../../app/session';
import { languages, type Language } from '../../../../app/i18n';
import { useRecordFormat } from '../../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../../shared/ui/DataTable';
import { ListTabs, SearchField } from '../../../../shared/ui/ListControls';
import { FilterSelect } from '../../../../shared/ui/FilterSelect';
import { ProductIdentity } from '../../../../shared/ui/ProductIdentity';
import { ProductPhoto } from '../../../../shared/ui/ProductPhoto';
import { RecordState } from '../../../../shared/ui/RecordState';
import { partyName, productName, productNameFields, useCatalog, type Party, type Product } from '../../catalog-api';
import { CatalogDeleteDialog } from './CatalogDeleteDialog';
import { CatalogEditor, catalogAction, type CatalogEditorState } from './CatalogEditor';
import styles from './CatalogPage.module.css';

const kindLabels = { product: 'products', supplier: 'suppliers', customer: 'customers' } as const;
type Kind = keyof typeof kindLabels;
type CatalogRow = Product | Party;
const empty: CatalogRow[] = [];
const catalogLanguages = Object.keys(languages) as Language[];

export default function CatalogPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const catalog = useCatalog();
  const { session } = useSession();
  const [kind, setKind] = useState<Kind>('product');
  const [search, setSearch] = useState('');
  const [nameLanguage, setNameLanguage] = useState<Language | ''>('');
  const [photoStatus, setPhotoStatus] = useState('');
  const [deleting, setDeleting] = useState<CatalogRow>();
  const [editor, setEditor] = useState<CatalogEditorState>();
  const records = useMemo(() => {
    if (!catalog.data) return empty;
    return kind === 'product' ? catalog.data.products : catalog.data.parties.filter((party) => party.type === kind);
  }, [catalog.data, kind]);
  const filtered = useMemo(() => {
    const needle = search.trim().toLocaleLowerCase(format.language);
    return records.filter((record) => {
      const terms = 'type' in record ? [record.name, record.nameCn, record.shippingMark] :
        [record.nameEn, record.nameAr, record.nameCn, record.modelNo, record.sku];
      if (needle && !terms.some((term) => term?.toLocaleLowerCase(format.language).includes(needle))) return false;
      if ('type' in record) return true;
      if (nameLanguage && !record[productNameFields[nameLanguage]]) return false;
      return !photoStatus || (photoStatus === 'with' ? Boolean(record.photoUrl) : !record.photoUrl);
    });
  }, [records, search, nameLanguage, photoStatus, format.language]);

  const columns: RecordColumn<CatalogRow>[] = kind === 'product' ? [
    { id: 'name', header: t('product'), cell: ({ row: { original: record } }) => {
      if ('type' in record) return null;
      return <ProductIdentity product={record} showModel={false} previewPhoto />;
    } },
    { id: 'model', header: t('modelNo'), cell: ({ row: { original: record } }) => 'type' in record ? null :
      <div><bdi>{record.modelNo || '—'}</bdi>
        {record.sku && <span className="secondary-line">{t('sku')} <bdi>{record.sku}</bdi></span>}</div> },
    { id: 'languages', header: t('namesAvailable'), cell: ({ row: { original: record } }) =>
      'type' in record ? null : <div className={styles.languageTags}>{catalogLanguages
        .filter((language) => Boolean(record[productNameFields[language]]))
        .map((language) => <span key={language} lang={language}>{languages[language].label}</span>)}</div> },
  ] : [
    { id: 'name', header: t('name'), cell: ({ row: { original: record } }) => {
      if (!('type' in record)) return null;
      const name = partyName(record, format.language);
      return <div className="product-identity">
        <ProductPhoto photoUrl={record.photoUrl} previewName={name} previewLabel={t('viewContactPhoto')}
          fallback={<UserRound size={18} aria-hidden="true" />} />
        <div><bdi>{name}</bdi>
          {record.nameCn && format.language !== 'zh-Hans' &&
            <bdi lang="zh-Hans" className="secondary-line">{record.nameCn}</bdi>}</div>
      </div>;
    } },
    { id: 'mark', header: t('shippingMark'), cell: ({ row }) =>
      <bdi>{'shippingMark' in row.original ? row.original.shippingMark || '—' : '—'}</bdi> },
    { id: 'contact', header: t('catalogContact'), cell: ({ row: { original: record } }) =>
      'type' in record ? <div className={styles.partyContact}>
        <bdi dir="ltr">{record.defaultWhatsAppNumber || '—'}</bdi>
        {record.email && <bdi dir="ltr" className="secondary-line">{record.email}</bdi>}
      </div> : null },
    { id: 'address', header: t('address'), cell: ({ row }) =>
      <bdi>{'address' in row.original ? row.original.address || '—' : '—'}</bdi> },
  ];
  columns.push({ id: 'actions', header: () => <span className="sr-only">{t('edit')}</span>, cell: ({ row: { original: record } }) => {
    const label = 'type' in record ? partyName(record, format.language) :
      productName(record, format.language) || record.modelNo;
    return <div className={styles.rowActions}>
      <button type="button" className={styles.edit} onClick={() => setEditor('type' in record
        ? { kind: record.type, record } : { kind: 'product', record })}>
        <Pencil size={14} aria-hidden="true" />{t('edit')}
      </button>
      {session?.user.role === 'owner' && <button type="button" className={'icon-button ' + styles.deleteRecord}
        title={t('deleteCatalogRecord')} aria-label={[t('deleteCatalogRecord'), label].filter(Boolean).join(' ')}
        onClick={() => setDeleting(record)}>
        <Trash2 size={16} aria-hidden="true" />
      </button>}
    </div>;
  } });
  const items = (Object.keys(kindLabels) as Kind[]).map((item) => ({
    id: item, name: t(kindLabels[item]),
    count: item === 'product' ? catalog.data?.products.length ?? 0 :
      catalog.data?.parties.filter((party) => party.type === item).length ?? 0,
  }));
  function clear() {
    setSearch(''); setNameLanguage(''); setPhotoStatus('');
  }

  return (
    <>
      <div className="workspace-heading">
        <h1>{t('catalog')}</h1>
        <button type="button" className="button button-primary" onClick={() => setEditor({ kind })}>
          <Plus size={16} aria-hidden="true" />{t(catalogAction[kind].add)}
        </button>
      </div>
      <section className="surface workspace-panel" aria-label={t('catalog')}>
        <ListTabs items={items} selected={kind} onChange={(item) => { setKind(item); clear(); }}
          label={t('catalog')} end={t('catalogShared')} />
        <div className="table-toolbar">
          <SearchField label={t(kind === 'product' ? 'searchProducts' : 'searchParties')} value={search} onChange={setSearch} />
          {kind === 'product' && <div className="workspace-actions">
            <FilterSelect label={t('nameLanguage')} value={nameLanguage}
              onChange={(value) => setNameLanguage(value as Language | '')}
              options={[{ value: '', label: t('nameLanguage') }, ...catalogLanguages.map((language) =>
                ({ value: language, label: languages[language].label, lang: language }))]} />
            <FilterSelect label={t('photoStatus')} value={photoStatus} onChange={setPhotoStatus}
              options={[{ value: '', label: t('photoStatus') }, { value: 'with', label: t('withPhoto') },
                { value: 'without', label: t('withoutPhoto') }]} />
          </div>}
        </div>
        {catalog.isError ? <RecordState state="error" action={() => { void catalog.refetch(); }} /> :
          !catalog.data ? <RecordState state="loading" /> :
            filtered.length ? <DataTable key={kind} records={filtered} columns={columns} label={t(kindLabels[kind])} /> :
              records.length ? <RecordState state="noResults" action={clear} /> : <RecordState state="empty" />}
      </section>
      {deleting && <CatalogDeleteDialog record={deleting} queryKey={catalog.queryKey} onClose={() => setDeleting(undefined)} />}
      {editor && <CatalogEditor editor={editor} queryKey={catalog.queryKey} onClose={() => setEditor(undefined)} />}
    </>
  );
}
