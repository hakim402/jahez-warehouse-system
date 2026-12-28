import { Download, Image as ImageIcon } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { usePrivateFile, type OfficeFile } from '../../files/files-api';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useBlobUrl } from '../../files/use-blob-url';
import { PrivateFileDialog } from '../../files/components/PrivateFileDialog';
import styles from './ReceiptEvidence.module.css';

export function ReceiptEvidence({ scope, files, loading, error, retry, rowLabels }: {
  scope: ReturnType<typeof useWarehouseScope>;
  files: OfficeFile[] | undefined;
  loading: boolean;
  error: boolean;
  retry: () => void;
  rowLabels?: ReadonlyMap<string, string>;
}) {
  const { t } = useTranslation();
  if (loading) return <div className={styles.loading} role="status">{t('loadingRecords')}</div>;
  if (error) return <div className={styles.error} role="alert"><span>{t('evidenceLoadFailed')}</span><button type="button" className="button" onClick={retry}>{t('retry')}</button></div>;
  if (!files?.length) return <p className={styles.empty}>{t('noPhotoEvidence')}</p>;
  return <div className={styles.gallery}>{files.map((file) => <EvidenceItem key={file.id} scope={scope} file={file} rowLabels={rowLabels} />)}</div>;
}

function EvidenceItem({ scope, file, rowLabels }: {
  scope: ReturnType<typeof useWarehouseScope>; file: OfficeFile; rowLabels?: ReadonlyMap<string, string>;
}) {
  const { t } = useTranslation();
  const query = usePrivateFile(scope, file.id);
  const url = useBlobUrl(query.data);
  const [open, setOpen] = useState(false);
  const image = file.contentType.startsWith('image/');
  const name = file.originalName || t('photoEvidence');
  const kind = file.purpose === 'receipt_photo' && file.entityType === 'receipt_line' ? 'directEvidenceItemPhoto' :
    file.purpose === 'piece_photo' ? 'directEvidencePiecePhoto' : 'reviewEvidence_' + file.purpose;
  const typeLabel = t(kind, { defaultValue: t('directEvidenceUnknownType') });
  const targetLabel = file.entityType === 'receipt_line'
    ? rowLabels?.get(file.entityId ?? '') || t('directEvidenceUnidentifiedRow')
    : t(file.entityType === 'receipt' ? 'directWholeDelivery' : 'directEvidenceUnknownTarget');
  const title = rowLabels ? t('directEvidenceTitle', { kind: typeLabel, target: targetLabel }) : name;
  const caption = rowLabels ? <span className={styles.caption}>
    <strong>{typeLabel}</strong><bdi>{targetLabel}</bdi>
  </span> : <span>{name}</span>;
  if (query.isError) return <div className={styles.error} role="alert"><span>{t('evidenceLoadFailed')}</span><button type="button" className="button" onClick={() => { void query.refetch(); }}>{t('retry')}</button></div>;
  if (!url) return <div className={styles.placeholder} role="status"><ImageIcon size={22} aria-hidden="true" /><span>{t('loadingRecords')}</span></div>;
  if (!image) return <a className={styles.file} href={url} download={file.originalName || undefined}><Download size={20} aria-hidden="true" />{caption}</a>;
  return <>
    <button type="button" className={styles.photo} onClick={() => setOpen(true)} aria-label={t('viewPhoto', { name: title })}>
      <img src={url} alt="" loading="lazy" />{caption}
    </button>
    {open && <PrivateFileDialog scope={scope} fileId={file.id} name={name} title={title} onClose={() => setOpen(false)} />}
  </>;
}
