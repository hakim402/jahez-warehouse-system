import { Workbook } from 'exceljs';
import { DraftHeader, DraftLine, emptyDraft, field, ImportKind, InvoiceDraft, XLSX_QUANTITY_REVIEW } from './ingestion.types';

// Column and label keywords in English, Chinese, and Arabic so the client's own sheets map directly.
const LINE_COLUMNS: { key: keyof DraftLine; keywords: string[] }[] = [
  { key: 'description', keywords: ['product', 'description', 'item', 'name', '产品', '品名', 'المنتج'] },
  { key: 'brand', keywords: ['brand', '品牌', 'العلامة'] },
  { key: 'size', keywords: ['size', '尺寸', 'المقاس'] },
  { key: 'cartons', keywords: ['cartons', 'carton', 'ctns', 'ctn', 'carton count', 'carton qty', 'no. of cartons',
    'total cartons', '箱数', '总箱数', 'كراتين', 'عدد الكراتين'] },
  { key: 'qtyPerCarton', keywords: ['qty/carton', 'qty/ctn', 'pcs/carton', 'pcs/ctn', 'units/carton', 'qty per carton',
    'quantity per carton', 'pieces per carton', 'units per carton', 'qty per ctn', 'pcs per ctn', 'per carton', 'per ctn', 'per box',
    '每箱', '每箱数量', '单箱数量', 'الكمية/كرتون', 'لكل كرتون', 'في الكرتون'] },
  { key: 'sourceTotalUnits', keywords: ['quantity', 'qty', 'total quantity', 'total qty', 'total pieces', 'total units',
    'total pcs', 'pieces', 'pcs', '总数量', '总件数', '合计数量', '数量', 'إجمالي القطع', 'إجمالي الكمية', 'عدد القطع', 'الكمية'] },
  { key: 'unitPrice', keywords: ['unit price', 'price', '单价', 'سعر'] },
  { key: 'amount', keywords: ['amount', '金额', 'المبلغ'] },
  { key: 'cbm', keywords: ['cbm', 'volume', '体积', 'الحجم'] },
];

const HEADER_LABELS: { key: keyof DraftHeader; keywords: string[]; type: 'text' | 'date' | 'money'; footer?: boolean }[] = [
  { key: 'supplierName', keywords: ['supplier', 'supplier name', 'vendor', '供应商', 'المورد'], type: 'text' },
  { key: 'customerName', keywords: ['customer', 'customer name', 'buyer', '客户', 'العميل'], type: 'text' },
  { key: 'currency', keywords: ['currency', '币种', 'العملة'], type: 'text' },
  { key: 'totalAmount', keywords: ['total', 'total amount', 'invoice total', 'grand total', '合计', '总计', '金额合计', 'الإجمالي', 'المبلغ الإجمالي'],
    type: 'money', footer: true },
  { key: 'deposit', keywords: ['deposit', 'advance payment', 'advance', '定金', '订金', '预付款', 'العربون', 'الدفعة المقدمة'],
    type: 'money', footer: true },
  { key: 'freight', keywords: ['freight', 'shipping', 'shipping cost', 'shipping fee', '运费', '运输费', 'رسوم الشحن', 'تكلفة الشحن'],
    type: 'money', footer: true },
  { key: 'balance', keywords: ['balance', 'balance due', 'remaining balance', 'amount due', '尾款', '余款', '应付余额', 'الرصيد', 'الرصيد المستحق', 'المتبقي'],
    type: 'money', footer: true },
  { key: 'orderDate', keywords: ['date', 'order date', 'invoice date', '日期', '下单日期', '开票日期', 'التاريخ', 'تاريخ الطلب', 'تاريخ الفاتورة'], type: 'date' },
  { key: 'expectedDate', keywords: ['delivery date', 'expected delivery', 'expected delivery date', 'promised delivery date', '交货日期', '交货时间',
    '预计交货日期', '交期', 'تاريخ التسليم', 'تاريخ التسليم المتوقع'], type: 'date', footer: true },
  { key: 'depositDate', keywords: ['deposit date', 'advance payment date', '定金日期', '订金日期', '预付款日期', 'تاريخ العربون',
    'تاريخ الدفعة المقدمة'], type: 'date', footer: true },
];

const PARSED_CONFIDENCE = 0.9;
const REVIEW_CONFIDENCE = 0.5;
const MAX_UNIT_COUNT = 2_147_483_647;
const QUANTITY_COLUMNS = new Set(['cartons', 'qtyPerCarton', 'sourceTotalUnits']);

