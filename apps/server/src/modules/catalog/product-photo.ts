import { BadRequestException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { imageSize } from 'image-size';
import type { PoolClient } from 'pg';

export const catalogPhotoPath = '/api/v1/products/photos/';
export const maxCatalogPhotoBytes = 5 * 1024 * 1024;
export const catalogPhotoDigest = /^[0-9a-f]{64}$/;

type Photo = { buffer: Buffer; extension: 'jpeg' | 'png' };

export function validateProductPhoto(buffer: Buffer): Photo {
  if (buffer.length > 0 && buffer.length <= maxCatalogPhotoBytes) {
    try {
      const { type, width, height } = imageSize(buffer);
      if ((type === 'jpg' || type === 'png') && width > 0 && height > 0 && width * height <= 16_000_000) {
        return { buffer, extension: type === 'jpg' ? 'jpeg' : 'png' };
      }
    } catch {
      // Invalid headers use the same validation error as unsupported images.
    }
  }
  throw new BadRequestException('Choose a JPEG or PNG up to 5 MB and 16 megapixels.');
}

export async function saveProductPhoto(client: PoolClient, tenantId: string, photo: Photo) {
  const digest = createHash('sha256').update(photo.buffer).digest('hex');
  await client.query(
    `INSERT INTO catalog_product_photos (tenant_id, digest, extension, image_bytes)
     VALUES ($1, $2, $3, $4) ON CONFLICT (tenant_id, digest) DO NOTHING`,
    [tenantId, digest, photo.extension, photo.buffer],
  );
  return catalogPhotoPath + digest;
}

export async function readProductPhoto(client: PoolClient, digest: string): Promise<Photo | null> {
  if (!catalogPhotoDigest.test(digest)) return null;
  const { rows } = await client.query<Photo>(
    'SELECT extension, image_bytes AS buffer FROM catalog_product_photos WHERE digest = $1', [digest],
  );
  return rows[0] ?? null;
}
