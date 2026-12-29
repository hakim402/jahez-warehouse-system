import { BadRequestException } from '@nestjs/common';
import { Workbook, type Worksheet } from 'exceljs';
import type { PoolClient } from 'pg';
import { loadReceiptSnapshot, type ReceiptSnapshot } from '../../receiving/receipt-approval-store';
import type { CatalogPhoto } from './catalog-photo';
import type { ReportFilters } from './filters';
import { prepareWorkbookPhotos } from './workbook-photos';

export interface CustomerDeliveryWorksheet {
  type: 'customer_delivery_excel';
  reference: string;
  warehouse: string | null;
  snapshot: ReceiptSnapshot;
}

export function requireCustomerDeliverySnapshot(snapshot: ReceiptSnapshot) {
  if (snapshot.source !== 'customer_delivery' || snapshot.orderId !== null) {
    throw new BadRequestException('Customer Delivery Excel requires an approved customer delivery');
  }
}

export async function customerDeliveryExcel(
  client: PoolClient, warehouseId: string, filters: ReportFilters,
): Promise<CustomerDeliveryWorksheet> {
  const snapshot = await loadReceiptSnapshot(client, warehouseId, filters.receiptId!);
  requireCustomerDeliverySnapshot(snapshot);
  const { rows: [warehouse] } = await client.query<{ name: string }>('SELECT name FROM warehouses WHERE id = $1', [warehouseId]);
  return { type: 'customer_delivery_excel', reference: snapshot.receiptNo, warehouse: warehouse?.name ?? null, snapshot };
}

const columns = [
  ['货号\nItem\nرقم الصنف', 9], ['供应商\nSupplier\nالمورد', 20], ['图片\nPhoto\nالصورة', 16],
  ['品牌\nBrand\nالعلامة', 15], ['型号\nModel\nالموديل', 13], ['阿文品名\nArabic name\nالاسم العربي', 22],
  ['英文品名\nEnglish name\nالاسم الإنجليزي', 22], ['中文品名\nChinese name\nالاسم الصيني', 18], ['材料\nMaterial\nالمادة', 14],
  ['箱数\nCartons\nالكراتين', 10], ['每箱件数\nUnits/carton\nالقطع لكل كرتون', 12], ['总件数\nUnits\nإجمالي القطع', 10],
  ['单价\nUnit price\nسعر القطعة', 12], ['金额\nAmount\nالمبلغ', 13], ['每箱体积\nm³/carton\nحجم الكرتون', 14],
  ['总体积\nTotal m³\nإجمالي الحجم', 13], ['每箱重量\nkg/carton\nوزن الكرتون', 14], ['总重量\nTotal kg\nإجمالي الوزن', 13],
] as const;

