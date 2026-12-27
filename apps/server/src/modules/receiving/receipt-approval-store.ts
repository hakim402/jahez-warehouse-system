import { issueEvidenceTarget } from './receipt-evidence';
import { BadRequestException, ConflictException, NotFoundException } from '@nestjs/common';
import { PoolClient } from 'pg';
import type { ApprovalDetails } from './receipt-approval-input';
import type { ActualLine } from './receipt-review-input';
import type { ReviewRow } from './receipt-review-store';

export async function requireApprovalEvidence(client: PoolClient, review: ReviewRow) {
  const missing = await client.query<{ issueId: string; purpose: string }>(
    `SELECT i.id AS "issueId", required.purpose
     FROM receipt_review_issues i CROSS JOIN LATERAL unnest(i.required_evidence) AS required(purpose)
     WHERE i.review_id = $1 AND NOT EXISTS (
       SELECT 1 FROM files f
       WHERE f.warehouse_id = $2 AND f.purpose = required.purpose
         AND ${issueEvidenceTarget('$3', '$4::boolean')}
     )
     ORDER BY i.id, required.purpose`, [review.id, review.warehouse_id, review.receipt_id, review.source === 'customer_delivery'],
  );
  if (missing.rowCount) {
    throw new ConflictException({
      code: 'REQUIRED_RECEIPT_EVIDENCE',
      message: 'Upload the requested evidence before approving this receipt',
      missingEvidence: missing.rows,
    });
  }
}

export interface ReleasedReceipt {
  change: import('../sync/warehouse-change').WarehouseChange;
  receiptNo: string;
  customerId: string;
  actualRevision: number;
  actualLines: ActualLine[];
  at: Date;
}

export async function recordReceiptApproval(
  client: PoolClient, review: ReviewRow, release: ReleasedReceipt, approval: ApprovalDetails, approverId: string,
) {
  const { rows: products } = await client.query<{
    receipt_line_id: string; brand: string | null; size: string | null;
    name_ar: string | null; name_en: string | null; name_cn: string | null; photo_url: string | null;
  }>(
    `SELECT line.id AS receipt_line_id, line.brand, line.size, p.name_ar, p.name_en, p.name_cn, p.photo_url
     FROM receipt_lines line
     JOIN jsonb_to_recordset($2::jsonb) AS actual("receiptLineId" uuid, "productId" uuid)
       ON actual."receiptLineId" = line.id
     JOIN products p ON p.id = actual."productId" WHERE line.receipt_id = $1`,
    [review.receipt_id, JSON.stringify(release.actualLines)],
  );
  const byLine = new Map(products.map(product => [product.receipt_line_id, product]));
  const { lineDetails, ...header } = approval;
  const display = new Map(lineDetails?.map(row => [row.receiptLineId, row]));
  const lines = release.actualLines.map((line) => {
    const product = byLine.get(line.receiptLineId);
    const approved = display.get(line.receiptLineId);
    display.delete(line.receiptLineId);
    return {
      ...(line.deliveryGoods ? {
        description: approved?.description ?? line.observedName, customerNote: approved?.customerNote ?? null,
        material: line.deliveryGoods.material,
        cbmBasis: line.deliveryGoods.cbmBasis, cbmValue: line.deliveryGoods.cbmValue,
        weightBasis: line.deliveryGoods.weightBasis, weightValue: line.deliveryGoods.weightValue,
      } : {}),
      receiptLineId: line.receiptLineId, orderLineId: line.orderLineId, productId: line.productId!, modelNo: line.modelNo,
      ...(line.unexpectedKind ? { unexpectedKind: line.unexpectedKind } : {}),
      nameAr: product?.name_ar ?? null, nameEn: product?.name_en ?? null, nameCn: product?.name_cn ?? null,
      photoUrl: product?.photo_url ?? null,
      brand: product?.brand ?? null, size: product?.size ?? null, condition: line.condition,
      cartons: line.cartons, unitsPerCarton: line.unitsPerCarton, totalUnits: line.totalUnits,
      lengthCm: line.lengthCm, widthCm: line.widthCm, heightCm: line.heightCm,
      cbm: line.cbm === null ? null : line.cbm.toFixed(6),
      weightKg: line.weightKg === null ? null : line.weightKg.toFixed(3),
    };
  });
  if (display.size) throw new BadRequestException('Voucher details must reference this delivery’s approved rows');
  const cbm = sumMeasured(release.actualLines, 'cbm', 6);
  const weight = sumMeasured(release.actualLines, 'weightKg', 3);
  if (approval.pricing.decision === 'priced' && cbm === null) {
    throw new ConflictException({
      code: 'APPROVAL_CBM_REQUIRED', message: 'All approved lines must have CBM for a priced receipt',
    });
  }
  const rate = approval.pricing.ratePerCbm;
  const totalCost = rate === null || cbm === null
    ? null : decimal((cbm * units(rate, 4) + 50_000_000n) / 100_000_000n, 2);
  const snapshot = {
    receiptId: review.receipt_id, receiptNo: release.receiptNo, reviewId: review.id,
    ...(release.actualLines[0]?.deliveryGoods ? { source: 'customer_delivery' } : {}),
    orderId: review.order_id, warehouseId: review.warehouse_id, customerId: release.customerId,
    arrivedAt: review.arrived_at, approvedAt: release.at, approvedBy: approverId, actualRevision: release.actualRevision,
    lines,
    totals: {
      cartons: lines.reduce((sum, line) => sum + line.cartons, 0),
      units: lines.every(line => line.totalUnits !== null) ? lines.reduce((sum, line) => sum + line.totalUnits!, 0) : null,
      cbm: cbm === null ? null : decimal(cbm, 6),
      weightKg: weight === null ? null : decimal(weight, 3),
    },
    ...header,
    pricing: { ...approval.pricing, totalCost },
  };
  await client.query(
    `INSERT INTO receipt_approvals (receipt_id, review_id, actual_revision, approver_id, approved_at, snapshot)
     VALUES ($1, $2, $3, $4, $5, $6)`, [
      review.receipt_id, review.id, release.actualRevision, approverId, release.at, JSON.stringify(snapshot),
    ],
  );
  return snapshot;
}

