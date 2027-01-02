import { expensePdfHtml } from './expense-pdf-template';
import { lockExpenseRevision } from '../expenses/expense-lock';
import { NotFoundException, UnprocessableEntityException } from '@nestjs/common';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import type { PoolClient } from 'pg';
import sharp from 'sharp';
import { renderPrivatePdf } from '../../platform/private-pdf';
import type { StorageService } from '../../platform/storage.service';
import type { StorageDriver } from '../../platform/server-config';

export async function expensePdfSource(client: PoolClient, storage: StorageService, warehouse: string, id: string, version?: number, budget = { sourceBytes: 0, files: 0 }) {
  await lockExpenseRevision(client, id, 'read');
  const { rows: [expense] } = await client.query(
    `SELECT e.*, e.expense_date::text AS document_date, ec.name AS category, c.name AS customer, c.shipping_mark, o.order_no
     FROM expenses e JOIN expense_categories ec ON ec.id=e.category_id AND ec.tenant_id=e.tenant_id
     LEFT JOIN orders o ON o.id=e.order_id AND o.tenant_id=e.tenant_id
     LEFT JOIN parties c ON c.id=COALESCE(e.customer_id,o.customer_id) AND c.tenant_id=e.tenant_id
     WHERE e.id=$1 AND e.warehouse_id=$2 AND e.deleted_at IS NULL`, [id, warehouse]);
  if (!expense) throw new NotFoundException('Expense not found in this warehouse');
  if (version !== undefined && expense.version !== version) throw new UnprocessableEntityException('Expense changed. Generate a new PDF.');
  const { rows: files } = await client.query<{ id: string; original_name: string | null; content_type: string; provider: StorageDriver; object_key: string }>(
    `SELECT id,original_name,content_type,provider,object_key FROM files
     WHERE tenant_id=$3 AND warehouse_id=$2 AND (id=$4 OR (entity_type='expense' AND entity_id=$1))
     ORDER BY (id=$4) DESC,created_at,id LIMIT 26`, [id,warehouse,expense.tenant_id,expense.invoice_file_id]);
  if (expense.invoice_file_id && !files.some(file => file.id === expense.invoice_file_id)) {
    throw new UnprocessableEntityException('Expense invoice is unavailable');
  }
  if (files.length > 25) throw new UnprocessableEntityException('Too many expense evidence files for one PDF');
  budget.files += files.length;
  if (budget.files > 25) throw new UnprocessableEntityException('The invoice packet exceeds 25 evidence files; no partial PDF was generated');
  const images: { name: string; source: string }[] = [];
  for (const file of files) {
    if (!file.content_type.startsWith('image/')) continue;
    const stream = await storage.providerFor(file.provider).get(file.object_key);
    const chunks: Buffer[] = [];
    for await (const chunk of stream) {
      const bytes = Buffer.from(chunk); budget.sourceBytes += bytes.length;
      if (budget.sourceBytes > 64 * 1024 * 1024) { stream.destroy(); throw new UnprocessableEntityException('Expense evidence exceeds PDF limits'); }
      chunks.push(bytes);
    }
    const bytes = Buffer.concat(chunks);
    const image = sharp(bytes, { limitInputPixels: 40_000_000, failOn: 'error' });
    const metadata = await image.metadata();
    if (!['jpeg','png','webp','heif'].includes(metadata.format ?? '')) throw new UnprocessableEntityException('Unsupported evidence image');
    const normalized = await image.rotate().flatten({ background: '#ffffff' }).resize({ width: 1800, height: 1800, fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 90 }).toBuffer();
    images.push({ name: file.original_name || 'Evidence image', source: normalized.toString('base64') });
  }
  const assets = resolve(__dirname, '../../assets');
  const [css, logo, roboto, cairo] = await Promise.all([
    readFile(resolve(assets, 'expense-documents/expense-voucher.css'), 'utf8'),
    readFile(resolve(assets, 'receipt-documents/voucher-logo.png'), 'base64'),
    readFile(resolve(assets, 'expense-documents/roboto-latin.woff2'), 'base64'),
    readFile(resolve(assets, 'expense-documents/cairo-arabic.woff2'), 'base64'),
  ]);
  const html = expensePdfHtml(expense, images, files.filter(file => !file.content_type.startsWith('image/')).map(file => file.original_name || file.id), { css, logo, roboto, cairo });
  return html;
}

export async function renderExpensePdf(client: PoolClient, storage: StorageService, warehouse: string, id: string, version?: number) {
  return renderPrivatePdf(await expensePdfSource(client, storage, warehouse, id, version), { validateExpenseSheets: true });
}
