import { createHash } from 'node:crypto';
import type { PoolClient } from 'pg';
import type { StoredPhoto } from '../../platform/photo';

export const catalogPhotoPath = '/api/v1/products/photos/';
export const catalogPhotoDigest = /^[0-9a-f]{64}$/;
export { normalizePhoto as validateProductPhoto, type StoredPhoto as CatalogPhoto } from '../../platform/photo';

export async function saveProductPhoto(client: PoolClient, tenantId: string, photo: StoredPhoto) {
  const digest = createHash('sha256').update(photo.buffer).digest('hex');
  await client.query(
    `INSERT INTO catalog_product_photos (tenant_id, digest, extension, image_bytes)
     VALUES ($1, $2, $3, $4) ON CONFLICT (tenant_id, digest) DO NOTHING`,
    [tenantId, digest, photo.extension, photo.buffer],
  );
  return catalogPhotoPath + digest;
}

export async function readProductPhoto(client: PoolClient, digest: string): Promise<StoredPhoto | null> {
  if (!catalogPhotoDigest.test(digest)) return null;
  const { rows } = await client.query<StoredPhoto>(
    'SELECT extension, image_bytes AS buffer FROM catalog_product_photos WHERE digest = $1', [digest],
  );
  return rows[0] ?? null;
}
