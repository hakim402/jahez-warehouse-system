import { BadRequestException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { imageSize } from 'image-size';
import sharp from 'sharp';
import type { PoolClient } from 'pg';

export const catalogPhotoPath = '/api/v1/products/photos/';
export const maxCatalogPhotoBytes = 14 * 1024 * 1024;
const maxStoredBytes = 5 * 1024 * 1024;
const maxInputPixels = 40_000_000;
const photoEdge = 1600;
const photoFormats = new Set(['jpg', 'png', 'webp', 'gif', 'avif', 'tiff']);
export const catalogPhotoDigest = /^[0-9a-f]{64}$/;

export type CatalogPhoto = { buffer: Buffer; extension: 'jpeg' | 'png' };

export async function validateProductPhoto(buffer: Buffer): Promise<CatalogPhoto> {
  if (buffer.length > 0 && buffer.length <= maxCatalogPhotoBytes) {
    try {
      const { type, width, height } = imageSize(buffer);
      if (type && photoFormats.has(type) && width > 0 && height > 0 && width * height <= maxInputPixels) {
        const input = sharp(buffer, { limitInputPixels: maxInputPixels, pages: 1 });
        const metadata = await input.metadata();
        if ((type === 'jpg' || type === 'png') && Math.max(width, height) <= photoEdge &&
          buffer.length <= 256 * 1024 && !metadata.orientation) {
          // Validate the pixels without re-encoding browser-optimized JPEG/PNG.
          await input.stats();
          return { buffer, extension: type === 'jpg' ? 'jpeg' : 'png' };
        }
        const image = input.autoOrient().resize({ width: photoEdge, height: photoEdge, fit: 'inside', withoutEnlargement: true });
        const extension = metadata.hasAlpha ? 'png' : 'jpeg';
        const optimized = await (extension === 'png' ? image.png({ palette: true }) : image.jpeg({ quality: 82 })).toBuffer();
        if (optimized.length <= maxStoredBytes) return { buffer: optimized, extension };
      }
    } catch {
      // Unsupported or unreadable image content is a validation failure.
    }
  }
  throw new BadRequestException('Choose a readable JPEG, PNG, WebP, GIF, AVIF, or TIFF image up to 14 MB and 40 megapixels.');
}

export async function saveProductPhoto(client: PoolClient, tenantId: string, photo: CatalogPhoto) {
  const digest = createHash('sha256').update(photo.buffer).digest('hex');
  await client.query(
    `INSERT INTO catalog_product_photos (tenant_id, digest, extension, image_bytes)
     VALUES ($1, $2, $3, $4) ON CONFLICT (tenant_id, digest) DO NOTHING`,
    [tenantId, digest, photo.extension, photo.buffer],
  );
  return catalogPhotoPath + digest;
}

export async function readProductPhoto(client: PoolClient, digest: string): Promise<CatalogPhoto | null> {
  if (!catalogPhotoDigest.test(digest)) return null;
  const { rows } = await client.query<CatalogPhoto>(
    'SELECT extension, image_bytes AS buffer FROM catalog_product_photos WHERE digest = $1', [digest],
  );
  return rows[0] ?? null;
}