function cellText(value: unknown): string {
  if (value === null || value === undefined) return '';
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  if (typeof value === 'object') {
    const v = value as { text?: string; result?: unknown; richText?: { text: string }[] };
    if (typeof v.text === 'string') return v.text;
    if (Array.isArray(v.richText)) return v.richText.map((t) => t.text).join('');
    if (v.result !== undefined) return cellText(v.result);
    return '';
  }
  return String(value);
}

function invoiceDate(value: unknown): string | null {
  const text = cellText(value).trim().normalize('NFKC');
  const parts = /^(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})日?$/.exec(text);
  return parts ? [parts[1], parts[2].padStart(2, '0'), parts[3].padStart(2, '0')].join('-') : text || null;
}

function headerLabel(value: unknown) {
  const label = cellText(value).normalize('NFKC').trim().toLowerCase().replace(/[:：]$/, '').trim();
  return HEADER_LABELS.find(({ keywords }) => keywords.includes(label));
}
function cellNumber(value: unknown): number | null {
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  const text = cellText(value).replace(/[^0-9.\-]/g, '');
  if (!text) return null;
  const n = Number(text);
  return Number.isFinite(n) ? n : null;
}
function matches(text: string, keywords: string[]): boolean {
  const t = text.trim().toLowerCase().replace(/[:：]/g, '');
  return keywords.some((k) => t === k.toLowerCase() || t.includes(k.toLowerCase()));
}

function lineColumn(value: unknown): keyof DraftLine | undefined {
  const label = cellText(value).normalize('NFKC').trim().toLowerCase().replace(/[:：]/g, '')
    .replace(/\s*\/\s*/g, '/').replace(/\s+/g, ' ')
    .replace(/\s*\((pcs|pieces|units|ctns|cartons|件|个|箱|قطع|كراتين)\)$/u, '').replace(/\.$/, '');
  // Quantity aliases must match the entire label so “weight per carton” and
  // “carton size” cannot be interpreted as counts.
  const exact = LINE_COLUMNS.find(({ keywords }) => keywords.includes(label));
  if (exact) return exact.key;
  let match: keyof DraftLine | undefined;
  let bestScore = 0;
  for (const { key, keywords } of LINE_COLUMNS) {
    if (QUANTITY_COLUMNS.has(key)) continue;
    for (const keyword of keywords) {
      const score = label.includes(keyword) ? keyword.length : 0;
      if (score > bestScore) {
        match = key;
        bestScore = score;
      }
    }
  }
  return match;
}

function cellCount(value: unknown): number | null {
  const text = cellText(value).normalize('NFKC').trim()
    .replace(/\s*(?:pcs?\.?|pieces?|units?|cartons?|ctns?\.?|箱|件|个|قطعة|قطع|كرتون|كراتين)$/iu, '');
  if (!/^(?:\d+|\d{1,3}(?:[, ]\d{3})+)(?:\.0+)?$/.test(text)) return null;
  const count = Number(text.replace(/[, ]/g, ''));
  return count > 0 && count <= MAX_UNIT_COUNT ? count : null;
}

function quantities(cartonCell: unknown, packCell: unknown, totalCell: unknown, kind: ImportKind) {
  if (kind === 'expense') {
    return {
      cartons: field(cellNumber(cartonCell), PARSED_CONFIDENCE, 'xlsx'),
      qtyPerCarton: field(cellNumber(packCell), PARSED_CONFIDENCE, 'xlsx'),
    };
  }
  const declaredCartons = cellCount(cartonCell);
  const pack = cellCount(packCell);
  const total = cellCount(totalCell);
  const missingCartons = !cellText(cartonCell).trim();
  const totalProvided = Boolean(cellText(totalCell).trim());
  const inferred = missingCartons && total !== null && pack !== null && total % pack === 0 ? total / pack : null;
  const cartons = declaredCartons ?? inferred;
  const conflict = cartons === null || (totalProvided && (total === null || (pack !== null && cartons * pack !== total)));
  return {
    cartons: conflict ? field(cartons, REVIEW_CONFIDENCE, XLSX_QUANTITY_REVIEW)
      : inferred !== null ? field(cartons, REVIEW_CONFIDENCE, 'xlsx_inferred')
      : field(cartons, PARSED_CONFIDENCE, 'xlsx'),
    qtyPerCarton: pack === null ? field<number>(null, REVIEW_CONFIDENCE, XLSX_QUANTITY_REVIEW)
      : field(pack, PARSED_CONFIDENCE, 'xlsx'),
    ...(totalProvided ? { sourceTotalUnits: field(total, total === null ? REVIEW_CONFIDENCE : PARSED_CONFIDENCE, 'xlsx') } : {}),
  };
}