// JSON fields present in the database use ISO timestamps. Existing snapshots omit the optional image.
type SavedApproval = Awaited<ReturnType<typeof recordReceiptApproval>>;
export type ReceiptSnapshot = Omit<SavedApproval, 'arrivedAt' | 'approvedAt' | 'lines'> & {
  arrivedAt: string; approvedAt: string;
  lines: Array<Omit<SavedApproval['lines'][number], 'photoUrl'> & { photoUrl?: string | null }>;
};

export async function loadReceiptSnapshot(client: PoolClient, warehouseId: string, receiptId: string) {
  const { rows: [row] } = await client.query<{ snapshot: ReceiptSnapshot }>(
    `SELECT a.snapshot FROM receipt_approvals a
     JOIN receipt_reviews r ON r.id = a.review_id AND r.receipt_id = a.receipt_id
     WHERE a.receipt_id = $1 AND r.warehouse_id = $2`, [receiptId, warehouseId],
  );
  if (!row) throw new NotFoundException('Approved delivery not found');
  return row.snapshot;
}

function sumMeasured(lines: ActualLine[], field: 'cbm' | 'weightKg', scale: number): bigint | null {
  let sum = 0n;
  for (const line of lines) {
    const value = line[field];
    if (value === null) return null;
    sum += units(value.toFixed(scale), scale);
  }
  return sum;
}

function units(value: string, scale: number) {
  const [whole, fraction = ''] = value.split('.');
  return BigInt(whole + fraction.padEnd(scale, '0'));
}

function decimal(value: bigint, scale: number) {
  const digits = value.toString().padStart(scale + 1, '0');
  return `${digits.slice(0, -scale)}.${digits.slice(-scale)}`;
}
