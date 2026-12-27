import { resolve } from 'node:path';
import { PoolClient } from 'pg';
import { Workbook, type ImageRange } from 'exceljs';
import { imageSize } from 'image-size';
import { NotFoundException } from '@nestjs/common';
import { loadReceiptSnapshot } from '../../receiving/receipt-approval-store';
import { CatalogPhoto, loadCatalogPhoto } from './catalog-photo';
import { ReportFilters } from './filters';

interface DocumentLine {
  material?: string | null;
  brand: string | null;
  model: string | null;
  size: string | null;
  nameAr: string | null;
  nameEn: string | null;
  nameCn: string | null;
  photoUrl: string | null;
  cartons: number;
  unitsPerCarton: number | null;
  units: number | null;
  unitPrice: number | null;
  amount: number | null;
  length: number | null;
  width: number | null;
  height: number | null;
  cbm: number | null;
  weight: number | null;
}

export interface JahezWorksheet {
  type: 'purchase_order' | 'approved_receipt';
  reference: string;
  date: string | null;
  customer: string | null;
  mark?: string | null;
  recipient?: string | null;
  contact?: string | null;
  supplier: string | null;
  receivingArea?: string | null;
  deliveryDate?: string | null;
  currency?: string | null;
  lines: DocumentLine[];
}

export async function purchaseOrder(client: PoolClient, warehouseId: string, filters: ReportFilters): Promise<JahezWorksheet> {
  const result = await client.query(
    `SELECT o.order_no, o.order_date::text, o.expected_date::text, o.currency,
            s.name AS supplier_name, c.name AS customer_name,
            p.name_en, p.name_ar, p.name_cn, p.model_no, p.photo_url,
            ol.brand, ol.size, ol.cartons, ol.qty_per_carton, ol.qty, ol.unit_price, ol.amount,
            ol.length_cm, ol.width_cm, ol.height_cm, ol.cbm, ol.weight
     FROM orders o JOIN order_lines ol ON ol.order_id = o.id
     LEFT JOIN parties s ON s.id = o.supplier_id LEFT JOIN parties c ON c.id = o.customer_id
     LEFT JOIN products p ON p.id = ol.product_id
     WHERE o.warehouse_id = $1 AND o.id = $2 ORDER BY ol.id`, [warehouseId, filters.orderId],
  );
  const header = result.rows[0];
  if (!header) throw new NotFoundException('Purchase order has no exportable lines');
  return {
    type: 'purchase_order', reference: header.order_no, date: header.order_date, deliveryDate: header.expected_date,
    customer: header.customer_name, supplier: header.supplier_name, currency: header.currency,
    lines: result.rows.map(row => {
      const length = number(row.length_cm), width = number(row.width_cm), height = number(row.height_cm);
      const cbm = length !== null && width !== null && height !== null
        ? round(length * width * height * row.cartons / 1_000_000, 6) : number(row.cbm);
      return {
        brand: row.brand, model: row.model_no, size: row.size, nameAr: row.name_ar, nameEn: row.name_en,
        nameCn: row.name_cn, photoUrl: row.photo_url, cartons: row.cartons, unitsPerCarton: row.qty_per_carton,
        units: row.qty, unitPrice: number(row.unit_price), amount: number(row.amount),
        length, width, height, cbm, weight: number(row.weight),
      };
    }),
  };
}

export async function approvedReceipt(client: PoolClient, warehouseId: string, filters: ReportFilters): Promise<JahezWorksheet> {
  const s = await loadReceiptSnapshot(client, warehouseId, filters.receiptId!);
  return {
    type: 'approved_receipt', reference: s.receiptNo, date: s.approvedAt.slice(0, 10),
    customer: s.customerName, mark: s.shippingMark, supplier: s.sender, recipient: s.recipient,
    contact: s.whatsAppNumber, receivingArea: s.receivingArea, deliveryDate: s.arrivedAt.slice(0, 10),
    lines: s.lines.map(line => ({
      material: line.material, brand: line.brand, model: line.modelNo, size: line.size, nameAr: line.nameAr, nameEn: line.description ?? line.nameEn,
      nameCn: line.nameCn, photoUrl: line.photoUrl ?? null, cartons: line.cartons, unitsPerCarton: line.unitsPerCarton,
      units: line.totalUnits, unitPrice: null, amount: null, length: line.lengthCm, width: line.widthCm,
      height: line.heightCm, cbm: number(line.cbm), weight: number(line.weightKg),
    })),
  };
}

