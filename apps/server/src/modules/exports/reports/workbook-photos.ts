import type { ImageRange, Workbook, Worksheet } from 'exceljs';
import { imageSize } from 'image-size';
import type { CatalogPhoto } from './catalog-photo';

export async function prepareWorkbookPhotos(
  book: Workbook, sheet: Worksheet, urls: (string | null | undefined)[],
  photo: (source: string, signal: AbortSignal) => Promise<CatalogPhoto | null>,
) {
  const imageIds = new Map<string, number>();
  const photos = new Map<string, CatalogPhoto>();
  const sources = [...new Set(urls.filter((url): url is string => !!url))];
  let imageBytes = 0;
  const signal = AbortSignal.timeout(8000);
  for (let start = 0; start < sources.length && !signal.aborted && imageBytes < 20 * 1024 * 1024; start += 6) {
    const batch = sources.slice(start, start + 6);
    const loaded = await Promise.all(batch.map(source => photo(source, signal)));
    loaded.forEach((asset, index) => {
      if (asset && imageBytes + asset.buffer.length <= 20 * 1024 * 1024) {
        imageBytes += asset.buffer.length;
        photos.set(batch[index], asset);
      }
    });
  }

  function add(url: string | null | undefined, row: number, maxWidth: number, maxHeight: number) {
    const image = url ? photos.get(url) : undefined;
    if (!url || !image) return;
    let id = imageIds.get(url);
    if (id === undefined) {
      id = book.addImage({ base64: image.buffer.toString('base64'), extension: image.extension });
      imageIds.set(url, id);
    }
    const { width, height } = imageSize(image.buffer);
    const scale = Math.min(1, maxWidth / width, maxHeight / height);
    const top = { nativeCol: 2, nativeRow: row - 1, nativeColOff: emu(5), nativeRowOff: emu(5) };
    // Two markers keep the aspect ratio and produce a valid DrawingML anchor with editAs.
    const bottom = { ...top, nativeColOff: emu(5 + width * scale), nativeRowOff: emu(5 + height * scale) };
    sheet.addImage(id, { tl: top as ImageRange['tl'], br: bottom as ImageRange['br'] });
  }

  return { add };
}

function emu(pixels: number) {
  return Math.round(pixels * 9525);
}
