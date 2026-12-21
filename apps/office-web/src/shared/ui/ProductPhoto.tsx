import { useQuery } from '@tanstack/react-query';
import { Package } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { authenticatedBlob, useSession } from '../../app/session';
import { useBlobUrl } from '../../features/files/use-blob-url';
import { photoSource } from '../photo-source';
import { OfficeDialog } from './OfficeDialog';
import styles from './ProductPhoto.module.css';

export function isUploadedProductPhoto(photoUrl: string | null | undefined) {
  return /^\/api\/v1\/products\/photos\/[0-9a-f]{64}$/.test(photoUrl ?? '');
}

export function ProductPhoto({ photoUrl, file, previewName, previewLabel, fallback, className = 'product-thumbnail' }: {
  photoUrl?: string | null;
  file?: File | null;
  className?: string;
  previewName?: string;
  previewLabel?: string;
  fallback?: ReactNode;
}) {
  const { t } = useTranslation();
  const { session } = useSession();
  const uploaded = isUploadedProductPhoto(photoUrl);
  const { data } = useQuery({
    queryKey: ['catalog-photo', session?.user.tenantId, session?.user.id, photoUrl],
    enabled: Boolean(session && uploaded && !file),
    queryFn: ({ signal }) => authenticatedBlob(photoUrl!.slice('/api/v1'.length), { signal }),
    staleTime: Infinity,
  });
  const preview = useBlobUrl(file ?? (uploaded ? data : undefined));
  const src = file || uploaded ? preview : photoSource(photoUrl ?? null);
  const [opened, setOpened] = useState(false);
  const [failed, setFailed] = useState<string>();
  const image = src && src !== failed
    ? <img src={src} alt="" loading="lazy" referrerPolicy="no-referrer" onError={() => setFailed(src)} />
    : null;
  if (!image || !previewName) return <span className={className}>
    {image ?? fallback ?? <Package size={18} aria-hidden="true" />}
  </span>;
  return <>
    <button type="button" className={className + ' ' + styles.thumbnail}
      aria-label={(previewLabel ?? t('viewProductPhoto')) + ' · ' + previewName} onClick={() => setOpened(true)}>
      {image}
    </button>
    {opened && <OfficeDialog title={previewName} onClose={() => setOpened(false)} wide>
      <div className="office-dialog-body">
        <img className={styles.previewImage} src={src} alt={previewName} referrerPolicy="no-referrer" />
      </div>
    </OfficeDialog>}
  </>;
}
