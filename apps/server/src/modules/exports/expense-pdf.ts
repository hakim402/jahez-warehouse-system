import { NotFoundException, UnprocessableEntityException } from '@nestjs/common';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import type { PoolClient } from 'pg';
import sharp from 'sharp';
import { renderPrivatePdf } from '../../platform/private-pdf';
import type { StorageService } from '../../platform/storage.service';
import type { StorageDriver } from '../../platform/server-config';

const escape = (value: unknown) => String(value ?? '—').replace(/[&<>"']/g, char => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]!);

export async function renderExpensePdf(client: PoolClient, storage: StorageService, warehouse: string, id: string) {
  const { rows: [expense] } = await client.query(
    `SELECT e.*, e.expense_date::text AS document_date, ec.name AS category, c.name AS customer, c.shipping_mark, o.order_no
     FROM expenses e JOIN expense_categories ec ON ec.id=e.category_id AND ec.tenant_id=e.tenant_id
     LEFT JOIN orders o ON o.id=e.order_id AND o.tenant_id=e.tenant_id
     LEFT JOIN parties c ON c.id=COALESCE(e.customer_id,o.customer_id) AND c.tenant_id=e.tenant_id
     WHERE e.id=$1 AND e.warehouse_id=$2`, [id, warehouse]);
  if (!expense) throw new NotFoundException('Expense not found in this warehouse');
  const { rows: files } = await client.query<{ id: string; original_name: string | null; content_type: string; provider: StorageDriver; object_key: string }>(
    `SELECT id,original_name,content_type,provider,object_key FROM files
     WHERE tenant_id=$3 AND warehouse_id=$2 AND (id=$4 OR (entity_type='expense' AND entity_id=$1))
     ORDER BY created_at,id LIMIT 26`, [id,warehouse,expense.tenant_id,expense.invoice_file_id]);
  if (expense.invoice_file_id && !files.some(file => file.id === expense.invoice_file_id)) {
    throw new UnprocessableEntityException('Expense invoice is unavailable');
  }
  if (files.length > 25) throw new UnprocessableEntityException('Too many expense evidence files for one PDF');
  let sourceBytes = 0;
  const images: { name: string; source: string }[] = [];
  for (const file of files) {
    if (!file.content_type.startsWith('image/')) continue;
    const stream = await storage.providerFor(file.provider).get(file.object_key);
    const chunks: Buffer[] = [];
    for await (const chunk of stream) {
      const bytes = Buffer.from(chunk); sourceBytes += bytes.length;
      if (sourceBytes > 64 * 1024 * 1024) { stream.destroy(); throw new UnprocessableEntityException('Expense evidence exceeds PDF limits'); }
      chunks.push(bytes);
    }
    const bytes = Buffer.concat(chunks);
    const image = sharp(bytes, { limitInputPixels: 40_000_000, failOn: 'error' });
    const metadata = await image.metadata();
    if (!['jpeg','png','webp','heif'].includes(metadata.format ?? '')) throw new UnprocessableEntityException('Unsupported evidence image');
    const normalized = await image.rotate().flatten({ background: '#ffffff' }).resize({ width: 1800, height: 1800, fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 90 }).toBuffer();
    images.push({ name: file.original_name || 'Evidence image', source: normalized.toString('base64') });
  }
  const logo = (await readFile(resolve(__dirname, '../../assets/receipt-documents/voucher-logo.png'))).toString('base64');
  const date = expense.document_date;
  const detail = (label: string, value: unknown) => `<div><dt>${label}</dt><dd dir="auto">${escape(value)}</dd></div>`;
  const html = `<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
  <style>@page{size:A4 landscape;margin:12mm}*{box-sizing:border-box}body{margin:0;font:13px Arial,'Noto Sans',sans-serif;color:#211a34}header{display:flex;justify-content:space-between;align-items:center;border-bottom:2px solid #7350e9;padding-bottom:14px}header img{width:105px;max-height:65px;object-fit:contain}h1{font-size:27px;margin:8px 0}h2{font-size:18px;margin:0 0 10px}p{line-height:1.6}small,dt{color:#746b80}.ref{color:#6741c8;font-weight:bold}.amount{background:#f6f2ff;border:1px solid #e7def9;border-radius:12px;padding:20px;margin-top:22px}.amount strong{font-size:32px;margin-left:12px}dl{display:grid;grid-template-columns:repeat(3,1fr);gap:23px;margin:25px 0}dd{margin:6px 0 0;font-weight:bold;overflow-wrap:anywhere}.note{padding:14px;background:#faf8fd;border-radius:8px;white-space:pre-wrap;overflow-wrap:anywhere}.evidence{break-before:page}.evidence header{margin-bottom:10px}.image{height:145mm;display:flex;align-items:center;justify-content:center}.image img{max-width:100%;max-height:100%;object-fit:contain}.caption{font-size:11px;overflow-wrap:anywhere;color:#746b80}footer{font-size:10px;color:#82768f;margin-top:22px}</style></head><body>
  <header><div><small>YIWU JAHEZ TRADE CO., LTD. · 义乌市加赫梓贸易有限公司</small><h1>Expense statement / <span lang="ar" dir="rtl">بيان مصروف</span></h1><span class="ref">${escape(expense.expense_no)}</span></div><img alt="Jahez" src="data:image/png;base64,${logo}"></header>
  <section class="amount">Amount / <span lang="ar" dir="rtl">المبلغ</span><strong>${escape(expense.currency)} ${escape(Number(expense.amount).toLocaleString('en-US',{ minimumFractionDigits:2,maximumFractionDigits:2 }))}</strong></section>
  <dl>${detail('Expense date / تاريخ المصروف',date)}${detail('Category / الفئة',expense.category)}${detail('Customer / العميل',expense.customer)}${detail('Shipping mark / علامة الشحن',expense.shipping_mark)}${detail('Purchase order / أمر الشراء',expense.order_no)}${detail('Evidence images / صور الإثبات',images.length)}</dl>
  ${expense.no_invoice_note ? `<h2>No-invoice exception / <span lang="ar" dir="rtl">سبب عدم وجود فاتورة</span></h2><div class="note" dir="auto">${escape(expense.no_invoice_note)}</div>` : ''}
  ${files.length ? `<h2>Attached evidence / <span lang="ar" dir="rtl">الإثباتات المرفقة</span></h2><ul>${files.map(file=>`<li dir="auto">${escape(file.original_name || file.id)}${file.content_type.startsWith('image/') ? '' : ' — original file available separately in expense evidence'}</li>`).join('')}</ul>` : ''}
  <footer>${escape(expense.expense_no)} · Expense details and attached image evidence · Jahez Trade Co.</footer>
  ${images.map((image,index)=>`<section class="evidence"><header><h2>Evidence ${index+1} / ${images.length} · <span lang="ar" dir="rtl">إثبات المصروف</span></h2><span class="ref">${escape(expense.expense_no)}</span></header><p class="caption" dir="auto">${escape(image.name)}</p><div class="image"><img alt="Expense evidence ${index+1}" src="data:image/jpeg;base64,${image.source}"></div></section>`).join('')}
  </body></html>`;
  return renderPrivatePdf(html);
}