export async function renderCustomerDeliveryWorkbook(
  form: CustomerDeliveryWorksheet, photo: (source: string, signal: AbortSignal) => Promise<CatalogPhoto | null>,
) {
  const book = new Workbook();
  const sheet = book.addWorksheet('Customer Delivery', { views: [{ state: 'frozen', ySplit: 9, showGridLines: false }] });
  sheet.columns = columns.map(([, width]) => ({
    width, style: { font: { name: 'Arial', size: 10, color: { argb: 'FF241B35' } }, alignment: { vertical: 'middle' } },
  }));
  const { snapshot } = form;
  band(sheet, 'A1:R1', 'JAHEZ  |  客户到货  |  Customer Delivery  |  شحنة عميل', '42258A', 'FFFFFF', 17);
  sheet.getRow(1).height = 34;
  sheet.getRow(2).height = 24;
  band(sheet, 'A2:R2', 'Approved receipt / استلام معتمد / 已批准收货');

  const headers = [
    ['A4:C4', 'Receipt / إيصال / 收货单', 'D4:F4', form.reference],
    ['G4:I4', 'Warehouse / المستودع / 仓库', 'J4:L4', form.warehouse],
    ['M4:O4', 'Shipping mark / علامة الشحن / 唛头', 'P4:R4', snapshot.shippingMark],
    ['A5:C5', 'Customer / العميل / 客户', 'D5:F5', snapshot.customerName],
    ['G5:I5', 'Container / الحاوية / 集装箱', 'J5:L5', null],
    ['M5:O5', 'Destination / الوجهة / 目的地', 'P5:R5', null],
    ['A6:C6', 'Cartons / الكراتين / 箱数', 'D6:F6', null],
    ['G6:I6', 'Recorded CBM / الحجم المسجل / 已记录体积', 'J6:L6', null],
    ['M6:O6', 'Recorded kg / الوزن المسجل / 已记录重量', 'P6:R6', null],
  ] as const;
  for (const [labelRange, label, valueRange, value] of headers) {
    band(sheet, labelRange, label);
    sheet.mergeCells(valueRange);
    sheet.getCell(valueRange.split(':')[0]).value = value;
  }
  for (const row of [4, 5, 6]) sheet.getRow(row).height = 23;

  const heading = sheet.getRow(9);
  heading.values = columns.map(([label]) => label);
  heading.height = 54;
  heading.eachCell(cell => {
    cell.fill = solid('513391');
    cell.font = { ...cell.font, bold: true, color: { argb: 'FFFFFFFF' } };
    cell.alignment = { vertical: 'middle', horizontal: 'center', wrapText: true };
  });

  const images = await prepareWorkbookPhotos(book, sheet, snapshot.lines.map(line => line.photoUrl), photo);
  const first = 10;
  snapshot.lines.forEach((line, index) => {
    const row = sheet.getRow(first + index);
    const cbm = line.cbm === null ? null : Number(line.cbm);
    const weight = line.weightKg === null ? null : Number(line.weightKg);
    const description = [line.description || line.nameEn, line.customerNote].filter(Boolean).join('\n');
    row.values = [
      index + 1, snapshot.sender, null, line.brand, line.modelNo, line.nameAr, description, line.nameCn, line.material ?? null,
      line.cartons, line.unitsPerCarton, line.totalUnits, null, null,
      cbm === null ? null : cbm / line.cartons, cbm, weight === null ? null : weight / line.cartons, weight,
    ];
    images.add(line.photoUrl, row.number, 100, 54);
    const textLines = Math.ceil(description.length / (columns[6][1] - 3)) + description.split('\n').length - 1;
    row.height = Math.min(408, Math.max(line.photoUrl ? 50 : 36, textLines * 13 + 8));
    row.eachCell({ includeEmpty: true }, cell => {
      if (index % 2) cell.fill = solid('F7F4FC');
      cell.alignment = { ...cell.alignment, wrapText: true };
    });
  });
  const last = first + snapshot.lines.length - 1;
  const footer = last + 2;
  band(sheet, `A${footer}:I${footer}`, 'Recorded totals / الإجماليات المسجلة / 已记录合计', 'EEE8F9', '312052');
  const subtotalColumns = [
    ['J', 'D6', 0], ['L', null, 0], ['P', 'J6', 6], ['R', 'P6', 3],
  ] as const;
  const missing: Record<string, number> = {};
  for (const [column, summary, precision] of subtotalColumns) {
    const values = snapshot.lines.map((_, index) => sheet.getCell(column + (first + index)).value);
    const known = values.filter((value): value is number => typeof value === 'number');
    missing[column] = values.length - known.length;
    const result = Number(known.reduce((sum, value) => sum + value, 0).toFixed(precision));
    if (known.length) {
      sheet.getCell(column + footer).value = { formula: `ROUND(SUM(${column}${first}:${column}${last}),${precision})`, result };
      if (summary) sheet.getCell(summary).value = { formula: column + footer, result };
    }
  }

  for (let row = first; row <= footer; row++) {
    for (const column of ['J', 'K', 'L']) sheet.getCell(column + row).numFmt = '#,##0';
    for (const column of ['O', 'P']) sheet.getCell(column + row).numFmt = '0.000000';
    for (const column of ['Q', 'R']) sheet.getCell(column + row).numFmt = '0.000';
  }
  sheet.getCell('J6').numFmt = '0.000000';
  sheet.getCell('P6').numFmt = '0.000';
  sheet.getRow(footer).height = 25;
  for (let column = 10; column <= 18; column++) {
    const cell = sheet.getRow(footer).getCell(column);
    cell.fill = solid('EEE8F9');
    cell.font = { ...cell.font, bold: true };
  }
  const measurementGaps = missing.P || missing.R;
  band(sheet, 'A7:R7', measurementGaps
    ? `Recorded measurements only. Rows without CBM: ${missing.P}. Rows without weight: ${missing.R}.`
    : 'Recorded volume and weight reflect the approved row totals.', measurementGaps ? 'FFF3D9' : 'F4F1F8');
  sheet.getRow(7).height = 23;
  band(sheet, `A${footer + 1}:R${footer + 1}`,
    `Pricing fields are blank. Per-carton measurements are averages from approved totals.${
      missing.L ? ` Rows without piece counts: ${missing.L}.` : ''
    }`);
  sheet.getRow(footer + 1).height = 22;
  Reflect.deleteProperty(sheet.properties, 'outlineProperties');
  sheet.pageSetup = { orientation: 'landscape', fitToPage: true, fitToWidth: 1, fitToHeight: 0,
    printArea: `A1:R${footer + 1}`, printTitlesRow: '9:9' };
  return Buffer.from(await book.xlsx.writeBuffer());
}

function band(sheet: Worksheet, range: string, label: string, fill = 'F4F1F8', color = '423266', size = 10) {
  sheet.mergeCells(range);
  const cell = sheet.getCell(range.split(':')[0]);
  cell.value = label;
  cell.fill = solid(fill);
  cell.font = { name: 'Arial', size, bold: true, color: { argb: 'FF' + color } };
}

function solid(color: string) {
  return { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FF' + color } } as const;
}
