export type ImportKind = 'purchase' | 'expense';
export type ImportSourceType = 'invoice' | 'delivery_note';
export const INVOICE_EXTRACTION_QUEUE = 'invoice.extract';
export const XLSX_QUANTITY_REVIEW = 'xlsx_quantity_review';

/** A single extracted field: the value, how confident the extractor is (0..1), and where it came from. */
export interface DraftField<T = unknown> {
  value: T | null;
  confidence: number;
  source: string | null;
}

export interface DraftLine {
  description: DraftField<string>;
  brand: DraftField<string>;
  size: DraftField<string>;
  cartons: DraftField<number>;
  qtyPerCarton: DraftField<number>;
  sourceTotalUnits?: DraftField<number>;
  unitPrice: DraftField<number>;
  amount: DraftField<number>;
  cbm: DraftField<number>;
  productId?: string | null;
}

export interface DraftHeader {
  supplierName: DraftField<string>;
  customerName: DraftField<string>;
  orderDate: DraftField<string>;
  expectedDate?: DraftField<string>;
  depositDate?: DraftField<string>;
  currency: DraftField<string>;
  totalAmount: DraftField<number>;
  deposit: DraftField<number>;
  freight: DraftField<number>;
  balance?: DraftField<number>;
  // Expense-specific
  amount: DraftField<number>;
  expenseDate: DraftField<string>;
  categoryName: DraftField<string>;
}

export interface DraftReview {
  supplierId?: string | null;
  customerId?: string | null;
  categoryId?: string | null;
  reviewedFields?: string[];
  reconciliationKey?: string | null;
}

export const invoiceSourceFields = ['totalAmount', 'deposit', 'freight', 'balance', 'orderDate', 'depositDate', 'expectedDate'] as const;
export type InvoiceSource = Record<typeof invoiceSourceFields[number], string | number | null> & {
  lineAmounts: (string | number | null)[];
};

export interface InvoiceDraft {
  header: DraftHeader;
  lines: DraftLine[];
  review: DraftReview;
  invoiceSource?: InvoiceSource;
}

/** Fields below this confidence must be reviewed (or corrected) before commit. */
export const CONFIDENCE_THRESHOLD = 0.75;

export function field<T>(value: T | null, confidence: number, source: string | null = null): DraftField<T> {
  return { value, confidence: clampConfidence(confidence), source };
}

export function clampConfidence(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(0, Math.min(1, value));
}

/** An empty draft with every field present at zero confidence; extractors fill what they find. */
export function emptyDraft(): InvoiceDraft {
  const none = () => field<string>(null, 0);
  const noneNum = () => field<number>(null, 0);
  return {
    header: {
      supplierName: none(), customerName: none(), orderDate: none(), expectedDate: none(), depositDate: none(), currency: none(),
      totalAmount: noneNum(), deposit: noneNum(), freight: noneNum(), balance: noneNum(),
      amount: noneNum(), expenseDate: none(), categoryName: none(),
    },
    lines: [],
    review: { reviewedFields: [] },
  };
}

export function deliveryNoteDraft(draft: InvoiceDraft): InvoiceDraft {
  const header = emptyDraft().header;
  return {
    header: {
      ...header,
      supplierName: draft.header.supplierName,
      customerName: draft.header.customerName,
      orderDate: draft.header.orderDate,
    },
    lines: draft.lines.map((line) => ({
      ...line, unitPrice: field<number>(null, 0), amount: field<number>(null, 0),
    })),
    review: draft.review,
  };
}

const HEADER_KEYS = Object.keys(emptyDraft().header) as (keyof DraftHeader)[];
const LINE_KEYS: (keyof Omit<DraftLine, 'productId'>)[] = [
  'description', 'brand', 'size', 'cartons', 'qtyPerCarton', 'unitPrice', 'amount', 'cbm',
];

/**
 * Returns dotted paths of every field that was extracted with a value but below the confidence
 * threshold, e.g. `header.totalAmount` or `lines[1].cartons`. A missing XLSX count flagged by the
 * parser also needs review. Other missing fields are validated separately at commit.
 */
