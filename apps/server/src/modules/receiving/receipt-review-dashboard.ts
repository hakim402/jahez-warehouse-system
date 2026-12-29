import { BadRequestException, ForbiddenException, Injectable } from '@nestjs/common';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedUser } from '../tenancy/types';
import { reviewSource, reviewUuid } from './receipt-review-input';
import type { ReviewStatus } from './receipt-review-store';

interface DashboardRow {
  id: string;
  warehouse_id: string;
  warehouse_name: string;
  receipt_id: string;
  receipt_no: string;
  order_id: string | null;
  source: string;
  order_no: string | null;
  revision: number;
  status: ReviewStatus;
  stock_state: 'posted' | 'held' | 'released';
  submitted_at: Date;
  assignee_id: string | null;
  assignee_name: string | null;
  assignee_available: boolean;
  worker_id: string | null;
  worker_name: string | null;
  worker_available: boolean;
  age_seconds: number;
  overdue: boolean;
  last_action: string | null;
  last_actor_id: string | null;
  last_action_at: Date | null;
}

@Injectable()
export class ReceiptReviewDashboard {
  constructor(private readonly database: DatabaseService) {}

  list(user: AuthenticatedUser, query: Record<string, unknown>) {
    if (user.role !== 'owner') throw new ForbiddenException('Owner access required');
    const warehouseId = query.warehouseId === undefined ? null : reviewUuid(query.warehouseId, 'warehouseId');
    const after = query.after === undefined ? null : reviewUuid(query.after, 'after');
    const unassigned = flag(query.unassigned, 'unassigned');
    const overdue = flag(query.overdue, 'overdue');
    const source = reviewSource(query.source);
    const status = query.status ?? 'open';
    if (typeof status !== 'string' || !['open', 'all', 'new', 'under_review', 'returned', 'resolved', 'approved'].includes(status)) {
      throw new BadRequestException('Invalid dashboard status');
    }

    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const { rows: [access] } = await client.query<{ owner: boolean; warehouse: boolean }>(
        `SELECT app_current_user_role() = 'owner' AS owner,
                ($1::uuid IS NULL OR app_has_warehouse_access($1::uuid)) AS warehouse`, [warehouseId],
      );
      if (!access.owner || !access.warehouse) throw new ForbiddenException('Owner warehouse access required');

      const result = await client.query<DashboardRow>(
        `SELECT r.id, r.warehouse_id, w.name AS warehouse_name, r.receipt_id, receipt.receipt_no,
                receipt.source, r.order_id, o.order_no, r.revision, r.status, r.submitted_at,
                CASE WHEN receipt.status = 'held' THEN 'held'
                     WHEN receipt.released_at IS NOT NULL THEN 'released' ELSE 'posted' END AS stock_state,
                r.assignee_id, assignee.name AS assignee_name, assignment.active AS assignee_available,
                r.worker_id, worker.name AS worker_name, assignment.worker_active AS worker_available,
                GREATEST(0, FLOOR(EXTRACT(EPOCH FROM (statement_timestamp() - r.submitted_at))))::float8 AS age_seconds,
                due.overdue, last.action AS last_action, last.actor_id AS last_actor_id, last.created_at AS last_action_at
         FROM receipt_reviews r
         JOIN warehouses w ON w.id = r.warehouse_id
         JOIN receipts receipt ON receipt.id = r.receipt_id
         LEFT JOIN orders o ON o.id = r.order_id
         LEFT JOIN staff_review_settings settings ON settings.warehouse_id = r.warehouse_id
         LEFT JOIN users assignee ON assignee.id = r.assignee_id AND assignee.tenant_id = r.tenant_id
         LEFT JOIN users worker ON worker.id = r.worker_id AND worker.tenant_id = r.tenant_id
         CROSS JOIN LATERAL (
           SELECT COALESCE(assignee.active AND assignee.role IN ('owner', 'trader') AND EXISTS (
             SELECT 1 FROM memberships m WHERE m.user_id = assignee.id AND m.tenant_id = r.tenant_id
               AND m.warehouse_id = r.warehouse_id
           ), false) AS active,
           COALESCE(worker.active AND worker.role = 'worker' AND EXISTS (
             SELECT 1 FROM memberships m WHERE m.user_id = worker.id AND m.tenant_id = r.tenant_id
               AND m.warehouse_id = r.warehouse_id
           ), false) AS worker_active
         ) assignment
         LEFT JOIN LATERAL (
           SELECT action, actor_id, created_at FROM receipt_review_history WHERE review_id = r.id ORDER BY id DESC LIMIT 1
         ) last ON true
         LEFT JOIN LATERAL (
           SELECT created_at FROM receipt_review_history
           WHERE review_id = r.id AND action <> 'viewed' ORDER BY id DESC LIMIT 1
         ) last_work ON true
         CROSS JOIN LATERAL (
           SELECT staff_review_overdue(r.status, COALESCE(last_work.created_at, r.created_at),
             COALESCE(settings.escalation_minutes, 120)) AS overdue
         ) due
         WHERE app_has_warehouse_access(r.warehouse_id)
           AND ($1::uuid IS NULL OR r.warehouse_id = $1)
           AND ($2::uuid IS NULL OR (r.submitted_at, r.id) > (
             SELECT c.submitted_at, c.id FROM receipt_reviews c WHERE c.id = $2
           ))
           AND ($3::text = 'all' OR ($3 = 'open' AND r.status <> 'approved') OR r.status = $3)
           AND (NOT $4::boolean OR NOT assignment.active) AND (NOT $5::boolean OR due.overdue)
           AND ($6::text IS NULL OR receipt.source = $6)
         ORDER BY r.submitted_at, r.id LIMIT 51`,
        [warehouseId, after, status, unassigned, overdue, source],
      );
      const page = result.rows.slice(0, 50);
      return { reviews: page.map(dashboardReview), nextCursor: result.rows.length > 50 ? page[49].id : null };
    });
  }
}

function dashboardReview(row: DashboardRow) {
  const assignee = row.assignee_id
    ? { id: row.assignee_id, name: row.assignee_name, available: row.assignee_available } : null;
  let nextActor: { kind: 'worker' | 'reviewer' | 'owner'; userId: string | null; name: string | null } | null = null;
  if (row.status === 'returned' && row.worker_available) {
    nextActor = { kind: 'worker', userId: row.worker_id, name: row.worker_name };
  } else if (row.status !== 'approved') {
    nextActor = assignee?.available && row.status !== 'returned'
      ? { kind: 'reviewer', userId: assignee.id, name: assignee.name }
      : { kind: 'owner', userId: null, name: null };
  }
  return {
    id: row.id, warehouseId: row.warehouse_id, warehouseName: row.warehouse_name,
    source: row.source, receiptId: row.receipt_id, receiptNo: row.receipt_no, orderId: row.order_id, orderNo: row.order_no,
    revision: row.revision, status: row.status, stockState: row.stock_state, submittedAt: row.submitted_at,
    assignee, nextActor, ageSeconds: row.age_seconds, overdue: row.overdue,
    lastAction: row.last_action
      ? { action: row.last_action, actorId: row.last_actor_id, at: row.last_action_at } : null,
  };
}

function flag(value: unknown, field: string) {
  if (value === undefined || value === 'false') return false;
  if (value === 'true') return true;
  throw new BadRequestException(`${field} must be true or false`);
}
