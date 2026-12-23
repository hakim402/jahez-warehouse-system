import { dirname, join, sep } from 'node:path';
import type { TextItem } from 'pdfjs-dist/types/src/display/api';
import { headerLabel, parseInvoiceRows, pdfLineColumns } from './ingestion.tabular';

export const PDF_CONTENT_TYPE = 'application/pdf';
const MAX_PAGES = 50;
const MAX_TEXT_ITEMS_PER_PAGE = 10_000;
const REVIEW_MANUALLY = 'Could not read the invoice table from this PDF. Open the source and enter the order manually.';

type Cell = { start: number; end: number; text: string };
type PositionedText = Cell & { y: number };
type TextRow = { y: number; cells: Cell[] };
type Columns = NonNullable<ReturnType<typeof pdfLineColumns>>;
type Table = { headers: Cell[]; columns: Columns };
type TableLine = { y: number; values: string[] };

export async function parsePurchasePdf(buffer: Buffer) {
  const { getDocument, Util } = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const assets = dirname(require.resolve('pdfjs-dist/package.json'));
  const task = getDocument({
    data: Uint8Array.from(buffer),
    cMapUrl: join(assets, 'cmaps') + sep,
    standardFontDataUrl: join(assets, 'standard_fonts') + sep,
    useWorkerFetch: false,
    useSystemFonts: false,
    disableFontFace: true,
    enableXfa: false,
    useWasm: false,
    stopAtErrors: true,
    verbosity: 0,
  });

  try {
    const pdf = await task.promise;
    if (pdf.numPages > MAX_PAGES) throw new Error(REVIEW_MANUALLY);
    const headerRows: string[][] = [];
    const rows: string[][] = [];
    let table: Table | undefined;
    let pagesWithText = 0;
    for (let number = 1; number <= pdf.numPages; number++) {
      const page = await pdf.getPage(number);
      const viewport = page.getViewport({ scale: 1 });
      const { items } = await page.getTextContent();
      page.cleanup();
      if (items.length > MAX_TEXT_ITEMS_PER_PAGE) throw new Error(REVIEW_MANUALLY);
      const text = items.filter((item): item is TextItem => 'str' in item && Boolean(item.str.trim()));
      if (!text.length) continue;
      pagesWithText++;
      const positioned = text.flatMap(item => {
        const [a, b, , , x, y] = Util.transform(viewport.transform, item.transform);
        // Only assign horizontal text to columns. A rotated decorative label is not a table cell.
        return Math.abs(b) > Math.abs(a) / 4 ? [] : [{
          start: a < 0 ? x - item.width : x,
          end: a < 0 ? x : x + item.width,
          y,
          text: item.str.trim(),
        }];
      });

      const pageRows = collectRows(positioned);
      let pageHasInvoiceRows = false;
      const lines: TableLine[] = [];
      const descriptions: { y: number; text: string }[] = [];
      function flushLines() {
        if (table) rows.push(...withDescriptions(lines, descriptions, table.columns.description));
        lines.length = 0;
        descriptions.length = 0;
      }
      for (const [index, { y, cells: row }] of pageRows.entries()) {
        const values = row.map(cell => cell.text);
        const headers = tableHeaders(pageRows, index);
        const columns = pdfLineColumns(headers.map(cell => cell.text));
        if (columns) {
          flushLines();
          table = { headers, columns };
          rows.push(headers.map(cell => cell.text));
          continue;
        }
        const metadata = metadataRow(row, table);
        if (metadata) {
          flushLines();
          headerRows.push(metadata);
          pageHasInvoiceRows ||= Boolean(headerLabel(metadata[0])?.footer && metadata[1]);
          if (headerLabel(metadata[0])?.key === 'totalAmount') table = undefined;
          continue;
        }
        if (!table || /^(?:sub[ -]?total\b|page\s+\d+|continued\b|小计|第\s*\d+\s*页)/i.test(values[0])) continue;
        const cells = alignToTable(row, table);
        const quantity = [table.columns.cartons, table.columns.qtyPerCarton, table.columns.sourceTotalUnits]
          .some(index => index !== undefined && /^\d/.test(cells[index].normalize('NFKC')));
        const priced = [table.columns.unitPrice, table.columns.amount]
          .some(index => index !== undefined && moneyText(cells[index]) !== null);
        if (!quantity && !priced) {
          const description = cells[table.columns.description];
          if (description && row.length === 1) descriptions.push({ y, text: description });
          continue;
        }
        for (const index of [table.columns.unitPrice, table.columns.amount, table.columns.cbm]) {
          if (index !== undefined && cells[index]) {
            const amount = moneyText(cells[index]);
            if (amount === null) throw new Error(REVIEW_MANUALLY);
            cells[index] = amount;
          }
        }
        lines.push({ y, values: cells });
        pageHasInvoiceRows = true;
      }
      flushLines();
      // Once the table has started, a page with no usable rows can hide an unparsed continuation.
      if (table && !pageHasInvoiceRows) throw new Error(REVIEW_MANUALLY);
    }
    if (!pagesWithText) return null; // Image-only PDF, handled by the existing scan path.
    if (pagesWithText !== pdf.numPages) throw new Error(REVIEW_MANUALLY);
    const draft = parseInvoiceRows([...headerRows, ...rows], 'purchase', 'pdf_text');
    if (!draft.lines.length) throw new Error(REVIEW_MANUALLY);
    return draft;
  } catch {
    // Do not expose PDF data or parser errors in the job status.
    throw new Error(REVIEW_MANUALLY);
  } finally {
    await task.destroy();
  }
}

