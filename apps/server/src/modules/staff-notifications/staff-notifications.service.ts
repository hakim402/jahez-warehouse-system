import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, OnModuleInit } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { JobsService } from '../jobs/jobs.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { allowedWebEndpoint, PushProvider, PushTarget, StaffPushProviders } from './staff-push.providers';

const queue = 'staff.notifications';

interface Notice {
  id: string;
  tenant_id: string;
  warehouse_id: string;
  recipient_id: string;
  recipient_role: AuthenticatedUser['role'];
}

interface Delivery {
  provider: PushProvider;
  generation: string;
  target: PushTarget;
}

@Injectable()
export class StaffNotificationsService implements OnModuleInit {
  constructor(
    private readonly database: DatabaseService,
    private readonly tenancy: TenancyService,
    private readonly jobs: JobsService,
    private readonly providers: StaffPushProviders,
  ) {}

  onModuleInit() {
    this.jobs.register(queue, async data => {
      if (data.sweep === true) return this.sweep();
      if (isUuid(data.notificationId)) return this.deliver(data.notificationId);
    }, { retryDelay: 15, workOptions: { pollingIntervalSeconds: 1, localConcurrency: 3 } });
    this.jobs.registerSchedule(queue, '* * * * *', { sweep: true });
  }

  async record(
    client: PoolClient, reviewId: string, revision: number,
    kind: 'submitted' | 'returned' | 'replied' | 'approved' | 'reassigned', issueId: string | null = null,
  ) {
    const notices = await client.query<Notice>('SELECT * FROM staff_record_notice($1, $2, $3, $4)',
      [reviewId, revision, kind, issueId]);
    await this.queueNotices(client, notices.rows);
  }

  async workerDocument(client: PoolClient, fileId: string) {
    const notices = await client.query<Notice>('SELECT * FROM staff_worker_document($1)', [fileId]);
    await this.queueNotices(client, notices.rows);
  }

  async sweep() {
    await this.database.runTransaction(async client => {
      await client.query('SELECT staff_expire_push()');
      const notices = await client.query<Notice>('SELECT * FROM staff_collect_reminders()');
      await this.queueNotices(client, notices.rows);
    });
  }

  private async queueNotices(client: PoolClient, notices: Notice[]) {
    for (const notice of notices) {
      await this.jobs.send(queue, { notificationId: notice.id }, undefined, client);
      // PostgreSQL delivers LISTEN signals only after this transaction commits.
      await client.query("SELECT pg_notify('jahez_staff_inbox', $1)", [JSON.stringify(notice)]);
    }
  }

  async deliver(notificationId: string) {
    const targets = await this.database.query<Delivery>('SELECT * FROM staff_push_targets($1)', [notificationId]);
    let retry = false;
    for (const { generation } of targets.rows) {
      const current = await this.database.query<Delivery>('SELECT * FROM staff_push_targets($1, $2)', [notificationId, generation]);
      const target = current.rows[0];
      if (!target) continue;
      try {
        const outcome = await this.providers.send(target.provider, target.target, notificationId);
        if (outcome !== 'disabled') {
          await this.database.query('SELECT staff_finish_push($1, $2, $3)', [notificationId, generation, outcome]);
        }
      } catch {
        retry = true;
      }
    }
    // Successful and terminal outcomes are durable, so retries skip those destinations.
    if (retry) throw new Error('Transient staff notification delivery failure');
  }

