import { lockCatalog } from '../trash/trash-store';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { WhatsAppDeliveryService } from '../customer-whatsapp/whatsapp-delivery.service';
import { DocumentEmailService } from '../document-email/document-email.service';
import { ExportsService } from '../exports/exports.service';
import { StaffNotificationsService } from '../staff-notifications/staff-notifications.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole } from '../tenancy/types';
import { ActualLine, openReview, reviewChange, reviewSource, reviewUuid } from './receipt-review-input';
import { appendRevisionIssues, compareReceipt, comparisonGaps, receivingTolerance } from './receipt-discrepancies';
import { calculateCbm, deliveryTotals } from './delivery-measurements';
import { createReceiptReview, HistoryAction, recordReview, ReviewRow, ReviewStatus } from './receipt-review-store';
import { recordReceiptApproval, ReleasedReceipt, requireApprovalEvidence } from './receipt-approval-store';
import { ReceiptReleaseService } from './receipt-release.service';
import { createCatalogProduct } from '../catalog/catalog.service';
import { RealtimeService } from '../realtime/realtime.service';
import type { WarehouseChange } from '../sync/warehouse-change';

type IssueStatus = 'new' | 'under_review' | 'returned' | 'resolved';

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
    private readonly staff: StaffNotificationsService,
    private readonly release: ReceiptReleaseService,
    private readonly exports: ExportsService,
    private readonly whatsapp: WhatsAppDeliveryService,
    private readonly email: DocumentEmailService,
    private readonly realtime: RealtimeService,
  ) {}

  list(user: AuthenticatedUser, warehouse: string, after?: string, sourceFilter?: unknown) {
    const source = reviewSource(sourceFilter);
    const cursor = after === undefined ? null : reviewUuid(after, 'after');
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      const result = await client.query<ReviewRow>(
        `SELECT r.*, receipt.source, receipt.status AS stock_status, receipt.released_at, v.viewed_at
         FROM receipt_reviews r
         JOIN receipts receipt ON receipt.id = r.receipt_id
         LEFT JOIN receipt_review_views v ON v.review_id = r.id AND v.revision = r.revision AND v.user_id = $4
         WHERE r.warehouse_id = $1 AND ($2::uuid IS NULL OR r.id > $2)
           AND ($3::boolean OR r.worker_id = $4)
           AND ($5::text IS NULL OR receipt.source = $5)
         ORDER BY r.id LIMIT 51`,
        [warehouseId, cursor, isOfficeRole(actor.role), actor.id, source],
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
        `SELECT i.id, i.order_line_id AS "orderLineId", i.receipt_line_id AS "receiptLineId", i.kind,
                i.expected::float8, i.actual::float8, i.expected_text AS "expectedText", i.actual_text AS "actualText",
                i.worker_note AS "workerNote", i.created_revision AS "createdRevision", i.status,
                i.required_evidence AS "requiredEvidence",
                v.viewed_at AS "viewedAt"
         FROM receipt_review_issues i
         LEFT JOIN receipt_review_issue_views v
           ON v.review_id = i.review_id AND v.issue_id = i.id AND v.revision = $2 AND v.user_id = $3
         WHERE i.review_id = $1 ORDER BY i.created_revision, i.id`, [review.id, review.revision, actor.id],
      );
      const office = isOfficeRole(actor.role);
      const history = await client.query(
        `SELECT h.id::text, h.actor_id AS "actorId", h.revision, h.action, h.issue_id AS "issueId",
                h.assignee_id AS "assigneeId", h.note, h.created_at AS "createdAt",
                ${office ? 'actor.name' : "CASE WHEN actor.role IN ('owner', 'trader') THEN NULLIF(BTRIM(actor.name), '') END"} AS "actorName"
         FROM receipt_review_history h
         LEFT JOIN users actor ON actor.id = h.actor_id AND actor.tenant_id = app_current_tenant_id()
         WHERE h.review_id = $1 ORDER BY h.id`, [review.id],
      );
      const products = await client.query(
        `SELECT DISTINCT p.id, p.name_ar AS "nameAr", p.name_en AS "nameEn",
                p.name_cn AS "nameCn", p.model_no AS "modelNo", p.photo_url AS "photoUrl"
         FROM products p WHERE p.id IN (SELECT product_id FROM order_lines WHERE order_id = $1)
           OR p.id = ANY($2::uuid[])`,
        [review.order_id, revisions.rows.flatMap(row => row.lines.map((line: ActualLine) => line.productId).filter(Boolean))],
      );
      return {
        ...summary({ ...review, viewed_at: view.rows[0]?.viewed_at }),
        products: products.rows,
        expectedLines: review.expected_lines,
        actualRevisions: revisions.rows,
        comparisonGaps: comparisonGaps(review.expected_lines, revisions.rows.at(-1)?.lines ?? []),
        issues: issues.rows,
        history: history.rows,
      };
    });
  }

  approval(user: AuthenticatedUser, warehouse: string, id: string) {
    const reviewId = reviewUuid(id, 'reviewId');
    return this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      if (!isOfficeRole(actor.role)) throw new ForbiddenException('Office access required');
      const { rows: [approval] } = await client.query<{ snapshot: Record<string, unknown> }>(
        `SELECT a.snapshot FROM receipt_approvals a JOIN receipt_reviews r ON r.id = a.review_id
         WHERE a.review_id = $1 AND r.warehouse_id = $2`, [reviewId, warehouseId],
      );
      if (!approval) throw new NotFoundException('Approval snapshot not found');
      return approval.snapshot;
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
        const review = await createReceiptReview(client, actor, warehouseId, {
          id: command.receiptId, orderId: receipt.order_id, workerId: receipt.received_by,
          arrivedAt: receipt.received_at, submittedAt: receipt.created_at,
        }, command.assigneeId);
        return acknowledge(review);
      });
    });
  }

  async change(user: AuthenticatedUser, warehouse: string, id: string, action: string, input: unknown) {
    const reviewId = reviewUuid(id, 'reviewId');
    let stockChange: WarehouseChange | undefined;
    const result = await this.withAccess(user, warehouse, async (client, actor, warehouseId) => {
      const review = await this.load(client, actor, warehouseId, reviewId, 'FOR UPDATE');
      const change = reviewChange(action, input, review.source === 'customer_delivery');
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
          await this.acknowledgeView(client, actor, review, change.issueId);
          return acknowledge(review);
        }
        if (review.status === 'approved') throw new ConflictException('Receipt review is already approved');
        if (actor.role === 'trader' && review.assignee_id !== actor.id) {
          throw new ForbiddenException('Review is assigned to a different recipient or is unassigned');
        }
        return this.apply(client, actor, review, change, value => { stockChange = value; });
      });
    });
    if (stockChange) this.realtime.publish(stockChange);
    return result;
  }

  private async acknowledgeView(client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, issueId: string | null) {
    if (!issueId) {
      const viewed = await client.query(
        `INSERT INTO receipt_review_views (review_id, user_id, revision) VALUES ($1, $2, $3)
         ON CONFLICT DO NOTHING`, [review.id, actor.id, review.revision],
      );
      if (viewed.rowCount) await recordReview(client, actor, review, 'viewed');
      return;
    }
    const issue = await client.query('SELECT 1 FROM receipt_review_issues WHERE review_id = $1 AND id = $2', [review.id, issueId]);
    if (!issue.rowCount) throw new NotFoundException('Review issue not found');
    const viewed = await client.query(
      `INSERT INTO receipt_review_issue_views (review_id, issue_id, user_id, revision) VALUES ($1, $2, $3, $4)
       ON CONFLICT DO NOTHING`, [review.id, issueId, actor.id, review.revision],
    );
    if (viewed.rowCount) await recordReview(client, actor, review, 'viewed', issueId);
  }

  private async apply(client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, change: Change,
    onRelease: (change: WarehouseChange) => void) {
    let action: HistoryAction;
    let status = review.status;
    let assignee = review.assignee_id;
    let issueId = change.issueId;
    let released: ReleasedReceipt | undefined;
    switch (change.action) {
      case 'confirm-customer': {
        if (review.source !== 'customer_delivery') throw new BadRequestException('Customer selection requires a direct delivery');
        const customer = await client.query("SELECT id FROM parties WHERE id = $1 AND type = 'customer' FOR KEY SHARE", [change.customerId]);
        if (!customer.rowCount) throw new BadRequestException('Select a customer from the tenant catalog');
        await client.query('UPDATE receipt_reviews SET confirmed_customer_id = $2 WHERE id = $1', [review.id, change.customerId]);
        action = 'customer_confirmed';
        break;
      }
      case 'reassign':
        await this.checkAssignee(client, review.warehouse_id, change.assigneeId);
        assignee = change.assigneeId;
        action = 'reassigned';
        break;
      case 'return':
        if (!review.worker_id || !await this.activeMember(client, review.warehouse_id, review.worker_id, ['worker'])) {
          throw new ConflictException('The original worker is unavailable in this warehouse');
        }
        if (change.receiptLineId) {
          if (issueId || !(await client.query('SELECT id FROM receipt_lines WHERE id = $1 AND receipt_id = $2',
            [change.receiptLineId, review.receipt_id])).rowCount) throw new BadRequestException('Select a row on this receipt for the new issue');
        }
        if (issueId) {
          await this.setIssueStatus(client, review.id, issueId, 'returned', ['new', 'under_review']);
        } else {
          const inserted = await client.query<{ id: string }>(
            `INSERT INTO receipt_review_issues (review_id, kind, status, created_revision, receipt_line_id)
             VALUES ($1, 'manual', 'returned', $2, $3) RETURNING id`, [review.id, review.revision + 1, change.receiptLineId ?? null],
          );
          issueId = inserted.rows[0].id;
        }
        if (change.requiredEvidence !== undefined) {
          if (review.source === 'customer_delivery' && change.requiredEvidence.some(p => ['supplier_invoice','supplier_receipt'].includes(p)) &&
              (await client.query('SELECT receipt_line_id FROM receipt_review_issues WHERE id = $1 AND review_id = $2', [issueId, review.id])).rows[0]?.receipt_line_id) {
            throw new BadRequestException('Request supplier paperwork on a delivery-level issue');
          }
          await client.query(
            `UPDATE receipt_review_issues
             SET required_evidence = ARRAY(
               SELECT DISTINCT purpose FROM unnest(required_evidence || $3::text[]) AS item(purpose) ORDER BY purpose
             ) WHERE review_id = $1 AND id = $2`,
            [review.id, issueId, change.requiredEvidence],
          );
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
      case 'identify':
        await this.identifyProduct(client, actor, review, change);
        status = await this.issueStatus(client, review.id);
        action = 'identity_resolved';
        break;
      case 'approve':
        if (await this.issueStatus(client, review.id) !== 'resolved') {
          throw new ConflictException('Resolve every review issue before approval');
        }
        if (review.stock_status === 'held') {
          if (!await this.activeMember(client, review.warehouse_id, actor.id, [actor.role])) {
            throw new ForbiddenException('Warehouse approval access denied');
          }
          if (!change.approval) throw new BadRequestException('Confirmed customer and voucher details are required');
          await requireApprovalEvidence(client, review);
          released = await this.release.releaseHeldReceipt(client, actor, review);
          if (released) onRelease(released.change);
        } else if (change.approval) {
          throw new ConflictException('A previously posted receipt cannot create a new approval snapshot');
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
           approved_at = CASE WHEN $2 = 'approved' THEN COALESCE($5::timestamptz, clock_timestamp()) END
       WHERE id = $1 RETURNING *`, [review.id, status, assignee, actor.id, released?.at ?? null],
    );
    const next = updated.rows[0];
    if (released && change.approval) {
      await lockCatalog(client, actor.tenantId);
      const snapshot = await recordReceiptApproval(client, next, released, change.approval, actor.id);
      const voucher = await this.exports.queueReceiptDocument(client, actor, review.warehouse_id, review.receipt_id, 'receipt_voucher');
      if (review.source !== 'customer_delivery' && snapshot.whatsAppNumber) {
        await this.whatsapp.recordApproval(client, actor, review.warehouse_id, review.receipt_id, voucher.id, snapshot.whatsAppNumber);
      }
      if (review.source !== 'customer_delivery') await this.email.recordApproval(client, actor, review.warehouse_id, voucher.id, change.approval.customerEmail);
    }
    await recordReview(client, actor, next, action, issueId, action === 'reassigned' || action === 'replied' ? assignee : null, change.note, {
      ...(change.requiredEvidence !== undefined ? { requiredEvidence: change.requiredEvidence } : {}),
      ...(action === 'reassigned' ? { previousAssigneeId: review.assignee_id } : {}),
      ...(released ? { snapshotReceiptId: review.receipt_id } : {}),
      ...(change.customerId ? { customerId: change.customerId } : {}),
      ...(change.identity ? { receiptLineId: change.identity.receiptLineId, disposition: change.identity.disposition } : {}),
    });
    if (action === 'returned' || action === 'replied' || action === 'reassigned' || action === 'approved') {
      await this.staff.record(client, next.id, next.revision, action, issueId);
    }
    return acknowledge(next);
  }

  private async identifyProduct(client: PoolClient, actor: AuthenticatedUser, review: ReviewRow, change: Change) {
    if (review.stock_status !== 'held') throw new ConflictException('Only held goods can be identified');
    const identity = change.identity!;
    const { rows: [previous] } = await client.query<{ actual_lines: ActualLine[] }>(
      'SELECT actual_lines FROM receipt_review_revisions WHERE review_id = $1 ORDER BY revision DESC LIMIT 1', [review.id],
    );
    const line = previous.actual_lines.find(item => item.receiptLineId === identity.receiptLineId);
    if (!line || (!line.unexpectedKind && !line.deliveryGoods)) throw new BadRequestException('Select a goods row requiring identification');
    await lockCatalog(client, actor.tenantId);
    let productId = identity.productId ?? line.productId;
    if (identity.newProduct) productId = (await createCatalogProduct(client, actor, identity.newProduct)).id;
    if (productId) {
      const product = await client.query('SELECT id FROM products WHERE id = $1 FOR KEY SHARE', [productId]);
      if (!product.rowCount) throw new BadRequestException('Actual product is unavailable');
    }
    const actual = previous.actual_lines.map(item => item === line ? {
      ...item, productId, disposition: identity.disposition as 'accepted' | 'held',
    } : item);
    await client.query(
      'INSERT INTO receipt_review_revisions (review_id, revision, actor_id, actual_lines) VALUES ($1, $2, $3, $4)',
      [review.id, review.revision + 1, actor.id, JSON.stringify(actual)],
    );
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
      const { cbmBasis, cbmValue, weightBasis, weightValue, ...observations } = edit;
      const revised = { ...line, ...observations, ...(line.unexpectedKind || line.deliveryGoods ? { disposition: 'held' as const } : {}) };
      if (line.deliveryGoods) {
        if ('weightKg' in edit || edit.observedName === null) throw new BadRequestException('Supply a description and use weightValue with its basis');
        revised.deliveryGoods = { ...line.deliveryGoods,
          ...(cbmBasis !== undefined && { cbmBasis }), ...(cbmValue !== undefined && { cbmValue }),
          ...(weightBasis !== undefined && { weightBasis }), ...(weightValue !== undefined && { weightValue }) };
        Object.assign(revised, deliveryTotals(revised, revised.deliveryGoods));
      } else if ([cbmBasis, cbmValue, weightBasis, weightValue].some(value => value !== undefined)) {
        throw new BadRequestException('Measurement basis edits require a customer delivery');
      }
      if ('cartons' in edit || 'unitsPerCarton' in edit || 'totalUnits' in edit) {
        const packedUnits = revised.unitsPerCarton === null ? null : revised.unitsPerCarton * revised.cartons;
        if (edit.totalUnits != null && packedUnits !== null && edit.totalUnits !== packedUnits) {
          throw new BadRequestException('Total units must match cartons times pieces per carton. Use separate lines for split packing.');
        }
        const previousCount = !('totalUnits' in edit) && line.unitsPerCarton === null && line.totalUnitsObserved
          ? line.totalUnits : null;
        revised.totalUnits = edit.totalUnits ?? packedUnits ?? previousCount;
        revised.totalUnitsObserved = revised.totalUnits !== null;
      }
      if (!line.deliveryGoods && ('cartons' in edit || 'lengthCm' in edit || 'widthCm' in edit || 'heightCm' in edit)) {
        revised.cbm = calculateCbm(revised);
      }
      return revised;
    });
    if (corrections.size) throw new BadRequestException('Every correction must reference a line on this receipt');
    if (review.stock_status === 'held') {
      await this.release.reserveCorrection(client, review, actual);
      if (review.source === 'customer_delivery' || review.expected_lines.some(line => line.remainingUnits !== undefined)) {
        const tolerance = await receivingTolerance(client, actor.tenantId);
        await appendRevisionIssues(client, review.id, review.revision + 1,
          compareReceipt(review.expected_lines, previous.actual_lines, tolerance, true),
          compareReceipt(review.expected_lines, actual, tolerance, true));
      }
    }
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
      `SELECT review.*, receipt.source, receipt.status AS stock_status, receipt.released_at FROM receipt_reviews review
       JOIN receipts receipt ON receipt.id = review.receipt_id
       WHERE review.warehouse_id = $1 AND review.id = $2
         AND ($3::boolean OR review.worker_id = $4) ${lock} OF review`,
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


}

function acknowledge(review: ReviewRow): Acknowledgment {
  return { id: review.id, revision: review.revision, status: review.status };
}

function summary(review: ReviewRow) {
  return {
    ...acknowledge(review),
    ...(review.source === 'customer_delivery' ? { source: review.source, confirmedCustomerId: review.confirmed_customer_id } : {}),
    receiptId: review.receipt_id, orderId: review.order_id, warehouseId: review.warehouse_id,
    workerId: review.worker_id, assigneeId: review.assignee_id,
    arrivedAt: review.arrived_at, submittedAt: review.submitted_at, createdAt: review.created_at,
    approvedBy: review.approved_by, approvedAt: review.approved_at, viewedAt: review.viewed_at ?? null,
    stockState: review.stock_status === 'held' ? 'held' : review.released_at ? 'released' : 'posted',
    releasedAt: review.released_at ?? null,
  };
}
