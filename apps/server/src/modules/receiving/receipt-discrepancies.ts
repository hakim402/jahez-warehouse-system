import { PoolClient } from 'pg';
import type { ActualLine } from './receipt-review-input';

export interface ExpectedLine {
  orderLineId: string;
  productId: string;
  modelNo?: string | null;
  cartons: number;
  unitsPerCarton: number;
  totalUnits: number;
  remainingCartons?: number;
  remainingUnits?: number;
  lengthCm?: number | null;
  widthCm?: number | null;
  heightCm?: number | null;
  brand?: string | null;
  size?: string | null;
  cbm: number | null;
  weightKg: number | null;
}

interface Discrepancy {
  receiptLineId: string | null;
  orderLineId: string | null;
  kind: 'missing' | 'extra' | 'wrong' | 'damaged' | 'cbm' | 'weight' |
    'packing' | 'units' | 'model' | 'length' | 'width' | 'height' | 'worker_concern';
  expected?: number;
  actual?: number;
  expectedText?: string;
  actualText?: string;
  note?: string;
}

export interface ReceivingTolerance { cbm: number; weight: number }

export async function receivingTolerance(client: PoolClient, tenantId: string): Promise<ReceivingTolerance> {
  const { rows: [tolerance] } = await client.query<{ cbm_tolerance_percent: string; weight_tolerance_percent: string }>(
    'SELECT cbm_tolerance_percent, weight_tolerance_percent FROM companies WHERE id = $1', [tenantId],
  );
  return { cbm: Number(tolerance.cbm_tolerance_percent) / 100, weight: Number(tolerance.weight_tolerance_percent) / 100 };
}

export function compareReceipt(
  expected: ExpectedLine[], actual: ActualLine[], tolerance: ReceivingTolerance, enhanced: boolean, workerNote?: string | null,
): Discrepancy[] {
  const issues: Discrepancy[] = [];
  const order = new Map(expected.map(line => [line.orderLineId, line]));
  const delivered = new Map<string, ActualLine[]>();
  if (workerNote) issues.push({ receiptLineId: null, orderLineId: null, kind: 'worker_concern', note: workerNote });

  for (const line of actual) {
    const ordered = line.orderLineId ? order.get(line.orderLineId) : undefined;
    const where = { receiptLineId: line.receiptLineId, orderLineId: line.orderLineId };
    if (line.observation) issues.push({ ...where, kind: 'worker_concern', note: line.observation });
    if (line.condition === 'damaged') issues.push({ ...where, kind: 'damaged', actual: line.cartons });
    if (line.deliveryGoods) {
      const declared = line.deliveryGoods.declaredCartons;
      if (declared != null && line.cartons !== declared) {
        issues.push({ ...where, kind: line.cartons < declared ? 'missing' : 'extra', expected: declared, actual: line.cartons });
      }
      continue;
    }
    if (line.unexpectedKind || !ordered || ordered.productId !== line.productId) {
      issues.push({ ...where, kind: 'wrong', actual: line.cartons, note: 'Product does not match an ordered line' });
      continue;
    }
    const packs = delivered.get(ordered.orderLineId) ?? [];
    packs.push(line);
    delivered.set(ordered.orderLineId, packs);
    const fraction = line.cartons / ordered.cartons;
    const measures = [
      { kind: 'cbm', expected: ordered.cbm, actual: line.cbm },
      { kind: 'weight', expected: ordered.weightKg, actual: line.weightKg },
    ] as const;
    for (const measure of measures) {
      if (measure.expected == null || measure.actual == null) continue;
      const target = measure.expected * fraction;
      if (target > 0 && Math.abs(measure.actual - target) / target > tolerance[measure.kind]) {
        issues.push({ ...where, kind: measure.kind, expected: target, actual: measure.actual });
      }
    }
    if (!enhanced) continue;
    if (line.unitsPerCarton != null && line.unitsPerCarton !== ordered.unitsPerCarton) {
      issues.push({ ...where, kind: 'packing', expected: ordered.unitsPerCarton, actual: line.unitsPerCarton });
    }
    if (line.modelNo && ordered.modelNo && line.modelNo !== ordered.modelNo) {
      issues.push({ ...where, kind: 'model', expectedText: ordered.modelNo, actualText: line.modelNo });
    }
    for (const [kind, field] of [['length', 'lengthCm'], ['width', 'widthCm'], ['height', 'heightCm']] as const) {
      const expectedValue = ordered[field];
      const actualValue = line[field];
      if (expectedValue != null && actualValue != null && expectedValue !== actualValue) {
        issues.push({ ...where, kind, expected: expectedValue, actual: actualValue });
      }
    }
  }

  for (const line of expected) {
    const packs = delivered.get(line.orderLineId) ?? [];
    const where = { receiptLineId: packs.length === 1 ? packs[0].receiptLineId : null, orderLineId: line.orderLineId };
    const cartons = packs.reduce((sum, pack) => sum + pack.cartons, 0);
    const expectedCartons = line.remainingCartons ?? line.cartons;
    if (cartons !== expectedCartons) {
      issues.push({ ...where, kind: cartons < expectedCartons ? 'missing' : 'extra', expected: expectedCartons, actual: cartons });
    }
    if (enhanced && packs.length > 0 && packs.every(pack => pack.totalUnits != null && pack.totalUnitsObserved)) {
      const units = packs.reduce((sum, pack) => sum + pack.totalUnits!, 0);
      const expectedUnits = line.remainingUnits ?? line.totalUnits;
      if (units !== expectedUnits) {
        issues.push({ ...where, kind: 'units', expected: expectedUnits, actual: units });
      }
    }
  }
  return issues;
}

