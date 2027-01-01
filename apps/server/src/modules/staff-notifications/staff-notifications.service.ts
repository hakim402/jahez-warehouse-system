import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, OnModuleInit } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { DatabaseError, PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { JobsService } from '../jobs/jobs.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { allowedWebEndpoint, PushProvider, PushTarget, StaffPushProviders } from './staff-push.providers';

const queue = 'staff.notifications';
const inboxFields = `id, order_id AS "orderId", review_id AS "reviewId", file_id AS "fileId", dispatch_id AS "dispatchId", warehouse_id AS "warehouseId", issue_id AS "issueId",
  revision, kind, created_at AS "createdAt", opened_at AS "openedAt", subject, message, sender_name AS "senderName"`;
const attentionCategory = `CASE WHEN kind = 'dispatch' THEN 'dispatch' WHEN kind = 'worker_document' THEN 'imports'
  WHEN review_id IS NOT NULL AND recipient_role IN ('owner','trader') THEN 'receiving' END`;

interface Notice {
  id: string;
  tenant_id: string;
  warehouse_id: string;
  recipient_id: string;
  recipient_role: AuthenticatedUser['role'];
}

interface Delivery {
  audible: boolean;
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

  async receivingOrder(client: PoolClient, orderId: string) {
    const notices = await client.query<Notice>('SELECT * FROM staff_receiving_order($1)', [orderId]);
    await this.queueNotices(client, notices.rows);
  }

  async workerDocument(client: PoolClient, fileId: string) {
    const notices = await client.query<Notice>('SELECT * FROM staff_worker_document($1)', [fileId]);
    await this.queueNotices(client, notices.rows);
  }

  async workerDispatch(client: PoolClient, dispatchId: string) {
    const notices = await client.query<Notice>('SELECT * FROM staff_worker_dispatch($1)', [dispatchId]);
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
    const targets = await this.database.query<Delivery>('SELECT *, staff_push_audible($1) AS audible FROM staff_push_targets($1)', [notificationId]);
    let retry = false;
    for (const { generation } of targets.rows) {
      const current = await this.database.query<Delivery>('SELECT *, staff_push_audible($1) AS audible FROM staff_push_targets($1, $2)', [notificationId, generation]);
      const target = current.rows[0];
      if (!target) continue;
      try {
        const outcome = await this.providers.send(target.provider, target.target, notificationId, target.audible);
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
    const { after, limit } = page(query);
    const includeMessages = query.includeMessages === '1';
    const unreadOnly = query.unread === '1';
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const result = await client.query(
        `SELECT ${inboxFields} FROM staff_notifications n
         WHERE n.dismissed_at IS NULL AND ($3::boolean OR n.kind <> 'message')
           AND (NOT $4::boolean OR n.opened_at IS NULL)
           AND ($1::uuid IS NULL OR (n.created_at, n.id) < (
           SELECT c.created_at, c.id FROM staff_notifications c WHERE c.id = $1
         ))
         ORDER BY n.created_at DESC, n.id DESC LIMIT $2`, [after, limit + 1, includeMessages, unreadOnly],
      );
      const listed = pageResult(result.rows, limit);
      if (!includeMessages || after) return listed;
      const { rows: [{ through }] } = await client.query<{ through: string }>('SELECT statement_timestamp()::text AS through');
      const unread = await client.query<{ warehouseId: string; category: string | null; count: number }>(
        `SELECT warehouse_id AS "warehouseId", ${attentionCategory} AS category, count(*)::int FROM staff_notifications
         WHERE opened_at IS NULL AND dismissed_at IS NULL AND created_at <= $1::timestamptz GROUP BY 1, 2`, [through],
      );
      return { ...listed, unreadCount: unread.rows.reduce((sum, row) => sum + row.count, 0),
        attention: unread.rows.filter(row => row.category !== null), attentionThrough: through };
    });
  }

  item(user: AuthenticatedUser, value: string, open: boolean, includeMessages: boolean) {
    const id = uuid(value, 'notificationId');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const condition = "WHERE id = $1 AND dismissed_at IS NULL AND ($2::boolean OR kind <> 'message')";
      const result = await client.query(open
        ? `UPDATE staff_notifications SET opened_at = COALESCE(opened_at, clock_timestamp()) ${condition} RETURNING ${inboxFields}`
        : `SELECT ${inboxFields} FROM staff_notifications ${condition}`, [id, includeMessages]);
      if (!result.rowCount) throw new NotFoundException('Notification not found');
      return result.rows[0];
    });
  }

  readAll(user: AuthenticatedUser) {
    requireOffice(user);
    return this.database.withTenant(user.tenantId, user.id, async client => {
      await client.query('UPDATE staff_notifications SET opened_at = statement_timestamp() WHERE opened_at IS NULL AND dismissed_at IS NULL');
    });
  }

  readAttention(user: AuthenticatedUser, body: Record<string, unknown>) {
    requireOffice(user);
    const warehouse = uuid(body.warehouseId, 'warehouseId');
    const { category, through } = body;
    if (category !== 'receiving' && category !== 'dispatch' && category !== 'imports') {
      throw new BadRequestException('Invalid attention category');
    }
    if (typeof through !== 'string' || through.length > 40 || !Number.isFinite(Date.parse(through))) {
      throw new BadRequestException('Invalid attention snapshot');
    }
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows: [{ allowed }] } = await client.query<{ allowed: boolean }>(
        `SELECT app_has_warehouse_access($1) AND app_current_user_role() IN ('owner','trader') AS allowed`, [warehouse],
      );
      if (!allowed) throw new ForbiddenException('Warehouse access required');
      await client.query(`UPDATE staff_notifications SET opened_at = statement_timestamp()
         WHERE warehouse_id = $1 AND opened_at IS NULL AND dismissed_at IS NULL
           AND (${attentionCategory}) = $2 AND created_at <= LEAST($3::timestamptz, statement_timestamp())`,
      [warehouse, category, through]);
    });
  }

  dismiss(user: AuthenticatedUser, value: string) {
    if (user.role !== 'owner') throw new ForbiddenException('Owner access required');
    const id = uuid(value, 'notificationId');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows } = await client.query<{ dismissed: boolean }>('SELECT staff_dismiss_notice($1) AS dismissed', [id]);
      if (!rows[0].dismissed) throw new NotFoundException('Notification not found');
      await recordAudit(client, { tenantId: user.tenantId, userId: user.id, entity: 'staff_notification',
        entityId: id, action: 'staff.notification.dismissed' });
    });
  }

  async recipients(user: AuthenticatedUser, warehouse: string) {
    requireOffice(user);
    const warehouseId = uuid(warehouse, 'warehouseId');
    if (!await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId)) {
      throw new ForbiddenException('Warehouse access required');
    }
    return this.database.withTenant(user.tenantId, user.id, async client => ({
      items: (await client.query('SELECT * FROM staff_message_recipients($1)', [warehouseId])).rows,
    }));
  }

  async sendMessage(user: AuthenticatedUser, body: Record<string, unknown>) {
    requireOffice(user);
    const warehouseId = uuid(body.warehouseId, 'warehouseId');
    const recipientId = uuid(body.recipientId, 'recipientId');
    const operationId = uuid(body.clientOperationId, 'clientOperationId');
    const subject = messageText(body.subject, 'subject', 100);
    const message = messageText(body.message, 'message', 500);
    try {
      return await this.database.withTenant(user.tenantId, user.id, async client => {
        const { rows: [notice] } = await client.query<Notice & { inserted: boolean }>(
          'SELECT * FROM staff_send_message($1, $2, $3, $4, $5)', [warehouseId, recipientId, operationId, subject, message],
        );
        if (!notice) throw new ForbiddenException('Recipient is unavailable in this warehouse');
        if (notice.inserted) {
          const { inserted: _inserted, ...signal } = notice;
          await this.queueNotices(client, [signal]);
          await recordAudit(client, { tenantId: user.tenantId, userId: user.id, warehouseId,
            entity: 'staff_notification', entityId: notice.id, action: 'staff.notification.sent' });
        }
        return { id: notice.id };
      });
    } catch (error) {
      if (error instanceof DatabaseError && error.code === '23505') throw new ConflictException('Notification operation already used');
      throw error;
    }
  }

  sent(user: AuthenticatedUser, query: Record<string, unknown>) {
    requireOffice(user);
    const { after, limit } = page(query);
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows } = await client.query(
        `SELECT id, warehouse_id AS "warehouseId", recipient_name AS "recipientName", subject, message, created_at AS "createdAt"
         FROM staff_sent_messages($1, $2)`, [after, limit + 1],
      );
      return pageResult(rows, limit);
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

