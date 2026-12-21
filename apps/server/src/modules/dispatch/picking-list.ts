import { ServiceUnavailableException } from '@nestjs/common';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import sharp from 'sharp';
import { renderPrivatePdf } from '../../platform/private-pdf';

const assets = resolve(__dirname, '../../assets/dispatch-documents');
const date = new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeZone: 'UTC' });
const count = new Intl.NumberFormat('en-GB');
let rendering = false;

type PickingLine = {
  brand: string | null;
  product: { nameEn: string | null; nameAr: string | null; nameCn: string | null; modelNo: string | null; sku?: string | null; photoUrl?: string | null };
  allocations: { receiptNo: string; receiptLineId: string; cartons: number; qty?: number | null }[];
};
type PickingData = {
  warehouse: string;
  photos: ReadonlyMap<string, string>;
  dispatch: {
    dispatchNo: string; dispatchedAt: string; customerName: string | null;
    customerMark: string | null; destination: string | null;
    lines: PickingLine[]; totals: { cartons: number };
  };
};

export async function pickingThumbnail(buffer: Buffer) {
  const thumbnail = await sharp(buffer).resize(144, 144, { fit: 'inside', withoutEnlargement: true })
    .webp({ quality: 80 }).toBuffer();
  return 'data:image/webp;base64,' + thumbnail.toString('base64');
}

export async function renderPickingList(load: () => Promise<PickingData>) {
  // Limit Chromium and image work to one picking list per API process.
  if (rendering) throw new ServiceUnavailableException('Picking list renderer is busy. Try again shortly.');
  rendering = true;
  try {
    const { dispatch, warehouse, photos } = await load();
    const [css, logo, template] = await Promise.all([
      readFile(resolve(assets, 'picking-list.css'), 'utf8'),
      readFile(resolve(assets, 'logo.png'), 'base64'),
      readFile(resolve(assets, 'picking-list.html'), 'utf8'),
    ]);
    const suffix = dispatch.dispatchNo.replace(/^DSP-/, '');
    const reference = 'PICK-' + suffix;
    const lots = dispatch.lines.flatMap(line => line.allocations);
    const pieces = lots.some(lot => lot.qty == null) ? null : lots.reduce((total, lot) => total + (lot.qty ?? 0), 0);
    const values: Record<string, string> = {
      logo: 'data:image/png;base64,' + logo,
      reference: escapeHtml(reference),
      dispatchNo: escapeHtml(dispatch.dispatchNo),
      warehouse: escapeHtml(warehouse),
      date: date.format(new Date(dispatch.dispatchedAt)),
      customer: escapeHtml(dispatch.customerName),
      mark: escapeHtml(dispatch.customerMark),
      destination: escapeHtml(dispatch.destination),
      cartons: formatCount(dispatch.totals.cartons),
      pieces: formatCount(pieces),
      lots: formatCount(new Set(lots.map(lot => lot.receiptLineId)).size),
      rows: dispatch.lines.map(line => pickingRows(line, photos)).join(''),
    };
    const body = template.replace(/{{(\w+)}}/g, (_, key: string) => values[key] ?? '');
    const bytes = await renderPrivatePdf(`<!doctype html><html lang="en"><head><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
      <title>Picking list ${values.dispatchNo}</title><style>${css}</style></head><body>${body}</body></html>`);
    return { bytes, fileName: reference.replace(/[^A-Za-z0-9_-]/g, '_') + '.pdf' };
  } finally {
    rendering = false;
  }
}

function pickingRows(line: PickingLine, photos: ReadonlyMap<string, string>) {
  const { product } = line;
  const name = product.nameEn || product.nameCn || product.nameAr || product.modelNo || product.sku || line.brand;
  const photo = product.photoUrl ? photos.get(product.photoUrl) : undefined;
  const code = [...new Set([product.sku, product.modelNo].filter(Boolean))].join(' · ');
  const details = [code ? `<b><bdi>${escapeHtml(code)}</bdi></b>` : '',
    product.nameCn && name !== product.nameCn ? `<span class="cn" lang="zh-Hans">${escapeHtml(product.nameCn)}</span>` : '']
    .filter(Boolean).join(' · ');
  const identity = `<div class="product">${photo ? `<img class="thumb" src="${photo}" alt="">` : ''}
    <div class="product-copy"><strong><bdi>${escapeHtml(name)}</bdi></strong>${details ? `<span class="desc">${details}</span>` : ''}</div></div>`;
  return line.allocations.map(lot => {
    const packing = lot.qty != null && lot.cartons > 0 && lot.qty % lot.cartons === 0 ? lot.qty / lot.cartons : null;
    return `<tr><td>${identity}</td><td class="lot">${escapeHtml(lot.receiptNo)}</td><td class="num">${formatCount(lot.cartons)}</td>
      <td class="num">${formatCount(packing)}</td><td class="num">${formatCount(lot.qty)}</td>
      <td class="actual"><span class="blank"></span></td></tr>`;
  }).join('');
}

function formatCount(value: number | null | undefined) {
  return value == null ? '—' : count.format(value);
}

function escapeHtml(value: string | null) {
  return (value || '—').replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;').replaceAll("'", '&#39;');
}