function collectRows(text: PositionedText[]): TextRow[] {
  const baselines: { y: number; items: PositionedText[] }[] = [];
  for (const item of text.sort((a, b) => a.y - b.y || a.start - b.start)) {
    const previous = baselines.at(-1);
    if (previous && item.y - previous.y <= 2) previous.items.push(item);
    else baselines.push({ y: item.y, items: [item] });
  }
  return baselines.map(({ y, items }) => {
    const cells: Cell[] = [];
    for (const { text, start, end } of items.sort((a, b) => a.start - b.start)) {
      const previous = cells.at(-1);
      const value = text.normalize('NFKC');
      if (previous && start - previous.end < 7) {
        const adjoiningCharacters = start - previous.end < 2 &&
          /\p{Script=Han}$/u.test(previous.text) && /^\p{Script=Han}/u.test(value);
        previous.text += (adjoiningCharacters ? '' : ' ') + value;
        previous.end = Math.max(previous.end, end);
      } else {
        cells.push({ text: value, start, end });
      }
    }
    return { y, cells };
  });
}

function tableHeaders(rows: TextRow[], index: number) {
  const { y, cells } = rows[index];
  const above = rows[index - 1];
  const below = rows[index + 1];
  if (!above || !below || y - above.y > 10 || below.y - y > 10) return cells;
  const wrapped: Cell[] = [];
  for (const top of above.cells) {
    const bottom = below.cells.find(cell => Math.abs(midpoint(cell) - midpoint(top)) <= 10);
    if (!bottom || cells.some(cell => Math.abs(midpoint(cell) - midpoint(top)) <= 15)) continue;
    wrapped.push({ start: Math.min(top.start, bottom.start), end: Math.max(top.end, bottom.end), text: top.text + ' ' + bottom.text });
  }
  return [...cells, ...wrapped].sort((a, b) => a.start - b.start);
}

const midpoint = (cell: Cell) => (cell.start + cell.end) / 2;

function withDescriptions(lines: TableLine[], descriptions: { y: number; text: string }[], column: number) {
  const parts = lines.map(line => [{ y: line.y, text: line.values[column] }]);
  for (const description of descriptions) {
    let nearest = -1;
    let distance = 14;
    for (const [index, line] of lines.entries()) {
      const offset = Math.abs(line.y - description.y);
      if (offset < distance) {
        nearest = index;
        distance = offset;
      }
    }
    if (nearest >= 0) parts[nearest].push(description);
  }
  return lines.map((line, index) => {
    const text = parts[index].sort((a, b) => a.y - b.y).map(part => part.text).filter(Boolean);
    line.values[column] = text.join(' ');
    return line.values;
  });
}

function alignToTable(row: Cell[], table: Table) {
  const centers = table.headers.map(midpoint);
  const result = centers.map(() => '');
  for (const cell of row) {
    const center = midpoint(cell);
    const index = centers.findIndex((anchor, column) =>
      column === centers.length - 1 || center < (anchor + centers[column + 1]) / 2);
    if (!/^(?:-|–|—)$/.test(cell.text)) result[index] = [result[index], cell.text].filter(Boolean).join(' ');
  }
  return result;
}

function metadataRow(row: Cell[], table?: Table) {
  const values = row.flatMap(cell => {
    const match = /^([^:：]+)[:：]\s*(.+)$/.exec(cell.text);
    return match && headerLabel(match[1]) ? [match[1], match[2]] : [cell.text];
  });
  const header = headerLabel(values[0]);
  if (!header) return null;
  if (header.type !== 'money') return values;

  const amounts = values.slice(1).flatMap(value => moneyText(value) ?? []);
  if (header.key === 'totalAmount' && amounts.length > 1 && table?.columns.amount !== undefined) {
    // Spreadsheet PDFs often show carton and CBM totals in the same summary row.
    const aligned = alignToTable(row, table);
    return [values[0], moneyText(aligned[table.columns.amount]) ?? ''];
  }
  return [values[0], amounts.length === 1 ? amounts[0] : ''];
}

function moneyText(value: string) {
  const text = value.normalize('NFKC').trim()
    .replace(/^(?:(?:RMB|CNY|USD|EUR|AED)\s*|[¥$€]\s*)/i, '')
    .replace(/\s*(?:RMB|CNY|USD|EUR|AED|元|m3|CBM)$/i, '')
    .replace(/^\((\d[\d,. ]*)\)$/, '-$1');
  return /^-?(?:\d+|\d{1,3}(?:[, ]\d{3})+)(?:\.\d+)?$/.test(text) ? text : null;
}