export async function renderJahezWorksheet(
  form: JahezWorksheet, photo: (source: string, signal: AbortSignal) => Promise<CatalogPhoto | null> = loadCatalogPhoto,
): Promise<Buffer> {
  const book = new Workbook();
  await book.xlsx.readFile(resolve(__dirname, '../../../assets/receipt-documents/jahez-workbook.xlsx'));
  const sheet = book.getWorksheet(1)!;
  sheet.name = form.type === 'purchase_order' ? 'Purchase Order' : 'Approved Receipt';
  const isReceipt = form.type === 'approved_receipt';
  const company = '义乌市加赫梓贸易有限公司\nYiwu Jahez Trade Co., Ltd.';
  sheet.getCell('A1').value = company + (isReceipt
    ? '\n验收收货单 / Approved Receipt / استلام معتمد' : '\n采购订单 / Purchase Order / أمر شراء');
  sheet.getCell('A8').value = isReceipt ? '验收明细 / Approved lines / تفاصيل الاستلام المعتمدة' : '订单明细 / Order lines / تفاصيل الطلب';
  const header = {
    A2: form.mark, A3: form.customer, A4: form.contact, A5: form.reference, D2: form.supplier,
    H2: form.recipient, G3: form.date, G4: form.receivingArea, G5: form.deliveryDate, G6: form.currency,
  };
  for (const [address, value] of Object.entries(header)) {
    if (!value) continue;
    const cell = sheet.getCell(address);
    cell.value = [cell.text, value].filter(Boolean).join('\n');
  }

  // ExcelJS cannot relocate merged cells when it splices rows. Reapply the three affected merges.
  sheet.unMergeCells('B10:B13');
  sheet.unMergeCells('A15:F16');
  sheet.unMergeCells('A17:F18');
  const first = 10;
  const last = first + Math.max(form.lines.length, 4) - 1;
  if (last > 13) {
    const extra = Array.from({ length: last - 13 }, () => []);
    sheet.insertRows(14, extra, 'i+');
  }
  const totalsRow = last + 1;
  sheet.mergeCells(`B${first}:B${last}`);
  sheet.mergeCells(`A${totalsRow + 1}:F${totalsRow + 2}`);
  sheet.mergeCells(`A${totalsRow + 3}:F${totalsRow + 4}`);
  sheet.getCell(`A${totalsRow + 1}`).value = '唛头 / Shipping mark / علامة الشحن' + (form.mark ? '\n' + form.mark : '');
  // The master has no outlines. ExcelJS writes outlinePr after pageSetUpPr when both are set,
  // which Excel rejects when loading the worksheet.
  Reflect.deleteProperty(sheet.properties, 'outlineProperties');
  sheet.pageSetup = { ...sheet.pageSetup, fitToPage: true, fitToWidth: 1, fitToHeight: 0, scale: 100,
    horizontalDpi: 300, verticalDpi: 300, printArea: `A1:R${totalsRow}`, printTitlesRow: '9:9' };
  sheet.getCell('B10').value = form.supplier;

  const imageIds = new Map<string, number>();
  const photos = new Map<string, CatalogPhoto>();
  const sources = [...new Set(form.lines.flatMap(line => line.photoUrl ? [line.photoUrl] : []))];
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

  for (let row = first; row <= last; row++) {
    const line = form.lines[row - first];
    sheet.getCell(`A${row}`).value = line ? row - first + 1 : null;
    if (!line) continue;
    const dimensions = [line.length, line.width, line.height];
    const measuredSize = dimensions.every(value => value !== null) ? dimensions.join(' × ') + ' cm' : null;
    const cbmEach = line.cbm === null ? null : line.cbm / line.cartons;
    const grossEach = line.weight === null ? null : line.weight / line.cartons;
    const values = {
      D: line.brand, E: [line.model, measuredSize ?? line.size].filter(Boolean).join('\n'),
      F: line.nameAr, G: line.nameEn, H: line.nameCn, I: line.material ?? null,
      J: line.cartons, K: line.unitsPerCarton,
      L: line.unitsPerCarton !== null && line.cartons * line.unitsPerCarton === line.units
        ? { formula: `J${row}*K${row}`, result: line.units! } : line.units,
      M: line.unitPrice,
      N: line.amount !== null && line.unitPrice !== null && line.units !== null
        ? { formula: `ROUND(L${row}*M${row},2)`, result: line.amount } : line.amount,
      O: cbmEach, P: line.cbm === null ? null : { formula: `ROUND(O${row}*J${row},6)`, result: line.cbm },
      Q: grossEach, R: line.weight === null ? null : { formula: `ROUND(Q${row}*J${row},3)`, result: line.weight },
    };
    for (const [column, value] of Object.entries(values)) sheet.getCell(column + row).value = value;
    for (const column of ['E', 'F', 'G', 'H']) {
      const cell = sheet.getCell(column + row);
      cell.style = { ...cell.style, alignment: { ...cell.alignment, wrapText: true } };
    }
    for (const [column, format] of Object.entries(formats)) {
      const cell = sheet.getCell(column + row);
      cell.style = { ...cell.style, numFmt: format };
    }

    const image = line.photoUrl ? photos.get(line.photoUrl) : undefined;
    if (line.photoUrl && image) {
      let id = imageIds.get(line.photoUrl);
      if (id === undefined) {
        id = book.addImage({ base64: image.buffer.toString('base64'), extension: image.extension });
        imageIds.set(line.photoUrl, id);
      }
      const { width, height } = imageSize(image.buffer);
      const scale = Math.min(1, 320 / width, 215 / height);
      const top = { nativeCol: 2, nativeRow: row - 1, nativeColOff: emu(5), nativeRowOff: emu(5) };
      // Two markers keep the aspect ratio and produce a valid DrawingML anchor with editAs.
      const bottom = { ...top, nativeColOff: emu(5 + width * scale), nativeRowOff: emu(5 + height * scale) };
      sheet.addImage(id, { tl: top as ImageRange['tl'], br: bottom as ImageRange['br'] });
    }
  }
  sheet.getCell(`A${totalsRow}`).value = '合计 / Total / الإجمالي';
  const totals = { J: 'cartons', L: 'units', N: 'amount', P: 'cbm', R: 'weight' } as const;
  for (const [column, field] of Object.entries(totals)) {
    const values = form.lines.map(line => line[field]);
    const cell = sheet.getCell(column + totalsRow);
    cell.style = { ...cell.style, numFmt: formats[column as keyof typeof formats] };
    cell.value = values.some(value => value === null) ? null : {
      formula: `SUM(${column}${first}:${column}${last})`,
      result: round(values.reduce<number>((sum, value) => sum + (value ?? 0), 0), 6),
    };
  }
  const cbmTotal = sheet.getCell(`P${totalsRow}`).value as { result?: number } | null;
  if (cbmTotal?.result !== undefined) sheet.getCell('G7').value = sheet.getCell('G7').text + '\n' + cbmTotal.result.toFixed(6);
  return Buffer.from(await book.xlsx.writeBuffer());
}

const formats = {
  J: '#,##0', K: '#,##0', L: '#,##0', M: '#,##0.0000', N: '#,##0.00',
  O: '#,##0.000000', P: '#,##0.000000', Q: '#,##0.000', R: '#,##0.000',
};

function number(value: number | string | null): number | null {
  return value === null ? null : Number(value);
}

function round(value: number, scale: number): number {
  return Number(value.toFixed(scale));
}

function emu(pixels: number) {
  return Math.round(pixels * 9525);
}