  list(user: AuthenticatedUser, query: Record<string, unknown>) {
    const after = query.after === undefined ? null : uuid(query.after, 'after');
    const limit = query.limit === undefined ? 30 : integer(query.limit, 'limit', 100, true);
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const result = await client.query(
        `SELECT id, review_id AS "reviewId", file_id AS "fileId", warehouse_id AS "warehouseId", issue_id AS "issueId",
                revision, kind, created_at AS "createdAt", opened_at AS "openedAt"
         FROM staff_notifications n WHERE ($1::uuid IS NULL OR (n.created_at, n.id) < (
           SELECT c.created_at, c.id FROM staff_notifications c WHERE c.id = $1
         ))
         ORDER BY n.created_at DESC, n.id DESC LIMIT $2`, [after, limit + 1],
      );
      const items = result.rows.slice(0, limit);
      return { items, nextCursor: result.rows.length > limit ? items.at(-1).id : null };
    });
  }

  item(user: AuthenticatedUser, value: string, open: boolean) {
    const id = uuid(value, 'notificationId');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const fields = `id, review_id AS "reviewId", file_id AS "fileId", warehouse_id AS "warehouseId", issue_id AS "issueId",
                      revision, kind, created_at AS "createdAt", opened_at AS "openedAt"`;
      const result = await client.query(open
        ? `UPDATE staff_notifications SET opened_at = COALESCE(opened_at, clock_timestamp()) WHERE id = $1 RETURNING ${fields}`
        : `SELECT ${fields} FROM staff_notifications WHERE id = $1`, [id]);
      if (!result.rowCount) throw new NotFoundException('Notification not found');
      return result.rows[0];
    });
  }

  availability(user: AuthenticatedUser) {
    const options = this.providers.availability();
    return isOfficeRole(user.role)
      ? { web: options.web, vapidPublicKey: options.vapidPublicKey }
      : { apns: options.apns, xiaomi: options.xiaomi };
  }

  bind(user: AuthenticatedUser, body: Record<string, unknown>) {
    const provider = providerId(body.provider);
    if (isOfficeRole(user.role) !== (provider === 'web')) throw new ForbiddenException('Push provider is unavailable for this role');
    if (!this.providers.availability()[provider]) throw new ConflictException('Push provider is not configured');
    const installationId = uuid(body.installationId, 'installationId');
    const target = destination(provider, body.target);
    const targetKey = createHash('sha256').update(provider + ':' + ('token' in target ? target.token : target.endpoint)).digest('hex');
    const expiresAt = body.expiresAt == null ? null : new Date(String(body.expiresAt));
    if (expiresAt && (!Number.isFinite(expiresAt.getTime()) || expiresAt.getTime() <= Date.now())) {
      throw new BadRequestException('expiresAt must be a future timestamp');
    }
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const result = await client.query<{ bound: boolean }>(
        'SELECT staff_bind_push($1, $2, $3, $4, $5, $6) AS bound',
        [user.sessionId, provider, installationId, targetKey, JSON.stringify(target), expiresAt],
      );
      if (!result.rows[0]?.bound) throw new ConflictException('The installation does not belong to this active session');
      return { provider, installationId };
    });
  }

  unbind(user: AuthenticatedUser, value: string) {
    const provider = providerId(value);
    return this.database.withTenant(user.tenantId, user.id, async client => {
      await client.query('SELECT staff_unbind_push($1, $2)', [user.sessionId, provider]);
    });
  }

  async settings(user: AuthenticatedUser, warehouse: string, body?: Record<string, unknown>) {
    const warehouseId = uuid(warehouse, 'warehouseId');
    const membership = await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId);
    if (membership?.role !== 'owner') throw new ForbiddenException('Owner warehouse access required');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const defaults = { primaryReviewerId: null, unreadMinutes: 30, escalationMinutes: 120 };
      const fields = `primary_reviewer_id AS "primaryReviewerId",
                      unread_minutes AS "unreadMinutes", escalation_minutes AS "escalationMinutes"`;
      if (body) {
        // Serialize settings writes with each other, and verify role in the database on every write.
        await client.query('SELECT pg_advisory_xact_lock(hashtextextended($1, 0))', ['jahez.staff-settings:' + warehouseId]);
      }
      const result = await client.query(
        `SELECT ${fields} FROM staff_review_settings WHERE warehouse_id = $1`, [warehouseId],
      );
      const before = result.rows[0] ?? defaults;
      if (!body) return before;
      if (body.primaryReviewerId === undefined) throw new BadRequestException('primaryReviewerId is required and may be null');
      const primary = body.primaryReviewerId === null ? null : uuid(body.primaryReviewerId, 'primaryReviewerId');
      const unread = integer(body.unreadMinutes, 'unreadMinutes', 10080);
      const escalation = integer(body.escalationMinutes, 'escalationMinutes', 10080);
      if (primary) {
        const reviewer = await client.query(
          `SELECT 1 FROM users u JOIN memberships m ON m.user_id = u.id AND m.tenant_id = u.tenant_id
           WHERE u.id = $1 AND u.active AND u.role IN ('owner', 'trader') AND m.warehouse_id = $2 FOR SHARE OF u`,
          [primary, warehouseId],
        );
        if (!reviewer.rowCount) throw new BadRequestException('Primary reviewer must be active office staff in this warehouse');
      }
      const saved = await client.query(
        `INSERT INTO staff_review_settings (warehouse_id, tenant_id, primary_reviewer_id, unread_minutes, escalation_minutes)
         VALUES ($1, $2, $3, $4, $5)
         ON CONFLICT (warehouse_id) DO UPDATE SET primary_reviewer_id = EXCLUDED.primary_reviewer_id,
           unread_minutes = EXCLUDED.unread_minutes, escalation_minutes = EXCLUDED.escalation_minutes
         RETURNING ${fields}`, [warehouseId, user.tenantId, primary, unread, escalation],
      );
      const after = saved.rows[0];
      await recordAudit(client, { tenantId: user.tenantId, userId: user.id, warehouseId,
        entity: 'warehouse', entityId: warehouseId, action: 'staff.review_settings', before, after });
      return after;
    });
  }
}

function uuid(value: unknown, label: string): string {
  if (!isUuid(value)) throw new BadRequestException(`${label} must be a UUID`);
  return value.toLowerCase();
}

function integer(value: unknown, label: string, maximum: number, queryString = false): number {
  const number = queryString && typeof value === 'string' && /^\d+$/.test(value) ? Number(value) : value;
  if (typeof number !== 'number' || !Number.isInteger(number) || number < 1 || number > maximum) {
    throw new BadRequestException(`${label} must be an integer between 1 and ${maximum}`);
  }
  return number;
}

function providerId(value: unknown): PushProvider {
  if (value !== 'apns' && value !== 'xiaomi' && value !== 'web') throw new BadRequestException('Unsupported push provider');
  return value;
}

function destination(provider: PushProvider, value: unknown): PushTarget {
  const input = value as Partial<{ token: string; endpoint: string; keys: Record<string, unknown> }> | null;
  if (provider === 'web') {
    if (typeof input?.endpoint !== 'string' || input.endpoint.length > 2048 || !allowedWebEndpoint(input.endpoint) ||
        !encoded(input.keys?.p256dh, 65) || !encoded(input.keys?.auth, 16)) {
      throw new BadRequestException('Invalid browser push subscription');
    }
    return { endpoint: input.endpoint, keys: { p256dh: input.keys!.p256dh as string, auth: input.keys!.auth as string } };
  }
  const token = input?.token;
  const pattern = provider === 'apns' ? /^(?:[\da-fA-F]{2}){16,256}$/ : /^[\w+=/-]{16,512}$/;
  if (typeof token !== 'string' || !pattern.test(token)) throw new BadRequestException('Invalid device push token');
  return { token: provider === 'apns' ? token.toLowerCase() : token };
}

function encoded(value: unknown, bytes: number) {
  return typeof value === 'string' && /^[\w-]+={0,2}$/.test(value) && Buffer.from(value, 'base64url').length === bytes;
}
