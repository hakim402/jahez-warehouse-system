import { ConflictException } from '@nestjs/common';
import { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { AuthenticatedUser } from '../tenancy/types';
import type { ExpectedLine } from './receipt-discrepancies';
import { ActualLine } from './receipt-review-input';

export type ReviewStatus = 'new' | 'under_review' | 'returned' | 'resolved' | 'approved';
export type HistoryAction = 'opened' | 'viewed' | 'returned' | 'replied' | 'resolved' | 'reassigned' | 'approved' | 'identity_resolved' | 'customer_confirmed';

export interface ReviewRow {
  id: string;
  receipt_id: string;
  order_id: string | null;
  confirmed_customer_id: string | null;
  source?: string;
  warehouse_id: string;
  worker_id: string | null;
  arrived_at: Date;
  submitted_at: Date;
  created_at: Date;
  status: ReviewStatus;
  revision: number;
  assignee_id: string | null;
  approved_by: string | null;
  approved_at: Date | null;
  expected_lines: ExpectedLine[];
  stock_status?: 'held' | 'confirmed';
  released_at?: Date | null;
  viewed_at?: Date | null;
}

export interface ReviewReceipt {
  id: string;
  orderId: string | null;
  workerId: string | null;
  arrivedAt: Date;
  submittedAt: Date;
}

export async function createReceiptReview(
  client: PoolClient, actor: AuthenticatedUser, warehouseId: string,
  receipt: ReviewReceipt, assigneeId: string | null,
  snapshots?: { expected: ExpectedLine[]; actual: ActualLine[] },
  assignPrimary = false,
): Promise<ReviewRow> {
  const expected = snapshots?.expected ?? (await client.query<ExpectedLine>(
    `SELECT l.id AS "orderLineId", l.product_id AS "productId", p.model_no AS "modelNo",
            l.cartons, l.qty_per_carton AS "unitsPerCarton", l.qty AS "totalUnits",
            l.brand, l.size, l.cbm::float8, l.weight::float8 AS "weightKg",
            l.length_cm::float8 AS "lengthCm", l.width_cm::float8 AS "widthCm", l.height_cm::float8 AS "heightCm"
     FROM order_lines l JOIN products p ON p.id = l.product_id
     WHERE l.order_id = $1 ORDER BY l.id`, [receipt.orderId],
  )).rows;
  const actual = snapshots?.actual ?? await readReceiptActual(client, receipt.id);
  const { rows: [review] } = await client.query<ReviewRow>(
    `INSERT INTO receipt_reviews
       (tenant_id, warehouse_id, receipt_id, order_id, worker_id, arrived_at, submitted_at, expected_lines, assignee_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
     ON CONFLICT (receipt_id) DO NOTHING RETURNING *`,
    [actor.tenantId, warehouseId, receipt.id, receipt.orderId, receipt.workerId,
      receipt.arrivedAt, receipt.submittedAt, JSON.stringify(expected), assigneeId],
  );
  if (!review) throw new ConflictException({ code: 'RECEIPT_REVIEW_EXISTS', message: 'Receipt already has a review' });

  await client.query(
    `INSERT INTO receipt_review_revisions (review_id, revision, actor_id, actual_lines) VALUES ($1, 1, $2, $3)`,
    [review.id, receipt.workerId, JSON.stringify(actual)],
  );
  await client.query(
    `INSERT INTO receipt_review_issues
       (review_id, id, order_line_id, receipt_line_id, kind, expected, actual, expected_text, actual_text, worker_note, required_evidence)
     SELECT $1, id, order_line_id, receipt_line_id, type, expected, actual, expected_text, actual_text, CASE WHEN type = 'worker_concern' THEN note END,
       CASE WHEN type = 'wrong' AND receipt_line_id IN (
         SELECT id FROM receipt_lines WHERE receipt_id = $2 AND unexpected_kind IS NOT NULL
       ) THEN ARRAY['piece_photo']::text[] ELSE ARRAY[]::text[] END
     FROM findings WHERE receipt_id = $2`,
    [review.id, receipt.id],
  );
  if (assignPrimary) {
    const assignment = await client.query<{ id: string | null }>('SELECT staff_assign_primary($1) AS id', [review.id]);
    review.assignee_id = assignment.rows[0].id;
  }
  await recordReview(client, actor, review, 'opened', null, review.assignee_id);
  return review;
}

export async function readReceiptActual(client: PoolClient, receiptId: string) {
  const result = await client.query<ActualLine>(
    `SELECT id AS "receiptLineId", order_line_id AS "orderLineId", product_id AS "productId",
            observed_model_no AS "modelNo", cartons, observed_units_per_carton AS "unitsPerCarton",
            qty AS "totalUnits", observed_unit_count AS "totalUnitsObserved",
            length_cm::float8 AS "lengthCm", width_cm::float8 AS "widthCm", height_cm::float8 AS "heightCm",
            cbm::float8, weight_kg::float8 AS "weightKg", condition, observation,
            unexpected_kind AS "unexpectedKind", observed_name AS "observedName",
            delivery_goods AS "deliveryGoods", CASE WHEN unexpected_kind IS NOT NULL OR delivery_goods IS NOT NULL THEN 'held' END AS disposition
     FROM receipt_lines WHERE receipt_id = $1 ORDER BY (delivery_goods->>'position')::int, id`, [receiptId],
  );
  return result.rows;
}

export async function recordReview(
  client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, action: HistoryAction,
  issueId: string | null = null, assigneeId: string | null = null, note: string | null = null,
  auditDetails: Record<string, unknown> = {},
) {
  await client.query(
    `INSERT INTO receipt_review_history (review_id, actor_id, revision, action, issue_id, assignee_id, note)
     VALUES ($1, $2, $3, $4, $5, $6, $7)`, [review.id, actor.id, review.revision, action, issueId, assigneeId, note],
  );
  await recordAudit(client, {
    tenantId: actor.tenantId, userId: actor.id, warehouseId: review.warehouse_id,
    entity: 'receipt_review', entityId: review.id, action: `receipt.review.${action}`,
    after: { revision: review.revision, status: review.status, issueId, assigneeId, ...auditDetails },
  });
}