export function lowConfidencePaths(draft: InvoiceDraft): string[] {
  const paths: string[] = [];
  const low = (f: DraftField<unknown> | undefined) =>
    !!f && f.confidence < CONFIDENCE_THRESHOLD && (f.value != null || f.source === XLSX_QUANTITY_REVIEW);
  for (const key of HEADER_KEYS) {
    if (low(draft.header?.[key])) paths.push(`header.${key}`);
  }
  (draft.lines ?? []).forEach((line, index) => {
    for (const key of LINE_KEYS) {
      if (low(line[key] as DraftField<unknown>)) paths.push(`lines[${index}].${key}`);
    }
  });
  return paths;
}

/** Paths that are still below threshold and not yet in review.reviewedFields. */
export function unreviewedLowConfidencePaths(draft: InvoiceDraft): string[] {
  const reviewed = new Set(draft.review?.reviewedFields ?? []);
  return lowConfidencePaths(draft).filter((path) => !reviewed.has(path));
}

const num = (v: unknown): number | null => {
  if (v === null || v === undefined || v === '') return null;
  const n = typeof v === 'number' ? v : Number(String(v).replace(/[^0-9.\-]/g, ''));
  return Number.isFinite(n) ? n : null;
};
const str = (v: unknown): string | null => (v === null || v === undefined ? null : String(v).trim() || null);

/**
 * Maps a loose JSON object returned by an AI provider into a typed InvoiceDraft. The provider is
 * asked for `{header, lines}` with plain values plus optional per-field `confidence`; anything absent
 * stays low-confidence so the trader must review it.
 */
export function draftFromAiJson(raw: unknown, sourceLabel: string): InvoiceDraft {
  const draft = emptyDraft();
  if (typeof raw !== 'object' || raw === null) return draft;
  const obj = raw as Record<string, any>;
  const h = (obj.header ?? {}) as Record<string, any>;

  const readHeader = (key: keyof DraftHeader, aiKey: string, isNumber: boolean) => {
    const conf = num(h[`${aiKey}Confidence`]) ?? (h[aiKey] === undefined || h[aiKey] === null ? 0 : 0.6);
    const value = isNumber ? num(h[aiKey]) : str(h[aiKey]);
    (draft.header[key] as DraftField<unknown>) = field(value, value === null ? Math.min(conf, 0.4) : conf, sourceLabel);
  };
  readHeader('supplierName', 'supplier', false);
  readHeader('customerName', 'customer', false);
  readHeader('orderDate', 'orderDate', false);
  readHeader('expectedDate', 'expectedDate', false);
  readHeader('depositDate', 'depositDate', false);
  readHeader('currency', 'currency', false);
  readHeader('totalAmount', 'total', true);
  readHeader('deposit', 'deposit', true);
  readHeader('freight', 'freight', true);
  readHeader('balance', 'balance', true);
  readHeader('amount', 'amount', true);
  readHeader('expenseDate', 'expenseDate', false);
  readHeader('categoryName', 'category', false);

  const lines = Array.isArray(obj.lines) ? obj.lines : [];
  draft.lines = lines.map((l: any) => {
    const conf = (k: string) => num(l[`${k}Confidence`]) ?? (l[k] === undefined || l[k] === null ? 0 : 0.6);
    const line: DraftLine = {
      description: field(str(l.description ?? l.product), conf('description'), sourceLabel),
      brand: field(str(l.brand), conf('brand'), sourceLabel),
      size: field(str(l.size), conf('size'), sourceLabel),
      cartons: field(num(l.cartons), conf('cartons'), sourceLabel),
      qtyPerCarton: field(num(l.qtyPerCarton ?? l.qty_per_carton), conf('qtyPerCarton'), sourceLabel),
      unitPrice: field(num(l.unitPrice ?? l.unit_price), conf('unitPrice'), sourceLabel),
      amount: field(num(l.amount), conf('amount'), sourceLabel),
      cbm: field(num(l.cbm), conf('cbm'), sourceLabel),
      productId: null,
    };
    return line;
  });
  return draft;
}