function requireOffice(user: AuthenticatedUser) {
  if (!isOfficeRole(user.role)) throw new ForbiddenException('Office access required');
}

function page(query: Record<string, unknown>) {
  return { after: query.after === undefined ? null : uuid(query.after, 'after'),
    limit: query.limit === undefined ? 30 : integer(query.limit, 'limit', 100, true) };
}

function pageResult<T extends { id: string }>(rows: T[], limit: number) {
  const items = rows.slice(0, limit);
  return { items, nextCursor: rows.length > limit ? items.at(-1)!.id : null };
}

function messageText(value: unknown, label: string, maxLength: number) {
  const text = typeof value === 'string' ? value.trim() : '';
  if (!text || text.length > maxLength || text.includes('\0')) {
    throw new BadRequestException(`${label} must be 1 to ${maxLength} characters`);
  }
  return text;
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
  if (input && 'sound' in input && typeof (input as { sound?: unknown }).sound !== 'boolean') throw new BadRequestException('Invalid sound preference');
  return { token: provider === 'apns' ? token.toLowerCase() : token, sound: (input as { sound?: boolean }).sound !== false };
}

function encoded(value: unknown, bytes: number) {
  return typeof value === 'string' && /^[\w-]+={0,2}$/.test(value) && Buffer.from(value, 'base64url').length === bytes;
}
