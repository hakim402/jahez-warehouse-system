import { Workbook } from 'exceljs';
import { emptyDraft, ImportKind, InvoiceDraft } from './ingestion.types';
import { parseInvoiceRows } from './ingestion.tabular';

/** Parses the first spreadsheet into labeled invoice rows. */
export async function parseXlsx(buffer: Buffer, kind: ImportKind = 'purchase'): Promise<InvoiceDraft> {
  const workbook = new Workbook();
  await workbook.xlsx.load(buffer as unknown as ArrayBuffer);
  const worksheet = workbook.worksheets[0];
  if (!worksheet) return emptyDraft();

  const rows: unknown[][] = [];
  worksheet.eachRow({ includeEmpty: false }, (row) => {
    const cells: unknown[] = [];
    row.eachCell({ includeEmpty: true }, (cell) => cells.push(cell.value));
    rows.push(cells);
  });
  return parseInvoiceRows(rows, kind, 'xlsx');
}
