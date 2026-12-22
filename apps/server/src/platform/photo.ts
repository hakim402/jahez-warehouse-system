import { BadRequestException } from '@nestjs/common';
import { imageSize } from 'image-size';
import sharp from 'sharp';

export const maxPhotoBytes = 14 * 1024 * 1024;
const maxStoredBytes = 5 * 1024 * 1024;
const maxInputPixels = 40_000_000;
const photoFormats = new Set(['jpg', 'png', 'webp', 'gif', 'avif', 'tiff']);

export type StoredPhoto = { buffer: Buffer; extension: 'jpeg' | 'png' };

export async function normalizePhoto(buffer: Buffer, photoEdge = 1600, keepOptimizedBytes = true): Promise<StoredPhoto> {
  if (buffer.length > 0 && buffer.length <= maxPhotoBytes) {
    try {
      const { type, width, height } = imageSize(buffer);
      if (type && photoFormats.has(type) && width > 0 && height > 0 && width * height <= maxInputPixels) {
        const input = sharp(buffer, { limitInputPixels: maxInputPixels, pages: 1 });
        const metadata = await input.metadata();
        if (keepOptimizedBytes && (type === 'jpg' || type === 'png') && Math.max(width, height) <= photoEdge &&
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
