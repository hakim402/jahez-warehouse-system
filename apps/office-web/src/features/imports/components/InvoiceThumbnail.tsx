import { FileText } from 'lucide-react';
import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { usePrivateFile } from '../../files/files-api';
import { useBlobUrl } from '../../files/use-blob-url';
import styles from '../pages/Imports.module.css';

export function InvoiceThumbnail({ scope, fileId, rowId, name, isImage, onPreview }: {
  scope: WarehouseScope;
  fileId: string;
  rowId: string;
  name: string;
  isImage: boolean;
  onPreview: (trigger: HTMLElement) => void;
}) {
  const { t } = useTranslation();
  const slot = useRef<HTMLSpanElement>(null);
  const [visible, setVisible] = useState(false);
  const [failedImage, setFailedImage] = useState<string>();
  const source = usePrivateFile(scope, fileId, isImage && visible);
  const url = useBlobUrl(isImage && source.data?.type.startsWith('image/') ? source.data : undefined);

  useEffect(() => {
    const element = slot.current;
    if (!isImage || visible || !element) return;
    const observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        setVisible(true);
        observer.disconnect();
      }
    });
    observer.observe(element);
    return () => observer.disconnect();
  }, [isImage, visible]);

  return <span ref={slot} className={styles.fileSlot}>
    {url && url !== failedImage
      ? <button type="button" id={'import-thumbnail-' + rowId} className={styles.thumbnail} aria-label={t('importPreviewSource', { name })}
          onClick={event => onPreview(event.currentTarget)}>
          <img src={url} alt="" width={32} height={34} onError={() => setFailedImage(url)} />
        </button>
      : <FileText size={18} aria-hidden="true" />}
  </span>;
}
