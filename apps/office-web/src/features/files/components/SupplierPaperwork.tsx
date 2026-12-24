import { Eye, FileText } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { QueryState } from '../../../shared/ui/QueryState';
import type { OfficeFile } from '../files-api';
import { PrivateFileDialog } from './PrivateFileDialog';
import styles from './SupplierPaperwork.module.css';

export function isSupplierPaperwork(file: OfficeFile) {
  return file.purpose === 'supplier_receipt' || file.purpose === 'supplier_invoice';
}

export function SupplierPaperwork({ scope, query, reviewLayout = false }: {
  scope: WarehouseScope;
  reviewLayout?: boolean;
  query: { data: OfficeFile[] | undefined; isError: boolean; isFetching: boolean; refetch: () => Promise<unknown> };
}) {
  const { t } = useTranslation();
  const [selected, setSelected] = useState<OfficeFile>();
  const documents = query.data?.filter(isSupplierPaperwork) ?? [];
  return <section className={reviewLayout ? styles.reviewPanel : 'surface workspace-panel ' + styles.panel} aria-label={t('reviewPaperwork')}>
    {reviewLayout ? <div className={styles.reviewHeading}><h2>{t('reviewPaperwork')}</h2>
      {query.data && !query.isError && <span>{t('reviewFileCount', { count: documents.length })}</span>}</div> :
      <h2 className="panel-heading">{t('reviewPaperwork')}</h2>}
    <QueryState query={query}>
      {documents.length ? <ul className={styles.list}>{documents.map(file => <li key={file.id}>
        <span className={styles.icon}><FileText size={17} aria-hidden="true" /></span>
        <div className={styles.label}><strong>{t('reviewEvidence_' + file.purpose)}</strong>
          {file.originalName && <bdi className="secondary-line">{file.originalName}</bdi>}</div>
        <button type="button" className="button" onClick={() => setSelected(file)}>
          {reviewLayout && <Eye size={15} aria-hidden="true" />}{t('reviewPreview')}
        </button>
      </li>)}</ul> : <p className={styles.empty}>{t('reviewNoPaperwork')}</p>}
    </QueryState>
    {selected && <PrivateFileDialog scope={scope} fileId={selected.id}
      name={selected.originalName || t('reviewEvidence_' + selected.purpose)} onClose={() => setSelected(undefined)} />}
  </section>;
}
