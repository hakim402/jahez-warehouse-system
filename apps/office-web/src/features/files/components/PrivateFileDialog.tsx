import { Download, FileText } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { useBlobUrl } from '../use-blob-url';
import { usePrivateFile } from '../files-api';
import styles from './PrivateFileDialog.module.css';

const fileExtensions: Record<string, string> = {
  'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/heic': 'heic', 'image/heif': 'heif',
  'application/pdf': 'pdf', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  'application/vnd.ms-excel': 'xls', 'text/csv': 'csv',
};

export function PrivateFileDialog({ scope, fileId, name, title = name, onClose, returnFocus }: {
  scope: WarehouseScope; fileId: string; name: string; title?: string; onClose: () => void; returnFocus?: () => HTMLElement | null;
}) {
  const { t } = useTranslation();
  const query = usePrivateFile(scope, fileId);
  const [failedBlob, setFailedBlob] = useState<Blob>();
  const url = useBlobUrl(query.data);
  const extension = query.data && fileExtensions[query.data.type];
  const filename = /\.[a-z0-9]{2,5}$/i.test(name) || !extension ? name : `${name}.${extension}`;
  return <OfficeDialog title={title} onClose={onClose} returnFocus={returnFocus} wide>
    <div className="office-dialog-body"><QueryState query={query}>
      {url && (query.data?.type.startsWith('image/') && query.data !== failedBlob ? <img className={styles.image} src={url} alt={title} onError={() => setFailedBlob(query.data)} /> :
        <div className={styles.document}><FileText size={32} aria-hidden="true" /><p>{t('attachmentReady')}</p></div>)}
    </QueryState></div>
    {url && query.data && <div className="office-dialog-actions"><a className="button" href={url} download={filename}><Download size={16} aria-hidden="true" />{t('download')}</a></div>}
  </OfficeDialog>;
}
