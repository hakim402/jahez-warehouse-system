import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole } from '../tenancy/types';
import { ActualLine, openReview, reviewChange, reviewUuid } from './receipt-review-input';
import { calculateCbm } from './receiving.service';

type ReviewStatus = 'new' | 'under_review' | 'returned' | 'resolved' | 'approved';
type IssueStatus = 'new' | 'under_review' | 'returned' | 'resolved';
type HistoryAction = 'opened' | 'viewed' | 'returned' | 'replied' | 'resolved' | 'reassigned' | 'approved';

interface ReviewRow {
  id: string;
  receipt_id: string;
  order_id: string;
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
  expected_lines: unknown[];
  viewed_at?: Date | null;
}

interface Acknowledgment {
  id: string;
  revision: number;
  status: ReviewStatus;
}

type Change = ReturnType<typeof reviewChange>;

@Injectable()
export class ReceiptReviewsService {
  constructor(
    private readonly database: DatabaseService,
    private readonly tenancy: TenancyService,
  ) {}

  list(user: AuthenticatedUser, warehouse: string, after?: string) {
    const cursor = after === undefined ? null : reviewUuid(after, 'after');
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      const result = await client.query<ReviewRow>(
        `SELECT r.*, v.viewed_at
         FROM receipt_reviews r
         LEFT JOIN receipt_review_views v ON v.review_id = r.id AND v.revision = r.revision AND v.user_id = $4
         WHERE r.warehouse_id = $1 AND ($2::uuid IS NULL OR r.id > $2)
           AND ($3::boolean OR r.worker_id = $4)
         ORDER BY r.id LIMIT 51`,
        [warehouseId, cursor, isOfficeRole(actor.role), actor.id],
      );
      const rows = result.rows.slice(0, 50);
      return { reviews: rows.map(summary), nextCursor: result.rows.length > 50 ? rows[49].id : null };
    });
  }

  detail(user: AuthenticatedUser, warehouse: string, id: string) {
    const reviewId = reviewUuid(id, 'reviewId');
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      const review = await this.load(client, actor, warehouseId, reviewId, 'FOR SHARE');
      const view = await client.query<{ viewed_at: Date }>(
        'SELECT viewed_at FROM receipt_review_views WHERE review_id = $1 AND user_id = $2 AND revision = $3',
        [review.id, actor.id, review.revision],
      );
      const revisions = await client.query(
        `SELECT revision, actor_id AS "actorId", actual_lines AS lines, created_at AS "createdAt"
         FROM receipt_review_revisions WHERE review_id = $1 ORDER BY revision`, [review.id],
      );
      const issues = await client.query(
        `SELECT id, order_line_id AS "orderLineId", receipt_line_id AS "receiptLineId", kind,
                expected::float8, actual::float8, status
         FROM receipt_review_issues WHERE review_id = $1 ORDER BY id`, [review.id],
      );
      const history = await client.query(
        `SELECT id::text, actor_id AS "actorId", revision, action, issue_id AS "issueId",
                assignee_id AS "assigneeId", note, created_at AS "createdAt"
         FROM receipt_review_history WHERE review_id = $1 ORDER BY receipt_review_history.id`, [review.id],
      );
      return {
        ...summary({ ...review, viewed_at: view.rows[0]?.viewed_at }),
        expectedLines: review.expected_lines,
        actualRevisions: revisions.rows,
        issues: issues.rows,
        history: history.rows,
      };
    });
  }

  open(user: AuthenticatedUser, warehouse: string, input: unknown) {
    const command = openReview(input);
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      if (!isOfficeRole(actor.role)) throw new ForbiddenException('Office access required');
      const { rows: [receipt] } = await client.query<{
        order_id: string; received_by: string | null; received_at: Date; created_at: Date;
      }>(
        `SELECT r.order_id, r.received_by, r.received_at, r.created_at
         FROM receipts r JOIN orders o ON o.id = r.order_id AND o.warehouse_id = r.warehouse_id
         WHERE r.id = $1 AND r.warehouse_id = $2 AND r.status = 'confirmed'`,
        [command.receiptId, warehouseId],
      );
      if (!receipt) throw new NotFoundException('Confirmed order receipt not found');

      return this.once(client, actor, warehouseId, command, 'open', command.receiptId, null, async () => {
        if (actor.role === 'trader' && command.assigneeId && command.assigneeId !== actor.id) {
          throw new ForbiddenException('Only an owner can assign another reviewer');
        }
        await this.checkAssignee(client, warehouseId, command.assigneeId);
        const expected = await client.query(
          `SELECT l.id AS "orderLineId", l.product_id AS "productId", p.model_no AS "modelNo",
                  l.cartons, l.qty_per_carton AS "unitsPerCarton", l.qty AS "totalUnits",
                  l.brand, l.size, l.cbm::float8, l.weight::float8 AS "weightKg"
           FROM order_lines l JOIN products p ON p.id = l.product_id
           WHERE l.order_id = $1 ORDER BY l.id`, [receipt.order_id],
        );
        const actual = await client.query<ActualLine>(
          `SELECT l.id AS "receiptLineId", l.order_line_id AS "orderLineId", l.product_id AS "productId",
                  p.model_no AS "modelNo", l.cartons, NULL AS "unitsPerCarton", l.qty AS "totalUnits",
                  l.length_cm::float8 AS "lengthCm", l.width_cm::float8 AS "widthCm",
                  l.height_cm::float8 AS "heightCm", l.cbm::float8, l.weight_kg::float8 AS "weightKg",
                  l.condition, NULL AS observation
           FROM receipt_lines l JOIN products p ON p.id = l.product_id
           WHERE l.receipt_id = $1 ORDER BY l.id`, [command.receiptId],
        );
        const { rows: [review] } = await client.query<ReviewRow>(
          `INSERT INTO receipt_reviews
             (tenant_id, warehouse_id, receipt_id, order_id, worker_id, arrived_at, submitted_at, expected_lines, assignee_id)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
           ON CONFLICT (receipt_id) DO NOTHING RETURNING *`,
          [actor.tenantId, warehouseId, command.receiptId, receipt.order_id, receipt.received_by,
            receipt.received_at, receipt.created_at, JSON.stringify(expected.rows), command.assigneeId],
        );
        if (!review) throw new ConflictException({ code: 'RECEIPT_REVIEW_EXISTS', message: 'Receipt already has a review' });

        await client.query(
          `INSERT INTO receipt_review_revisions (review_id, revision, actor_id, actual_lines) VALUES ($1, 1, $2, $3)`,
          [review.id, receipt.received_by, JSON.stringify(actual.rows)],
        );
        await client.query(
          `INSERT INTO receipt_review_issues (review_id, id, order_line_id, receipt_line_id, kind, expected, actual)
           SELECT $1, id, order_line_id, receipt_line_id, type, expected, actual FROM findings WHERE receipt_id = $2`,
          [review.id, command.receiptId],
        );
        await this.record(client, actor, review, 'opened', null, command.assigneeId);
        return acknowledge(review);
      });
    });
  }

  change(user: AuthenticatedUser, warehouse: string, id: string, action: string, input: unknown) {
    const reviewId = reviewUuid(id, 'reviewId');
    const change = reviewChange(action, input);
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      const review = await this.load(client, actor, warehouseId, reviewId, 'FOR UPDATE');
      const office = isOfficeRole(actor.role);
      if (change.action === 'reply' ? actor.role !== 'worker' || review.worker_id !== actor.id
          : change.action !== 'view' && !office) {
        throw new ForbiddenException('This role cannot perform the review action');
      }
      if (change.action === 'reassign' && actor.role !== 'owner') {
        throw new ForbiddenException('Only an owner can reassign the review');
      }

      return this.once(client, actor, warehouseId, change, change.action, review.receipt_id, review.id, async () => {
        if (review.revision !== change.expectedRevision) {
          throw new ConflictException({
            code: 'STALE_REVIEW', message: 'The receipt review has changed', currentRevision: review.revision,
          });
        }
        if (change.action === 'view') {
          const inserted = await client.query(
            `INSERT INTO receipt_review_views (review_id, user_id, revision) VALUES ($1, $2, $3)
             ON CONFLICT DO NOTHING`, [review.id, actor.id, review.revision],
          );
          if (inserted.rowCount) await this.record(client, actor, review, 'viewed');
          return acknowledge(review);
        }
        if (review.status === 'approved') throw new ConflictException('Receipt review is already approved');
        if (actor.role === 'trader' && review.assignee_id !== actor.id) {
          throw new ForbiddenException('Review is assigned to a different recipient or is unassigned');
        }
        return this.apply(client, actor, review, change);
      });
    });
  }

  private async apply(client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, change: Change) {
    let action: HistoryAction;
    let status = review.status;
    let assignee = review.assignee_id;
    let issueId = change.issueId;
    switch (change.action) {
      case 'reassign':
        await this.checkAssignee(client, review.warehouse_id, change.assigneeId);
        assignee = change.assigneeId;
        action = 'reassigned';
        break;
      case 'return':
        if (!review.worker_id || !await this.activeMember(client, review.warehouse_id, review.worker_id, ['worker'])) {
          throw new ConflictException('The original worker is unavailable in this warehouse');
        }
        if (issueId) {
          await this.setIssueStatus(client, review.id, issueId, 'returned', ['new', 'under_review']);
        } else {
          const inserted = await client.query<{ id: string }>(
            `INSERT INTO receipt_review_issues (review_id, kind, status) VALUES ($1, 'manual', 'returned') RETURNING id`,
            [review.id],
          );
          issueId = inserted.rows[0].id;
        }
        status = 'returned';
        action = 'returned';
        break;
      case 'reply':
        await this.setIssueStatus(client, review.id, issueId!, 'under_review', ['returned']);
        await this.saveActualRevision(client, actor, review, change.lines);
        status = await this.issueStatus(client, review.id);
        action = 'replied';
        break;
      case 'resolve':
        await this.setIssueStatus(client, review.id, issueId!, 'resolved', ['new', 'under_review']);
        status = await this.issueStatus(client, review.id);
        action = 'resolved';
        break;
      case 'approve':
        if (await this.issueStatus(client, review.id) !== 'resolved') {
          throw new ConflictException('Resolve every review issue before approval');
        }
        status = 'approved';
        action = 'approved';
        break;
      default:
        throw new Error('View acknowledgments are handled before changing the review');
    }

    const updated = await client.query<ReviewRow>(
      `UPDATE receipt_reviews
       SET revision = revision + 1, status = $2, assignee_id = $3,
           approved_by = CASE WHEN $2 = 'approved' THEN $4::uuid END,
           approved_at = CASE WHEN $2 = 'approved' THEN clock_timestamp() END
       WHERE id = $1 RETURNING *`, [review.id, status, assignee, actor.id],
    );
    const next = updated.rows[0];
    await this.record(client, actor, next, action, issueId, action === 'reassigned' ? assignee : null, change.note);
    return acknowledge(next);
  }

  private async setIssueStatus(
    client: PoolClient, reviewId: string, id: string, status: IssueStatus, from: IssueStatus[],
  ) {
    const current = await client.query<{ status: IssueStatus }>(
      'SELECT status FROM receipt_review_issues WHERE review_id = $1 AND id = $2', [reviewId, id],
    );
    if (!current.rows[0]) throw new NotFoundException('Review issue not found');
    if (!from.includes(current.rows[0].status)) throw new ConflictException('Review issue is in a different state');
    await client.query('UPDATE receipt_review_issues SET status = $3 WHERE review_id = $1 AND id = $2', [reviewId, id, status]);
  }

  private async issueStatus(client: PoolClient, reviewId: string): Promise<ReviewStatus> {
    const { rows: [counts] } = await client.query<{ returned: boolean; outstanding: boolean }>(
      `SELECT COALESCE(bool_or(status = 'returned'), false) AS returned,
              COALESCE(bool_or(status <> 'resolved'), false) AS outstanding
       FROM receipt_review_issues WHERE review_id = $1`, [reviewId],
    );
    if (counts.returned) return 'returned';
    return counts.outstanding ? 'under_review' : 'resolved';
  }

  private async saveActualRevision(
    client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, lines: Change['lines'],
  ) {
    const { rows: [previous] } = await client.query<{ actual_lines: ActualLine[] }>(
      `SELECT actual_lines FROM receipt_review_revisions WHERE review_id = $1 ORDER BY revision DESC LIMIT 1`, [review.id],
    );
    const corrections = new Map(lines.map((line) => [line.receiptLineId, line]));
    const actual = previous.actual_lines.map((line) => {
      const edit = corrections.get(line.receiptLineId);
      if (!edit) return line;
      corrections.delete(line.receiptLineId);
      const revised = { ...line, ...edit };
      if ('cartons' in edit || 'lengthCm' in edit || 'widthCm' in edit || 'heightCm' in edit) {
        revised.cbm = calculateCbm(revised);
      }
      return revised;
    });
    if (corrections.size) throw new BadRequestException('Every correction must reference a line on this receipt');
    await client.query(
      `INSERT INTO receipt_review_revisions (review_id, revision, actor_id, actual_lines) VALUES ($1, $2, $3, $4)`,
      [review.id, review.revision + 1, actor.id, JSON.stringify(actual)],
    );
  }

  private async withAccess<T>(
    user: AuthenticatedUser, warehouse: string,
    work: (client: PoolClient, actor: AuthenticatedUser, warehouseId: string) => Promise<T>,
  ): Promise<T> {
    const warehouseId = reviewUuid(warehouse, 'warehouseId');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const membership = await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId);
      if (!membership) throw new ForbiddenException('Warehouse access denied');
      return work(client, { ...user, role: membership.role }, warehouseId);
    });
  }

  private async load(
    client: PoolClient, actor: AuthenticatedUser, warehouseId: string, id: string, lock: 'FOR UPDATE' | 'FOR SHARE',
  ) {
    const { rows: [review] } = await client.query<ReviewRow>(
      `SELECT * FROM receipt_reviews WHERE warehouse_id = $1 AND id = $2
       AND ($3::boolean OR worker_id = $4) ${lock}`,
      [warehouseId, id, isOfficeRole(actor.role), actor.id],
    );
    if (!review) throw new NotFoundException('Receipt review not found');
    return review;
  }

  private async checkAssignee(client: PoolClient, warehouseId: string, id: string | null) {
    if (id && !await this.activeMember(client, warehouseId, id, ['owner', 'trader'])) {
      throw new BadRequestException('Assignee must be active office staff in this warehouse');
    }
  }

  private async activeMember(client: PoolClient, warehouseId: string, id: string, roles: string[]) {
    const { rowCount } = await client.query(
      `SELECT 1 FROM users u JOIN memberships m ON m.user_id = u.id AND m.tenant_id = u.tenant_id
       WHERE u.id = $1 AND m.warehouse_id = $2 AND u.active AND u.role = ANY($3::text[])
       FOR SHARE OF u`, [id, warehouseId, roles],
    );
    return Boolean(rowCount);
  }

  private async once(
    client: PoolClient, user: AuthenticatedUser, warehouseId: string,
    command: { operationId: string }, action: string, receiptId: string, reviewId: string | null,
    execute: () => Promise<Acknowledgment>,
  ) {
    const kind = `receipt.review.${action}`;
    const hash = createHash('sha256').update(JSON.stringify({ warehouseId, receiptId, reviewId, command })).digest('hex');
    const claim = await client.query(
      `INSERT INTO client_operations (tenant_id, operation_id, user_id, warehouse_id, kind, receipt_id, request_hash, created_by)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $3) ON CONFLICT (tenant_id, operation_id) DO NOTHING`,
      [user.tenantId, command.operationId, user.id, warehouseId, kind, receiptId, hash],
    );
    if (!claim.rowCount) {
      const existing = await client.query<{ response: Acknowledgment }>(
        `SELECT response FROM client_operations WHERE operation_id = $1 AND user_id = $2 AND warehouse_id = $3
         AND kind = $4 AND request_hash = $5`, [command.operationId, user.id, warehouseId, kind, hash],
      );
      if (existing.rows[0]?.response) return existing.rows[0].response;
      throw new ConflictException({ code: 'REVIEW_OPERATION_REUSED', message: 'Operation ID belongs to a different request' });
    }
    const result = await execute();
    await client.query('UPDATE client_operations SET response = $2 WHERE operation_id = $1',
      [command.operationId, JSON.stringify(result)]);
    return result;
  }

  private async record(
    client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, action: HistoryAction,
    issueId: string | null = null, assigneeId: string | null = null, note: string | null = null,
  ) {
    await client.query(
      `INSERT INTO receipt_review_history (review_id, actor_id, revision, action, issue_id, assignee_id, note)
       VALUES ($1, $2, $3, $4, $5, $6, $7)`, [review.id, actor.id, review.revision, action, issueId, assigneeId, note],
    );
    await recordAudit(client, {
      tenantId: actor.tenantId, userId: actor.id, warehouseId: review.warehouse_id,
      entity: 'receipt_review', entityId: review.id, action: `receipt.review.${action}`,
      after: { revision: review.revision, status: review.status, issueId, assigneeId },
    });
  }
}

function acknowledge(review: ReviewRow): Acknowledgment {
  return { id: review.id, revision: review.revision, status: review.status };
}

function summary(review: ReviewRow) {
  return {
    ...acknowledge(review),
    receiptId: review.receipt_id, orderId: review.order_id, warehouseId: review.warehouse_id,
    workerId: review.worker_id, assigneeId: review.assignee_id,
    arrivedAt: review.arrived_at, submittedAt: review.submitted_at, createdAt: review.created_at,
    approvedBy: review.approved_by, approvedAt: review.approved_at, viewedAt: review.viewed_at ?? null,
  };
}