/** Parses an .xlsx buffer into a draft by matching column headers and label:value pairs. */
export async function parseXlsx(buffer: Buffer, kind: ImportKind = 'purchase'): Promise<InvoiceDraft> {
  const workbook = new Workbook();
  await workbook.xlsx.load(buffer as unknown as ArrayBuffer);
  const worksheet = workbook.worksheets[0];
  const draft = emptyDraft();
  if (!worksheet) return draft;

  const rows: unknown[][] = [];
  worksheet.eachRow({ includeEmpty: false }, (row) => {
    const cells: unknown[] = [];
    row.eachCell({ includeEmpty: true }, (cell) => cells.push(cell.value));
    rows.push(cells);
  });

  // Find the header row: the first row matching at least two line-column keywords.
  let headerIndex = -1;
  let colMap: Partial<Record<keyof DraftLine, number>> = {};
  for (let i = 0; i < rows.length; i++) {
    const map: Partial<Record<keyof DraftLine, number>> = {};
    rows[i].forEach((cell, colIndex) => {
      const key = lineColumn(cell);
      if (key && map[key] === undefined) map[key] = colIndex;
    });
    if (Object.keys(map).length >= 2) { headerIndex = i; colMap = map; break; }
  }

  // Header label:value pairs, scanned only in rows above the detected table header so column names
  // like "Size" are never mistaken for invoice header labels.
  const headerScanRows = rows.slice(0, headerIndex >= 0 ? headerIndex : rows.length);
  function scanHeader(row: unknown[], footer = false) {
    for (let c = 0; c < row.length; c++) {
      const label = cellText(row[c]);
      if (!label.trim()) continue;
      const h = headerLabel(row[c]);
      if (!h || (footer && !h.footer)) {
        if (footer) return false;
        continue;
      }
      const neighbor = row.slice(c + 1).find(value => cellText(value).trim() && cellText(value) !== label);
      if (neighbor !== undefined && !headerLabel(neighbor) && draft.header[h.key]?.value == null) {
        const amount = h.type === 'money' ? cellNumber(neighbor) : null;
        const value = h.type === 'date' ? invoiceDate(neighbor) : h.type === 'text' ? cellText(neighbor)
          : amount !== null && /^\(.*\)$/.test(cellText(neighbor).trim()) ? -Math.abs(amount) : amount;
        if (value != null) draft.header[h.key] = field(value as never, PARSED_CONFIDENCE, 'xlsx') as never;
      }
      if (footer) return true;
    }
    return false;
  }
  headerScanRows.forEach(row => scanHeader(row));

  if (headerIndex >= 0) {
    for (let i = headerIndex + 1; i < rows.length; i++) {
      const row = rows[i];
      if (kind === 'purchase' && scanHeader(row, true)) continue;
      const cell = (key: keyof DraftLine) => {
        const idx = colMap[key];
        return idx === undefined ? null : row[idx];
      };
      const description = cellText(cell('description')).trim() || null;
      const cartonCell = cell('cartons');
      const packCell = cell('qtyPerCarton');
      const totalCell = cell('sourceTotalUnits');
      const looksLikeTotal = matches(cellText(description), ['total', '合计', 'الإجمالي']);
      if (looksLikeTotal || ![description, cartonCell, totalCell].some(value => cellText(value).trim())) continue;
      const line: DraftLine = {
        description: field(description, description ? PARSED_CONFIDENCE : 0.3, 'xlsx'),
        brand: field(cellText(cell('brand')) || null, PARSED_CONFIDENCE, 'xlsx'),
        size: field(cellText(cell('size')) || null, PARSED_CONFIDENCE, 'xlsx'),
        ...quantities(cartonCell, packCell, totalCell, kind),
        unitPrice: field(cellNumber(cell('unitPrice')), PARSED_CONFIDENCE, 'xlsx'),
        amount: field(cellNumber(cell('amount')), PARSED_CONFIDENCE, 'xlsx'),
        cbm: field(cellNumber(cell('cbm')), PARSED_CONFIDENCE, 'xlsx'),
        productId: null,
      };
      draft.lines.push(line);
    }
  }
  return draft;
}
