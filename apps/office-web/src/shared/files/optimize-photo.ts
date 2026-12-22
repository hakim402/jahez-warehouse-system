const photoMimeTypes = ['image/jpeg', 'image/png', 'image/webp', 'image/gif', 'image/avif', 'image/tiff'];
const photoExtensions = ['.jpg', '.jpeg', '.png', '.webp', '.gif', '.avif', '.tif', '.tiff'];
export const photoAccept = [...photoMimeTypes, ...photoExtensions].join(',');

export function canUploadPhoto(file: File) {
  return file.size > 0 && file.size <= 14 * 1024 * 1024 && (
    photoMimeTypes.includes(file.type) ||
    ((!file.type || file.type === 'application/octet-stream') &&
      photoExtensions.some(extension => file.name.toLowerCase().endsWith(extension)))
  );
}

export async function optimizePhoto(file: File, maxEdge = 1600): Promise<File> {
  // TIFF and other images the browser cannot decode can be converted by the API.
  let bitmap: ImageBitmap | undefined;
  try {
    bitmap = await createImageBitmap(file);
    const scale = Math.min(1, maxEdge / Math.max(bitmap.width, bitmap.height));
    if (scale === 1 && file.size <= 256 * 1024) return file;
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const context = canvas.getContext('2d');
    if (!context) return file;
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const format = file.type === 'image/jpeg' ? 'image/jpeg' : 'image/webp';
    const blob = await new Promise<Blob | null>(resolve => canvas.toBlob(resolve, format, 0.82));
    if (!blob || blob.size >= file.size) return file;
    return new File([blob], file.name.replace(/\.[^.]+$/, '') + (
      blob.type === 'image/jpeg' ? '.jpg' : blob.type === 'image/webp' ? '.webp' : '.png'
    ), { type: blob.type });
  } catch {
    return file;
  } finally {
    bitmap?.close();
  }
}