export function comparisonGaps(expected: ExpectedLine[], actual: ActualLine[]) {
  const order = new Map(expected.map(line => [line.orderLineId, line]));
  return actual.flatMap(line => {
    const ordered = line.orderLineId ? order.get(line.orderLineId) : undefined;
    if (line.unexpectedKind || !ordered || ordered.productId !== line.productId) return [];
    const fields = ['unitsPerCarton', 'totalUnits', 'modelNo', 'lengthCm', 'widthCm', 'heightCm', 'cbm', 'weightKg'] as const;
    const absent = (side: ExpectedLine | ActualLine) =>
      fields.filter(field => side[field] == null || (field === 'totalUnits' && side === line && !line.totalUnitsObserved));
    const missingExpected = absent(ordered);
    const missingObserved = absent(line);
    return missingExpected.length || missingObserved.length
      ? [{ receiptLineId: line.receiptLineId, orderLineId: ordered.orderLineId, missingExpected, missingObserved }]
      : [];
  });
}

function values(issue: Discrepancy) {
  return [
    issue.receiptLineId, issue.orderLineId, issue.kind, issue.expected ?? null, issue.actual ?? null,
    issue.expectedText ?? null, issue.actualText ?? null, issue.note ?? null,
  ];
}

export async function saveReceiptFindings(
  client: PoolClient, tenantId: string, workerId: string, receiptId: string, issues: Discrepancy[],
) {
  for (const issue of issues) {
    await client.query(
      `INSERT INTO findings
         (tenant_id, created_by, receipt_id, receipt_line_id, order_line_id, type, expected, actual, expected_text, actual_text, note)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)`, [tenantId, workerId, receiptId, ...values(issue)],
    );
  }
}

export async function appendRevisionIssues(
  client: PoolClient, reviewId: string, revision: number, previous: Discrepancy[], current: Discrepancy[],
) {
  const previousValues = new Set(previous.map(issue => JSON.stringify(values(issue))));
  for (const issue of current) {
    if (previousValues.has(JSON.stringify(values(issue)))) continue;
    // The review row lock and operation ledger serialize the reply and its newly raised issues.
    await client.query(
      `INSERT INTO receipt_review_issues
         (review_id, created_revision, receipt_line_id, order_line_id, kind, expected, actual,
          expected_text, actual_text, worker_note)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      [reviewId, revision, ...values(issue.kind === 'worker_concern' ? issue : { ...issue, note: undefined })],
    );
  }
}
