import { useQuery } from '@tanstack/react-query';
import { Package } from 'lucide-react';
import { useState } from 'react';
import { authenticatedBlob, useSession } from '../../app/session';
import { useBlobUrl } from '../../features/files/use-blob-url';
import { photoSource } from '../photo-source';

export function isUploadedProductPhoto(photoUrl: string | null | undefined) {
  return /^\/api\/v1\/products\/photos\/[0-9a-f]{64}$/.test(photoUrl ?? '');
}

export function ProductPhoto({ photoUrl, file, className = 'product-thumbnail' }: {
  photoUrl?: string | null;
  file?: File | null;
  className?: string;
}) {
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
  const [failed, setFailed] = useState<string>();
  return <span className={className}>
    {src && src !== failed
      ? <img src={src} alt="" loading="lazy" referrerPolicy="no-referrer" onError={() => setFailed(src)} />
      : <Package size={18} aria-hidden="true" />}
  </span>;
}
