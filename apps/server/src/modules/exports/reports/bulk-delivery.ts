import { resolve } from 'node:path';
import { Workbook } from 'exceljs';
import type { PoolClient } from 'pg';
import type { CatalogPhoto } from './catalog-photo';
import { FilterQuery, type ReportFilters } from './filters';
import { prepareWorkbookPhotos } from './workbook-photos';

interface GoodsRow {
  receipt: string; customer: string | null; status: string; sender: string | null;
  brand: string | null; model: string | null; arabic: string | null; english: string | null;
  chinese: string | null; material: string | null; photo: string | null; cartons: number;
  pack: number | null; pieces: number | null; volume: number | null; weight: number | null;
}
export interface BulkDeliveries {
  type: 'bulk_customer_deliveries';
  rows: GoodsRow[];
  filters: ReportFilters;
}

export async function bulkDeliveries(client: PoolClient, warehouse: string, filters: ReportFilters): Promise<BulkDeliveries> {
  const q = new FilterQuery('r.warehouse_id', warehouse).add('r.source', 'customer_delivery')
    .dateRange('r.received_at', filters).uuid("COALESCE(v.confirmed_customer_id, r.customer_id, (r.delivery->>'customerId')::uuid)", filters.customerId);
  if (filters.status) q.add('v.status', filters.status);
  const { rows } = await client.query<GoodsRow>(`
    SELECT r.receipt_no AS receipt, v.status,
      COALESCE(a.snapshot->>'customerName', c.name, r.delivery->>'proposedCustomerName') AS customer,
      COALESCE(a.snapshot->>'sender', r.delivery->>'sender') AS sender,
      COALESCE(line->>'brand', rl.brand) AS brand, COALESCE(line->>'modelNo', p.model_no) AS model,
      COALESCE(line->>'nameAr', p.name_ar) AS arabic,
      concat_ws(chr(10), COALESCE(line->>'description', line->>'nameEn', line->>'observedName', p.name_en),
        NULLIF(line->>'customerNote', '')) AS english,
      COALESCE(line->>'nameCn', p.name_cn) AS chinese,
      COALESCE(line->>'material', line#>>'{deliveryGoods,material}') AS material,
      COALESCE(line->>'photoUrl', p.photo_url) AS photo,
      (line->>'cartons')::int AS cartons, (line->>'unitsPerCarton')::int AS pack,
      (line->>'totalUnits')::int AS pieces, (line->>'cbm')::float8 AS volume,
      (line->>'weightKg')::float8 AS weight
    FROM receipts r JOIN receipt_reviews v ON v.receipt_id=r.id
    LEFT JOIN receipt_approvals a ON a.receipt_id=r.id
    LEFT JOIN parties c ON c.id=COALESCE(v.confirmed_customer_id,r.customer_id,(r.delivery->>'customerId')::uuid)
    LEFT JOIN LATERAL (SELECT actual_lines FROM receipt_review_revisions
      WHERE review_id=v.id AND a.receipt_id IS NULL ORDER BY revision DESC LIMIT 1) rev ON true
    CROSS JOIN LATERAL jsonb_array_elements(COALESCE(a.snapshot->'lines', rev.actual_lines)) WITH ORDINALITY AS goods(line,pos)
    LEFT JOIN products p ON a.receipt_id IS NULL AND p.id=(line->>'productId')::uuid
    LEFT JOIN receipt_lines rl ON a.receipt_id IS NULL AND rl.id=(line->>'receiptLineId')::uuid
    ${q.where()} ORDER BY r.received_at, r.id, goods.pos`, q.params);
  return { type: 'bulk_customer_deliveries', rows, filters };
}

export async function renderBulkDeliveries(report: BulkDeliveries,
  photo: (source: string, signal: AbortSignal) => Promise<CatalogPhoto | null>) {
  const book = new Workbook();
  await book.xlsx.readFile(resolve(__dirname, '../../../assets/receipt-documents/bulk-delivery.xlsx'));
  const sheet = book.worksheets[0];
  const { rows, filters } = report;
  const first = 20;
  const last = first + Math.max(1, rows.length) - 1;
  if (rows.length > 1) sheet.duplicateRow(first, rows.length - 1, true);
  const footer = last + 1;
  const customers = [...new Set(rows.map(row => row.customer).filter(Boolean))];
  sheet.getCell('A10').value = 'CUSTOMER: ' + (customers.length === 1 ? customers[0] : customers.length > 1 ? 'Multiple customers' : '');
  sheet.getCell('G16').value = [filters.from || 'Any start date', filters.to || 'Any end date'].join(' – ');
  if (!rows.length) sheet.getCell('G20').value = 'No matching customer deliveries';
  const images = await prepareWorkbookPhotos(book, sheet, rows.map(row => row.photo), photo);
  let groupStart = 0;
  rows.forEach((line, i) => {
    const n = first + i;
    const label = [line.sender, line.customer, line.receipt, line.status].filter(Boolean).join('\n');
    const each = (value: number | null) => value === null || !line.cartons ? null : value / line.cartons;
    const values = [i + 1, label, null, line.brand, line.model, line.arabic, line.english, line.chinese,
      line.material, line.cartons, line.pack, line.pieces, null, null, each(line.volume), line.volume, each(line.weight), line.weight];
    values.forEach((value, j) => { sheet.getRow(n).getCell(j + 1).value = value; });
    const rowHeight = sheet.getRow(n).height ?? 70;
    images.add(line.photo, n, 300, Math.min(210, rowHeight * 4 / 3 - 10));
    if (rows[i+1]?.receipt !== line.receipt) {
      if (groupStart < i) sheet.mergeCells(first + groupStart, 2, n, 2);
      sheet.getCell(first + groupStart, 2).alignment = { wrapText: true, vertical: 'middle', horizontal: 'center' };
      groupStart = i + 1;
    }
  });
  const measures = [['J','cartons'], ['L','pieces'], ['P','volume'], ['R','weight']] as const;
  sheet.getCell('A'+footer).value = 'Recorded totals / 已记录合计 / الإجماليات المسجلة';
  const partial = [];
  for (const [col, key] of measures) {
    const known = rows.flatMap(row => row[key] === null ? [] : [row[key]]);
    if (known.length < rows.length) partial.push(col);
    if (!known.length) continue;
    const total = { formula: `SUM(${col}${first}:${col}${last})`, result: Number(known.reduce((a,b) => a+b,0).toFixed(6)) };
    sheet.getCell(col+footer).value = total;
    if (col === 'J' || col === 'P') sheet.getCell(col === 'J' ? 'C14' : 'C13').value = {formula: col+footer, result: total.result};
  }
  if (partial.length) sheet.getCell('A18').value = 'Incomplete measurements or counts in columns ' + partial.join(', ');
  return Buffer.from(await book.xlsx.writeBuffer());
}
