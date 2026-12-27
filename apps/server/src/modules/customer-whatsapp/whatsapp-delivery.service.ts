import { approvedVoucher } from '../exports/approved-voucher';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, OnModuleInit } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import type { StorageDriver } from '../../platform/server-config';
import { StorageService } from '../../platform/storage.service';
import { JobsService } from '../jobs/jobs.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { Outcome, WhatsAppProvider } from './whatsapp-provider';

const QUEUE = 'receipt.whatsapp';
const e164 = /^\+[1-9]\d{6,14}$/;
const maxPdf = 20 * 1024 * 1024;
export type ProviderEvent = {
  sender: string; attemptId: string | null; messageId: string; status: string; time: number; code: number | null;
};

@Injectable()
export class WhatsAppDeliveryService implements OnModuleInit {
  constructor(
    private readonly database: DatabaseService,
    private readonly storage: StorageService,
    private readonly jobs: JobsService,
    private readonly provider: WhatsAppProvider,
  ) {}

  onModuleInit() {
    this.jobs.register(QUEUE, () => this.sweep(), { workOptions: { pollingIntervalSeconds: 1 } });
    this.jobs.registerSchedule(QUEUE, '* * * * *', { sweep: true });
  }

  async recordApproval(client: PoolClient, actor: AuthenticatedUser, warehouse: string, receipt: string, voucher: string, number: string) {
    const consent = await this.consentState(client, actor.tenantId, warehouse, number);
    const reason = consent !== 'opted_in' ? consent : this.provider.sender() ? null : 'sending_disabled';
    await client.query(
      `INSERT INTO receipt_whatsapp_deliveries (receipt_id,tenant_id,warehouse_id,voucher_job_id,status,reason)
       VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT (receipt_id) DO NOTHING`,
      [receipt, actor.tenantId, warehouse, voucher, reason ? 'held' : 'queued', reason],
    );
  }

  async sweep() {
    if (!this.provider.sender()) return;
    const due = await this.database.query<{ receipt_id: string }>('SELECT wa_due() AS receipt_id');
    for (const row of due.rows) await this.process(row.receipt_id);
  }

  async process(receipt: string) {
    const sender = this.provider.sender();
    if (!sender) return;
    const claim = await this.database.query<{
      attempt_id: string; storage_provider: StorageDriver; object_key: string; file_name: string;
    }>('SELECT * FROM wa_claim($1,$2,$3)', [receipt, sender.provider, sender.senderId]);
    const job = claim.rows[0];
    if (!job) return;
    let upload: Awaited<ReturnType<WhatsAppProvider['upload']>>;
    try {
      const stream = await this.storage.providerFor(job.storage_provider).get(job.object_key);
      const parts: Buffer[] = [];
      let size = 0;
      for await (const chunk of stream) {
        const bytes = Buffer.from(chunk);
        size += bytes.length;
        if (size > maxPdf) {
          await this.finish(this.database, receipt, job.attempt_id, { status: 'failed' }, 'voucher_too_large');
          return;
        }
        parts.push(bytes);
      }
      const pdf = Buffer.concat(parts);
      if (pdf.subarray(0, 5).toString() !== '%PDF-') {
        await this.finish(this.database, receipt, job.attempt_id, { status: 'failed' }, 'voucher_invalid');
        return;
      }
      upload = await this.provider.upload(pdf, job.file_name);
    } catch {
      await this.finish(this.database, receipt, job.attempt_id, { status: 'retry' }, 'voucher_or_media_unavailable');
      return;
    }
    if (!('mediaId' in upload)) {
      await this.finish(this.database, receipt, job.attempt_id, upload, 'media_upload_failed');
      return;
    }
    const boundary = await this.database.query<{ started: boolean }>(
      'SELECT wa_begin_send($1,$2) AS started', [receipt, job.attempt_id],
    );
    if (!boundary.rows[0].started) return;
    await this.database.runTransaction(async client => {
      // Consent and withdrawal use the same transaction lock as the final send.
      const { rows: [target] } = await client.query<{ number: string; reference: string; hold: string | null }>(
        'SELECT * FROM wa_send_target($1,$2)', [receipt, job.attempt_id],
      );
      if (!target) return;
      if (target.hold || !this.provider.sender()) {
        await client.query('SELECT wa_finish($1,$2,$3,$4,NULL,NULL,0)',
          [receipt, job.attempt_id, 'held', target.hold ?? 'sending_disabled']);
        return;
      }
      const outcome = await this.provider.send({
        number: target.number, reference: target.reference, attemptId: job.attempt_id,
        mediaId: upload.mediaId, fileName: job.file_name,
      }).catch(() => ({ status: 'uncertain' } as const));
      await this.finish(client, receipt, job.attempt_id, outcome);
    });
  }

  private async finish(client: { query(sql: string, params?: unknown[]): Promise<unknown> },
    receipt: string, attempt: string, result: Outcome, reason?: string,
  ) {
    if (result.status === 'accepted') {
      await client.query('SELECT wa_finish($1,$2,$3,NULL,$4,NULL,0)', [receipt, attempt, result.status, result.messageId]);
    } else {
      await client.query('SELECT wa_finish($1,$2,$3,$4,NULL,$5,$6)', [
        receipt, attempt, result.status, reason ?? (result.status === 'uncertain' ? 'send_ambiguous' : 'provider_rejected'),
        result.code ?? null, result.status === 'retry' ? Math.max(30, result.delay ?? 60) : 0,
      ]);
    }
  }

  async callback(events: ProviderEvent[]) {
    // Each callback has its own lock scope so concurrent webhook batches cannot deadlock.
    for (const e of events) {
      await this.database.query('SELECT wa_callback($1,$2,$3,$4,$5,$6,$7)',
        ['meta', e.sender, e.attemptId, e.messageId, e.status, e.time, e.code]);
    }
  }

  async status(actor: AuthenticatedUser, warehouse: string, receipt: string) {
    this.requireOffice(actor, warehouse, receipt);
    return this.database.withTenant(actor.tenantId, actor.id, client => this.details(client, warehouse, receipt));
  }

  async manualShare(actor: AuthenticatedUser, warehouse: string, receipt: string, confirmation?: { recipient?: unknown; confirmed?: unknown }) {
    this.requireOffice(actor, warehouse, receipt);
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const voucher = await approvedVoucher(client, warehouse, receipt);
      if (voucher.source !== 'customer_delivery') throw new ConflictException('Manual sharing requires a customer delivery');
      if (confirmation) {
        if (confirmation.confirmed !== true) throw new BadRequestException('Confirm that you shared the PDF');
        if (voucher.status !== 'completed' || !voucher.number || confirmation.recipient !== voucher.number) {
          throw new ConflictException('Share the completed voucher with its reviewed WhatsApp recipient');
        }
        const saved = await client.query(
          'INSERT INTO receipt_manual_shares(document_job_id,confirmed_by) VALUES ($1,$2) ON CONFLICT DO NOTHING',
          [voucher.id, actor.id],
        );
        if (saved.rowCount) await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, warehouseId: warehouse,
          entity: 'receipt', entityId: receipt, action: 'receipt.whatsapp.manual_confirmation', after: { documentJobId: voucher.id } });
      }
      const { rows: [share] } = await client.query(
        'SELECT confirmed_at AS "confirmedAt", confirmed_by AS "confirmedBy" FROM receipt_manual_shares WHERE document_job_id = $1',
        [voucher.id],
      );
      return { status: share ? 'staff_confirmed' : 'not_confirmed', documentJobId: voucher.id, documentStatus: voucher.status,
        recipient: voucher.number, confirmedAt: share?.confirmedAt ?? null, confirmedBy: share?.confirmedBy ?? null };
    });
  }

  async lookupConsent(actor: AuthenticatedUser, warehouse: string, review: string, number: unknown) {
    this.requireOffice(actor, warehouse, review);
    if (typeof number !== 'string' || !e164.test(number)) throw new BadRequestException('Provide an E.164 number');
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      await this.checkConsentNumber(client, warehouse, review, number);
      return { consent: await this.consentState(client, actor.tenantId, warehouse, number) };
    });
  }

  async consent(actor: AuthenticatedUser, warehouse: string, review: string, input: Record<string, unknown>) {
    this.requireOffice(actor, warehouse, review);
    const { number, optedIn, evidenceRef } = input;
    if (typeof number !== 'string' || !e164.test(number) || typeof optedIn !== 'boolean' || !reference(evidenceRef)) {
      throw new BadRequestException('Provide an E.164 number, optedIn boolean, and consent evidence reference');
    }
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      await this.checkConsentNumber(client, warehouse, review, number);
      const { rows: [{ key }] } = await client.query<{ key: string }>('SELECT wa_recipient_key($1) AS key', [number]);
      await client.query('SELECT pg_advisory_xact_lock(hashtextextended($1,0))', [actor.tenantId + key]);
      await client.query(
        `INSERT INTO receipt_whatsapp_consent (tenant_id,warehouse_id,review_id,recipient_key,opted_in,evidence_ref,recorded_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7)
         ON CONFLICT DO NOTHING`,
        [actor.tenantId, warehouse, review, key, optedIn, evidenceRef, actor.id],
      );
      return { consent: await this.consentState(client, actor.tenantId, warehouse, number) };
    });
  }

  async recover(actor: AuthenticatedUser, warehouse: string, receipt: string, input: Record<string, unknown>) {
    this.requireOffice(actor, warehouse, receipt);
    const { action, evidenceRef } = input;
    if (action !== 'retry' && action !== 'reconcile_not_accepted') throw new BadRequestException('Unknown recovery action');
    if (action === 'reconcile_not_accepted') {
      if (actor.role !== 'owner') throw new ForbiddenException('Reconciliation requires an owner');
      if (!reference(evidenceRef)) throw new BadRequestException('Provide the provider confirmation reference');
    }
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const before = await this.details(client, warehouse, receipt);
      if (action === 'retry') {
        if (!this.provider.sender()) throw new ConflictException('WhatsApp sending is disabled');
        if (before.consent !== 'opted_in') throw new ConflictException('Current consent is required');
        if (before.voucherStatus !== 'completed') throw new ConflictException('The receipt voucher must be completed');
      }
      const { rows: [result] } = await client.query<{ changed: boolean }>(
        'SELECT wa_office_recover($1,$2,$3) AS changed', [receipt, warehouse, action],
      );
      if (!result.changed) throw new ConflictException('This delivery cannot be recovered from its current status');
      await recordAudit(client, {
        tenantId: actor.tenantId, userId: actor.id, warehouseId: warehouse, entity: 'receipt',
        entityId: receipt, action: `whatsapp.${action}`,
        after: action === 'reconcile_not_accepted' ? { evidenceRef } : null,
      });
      return this.details(client, warehouse, receipt);
    });
  }

  private async details(client: PoolClient, warehouse: string, receipt: string) {
    const { rows: [row] } = await client.query<{
      receiptId: string; status: string; reason: string | null; updatedAt: Date;
      voucherJobId: string; voucherStatus: string; consent: string;
    }>(
      `SELECT d.receipt_id AS "receiptId",d.status,d.reason,d.updated_at AS "updatedAt",
        v.id AS "voucherJobId",v.status AS "voucherStatus",
        wa_office_consent(d.tenant_id,d.warehouse_id,a.snapshot->>'whatsAppNumber') AS consent
       FROM receipt_whatsapp_deliveries d JOIN export_jobs v ON v.id = d.voucher_job_id
       JOIN receipt_approvals a ON a.receipt_id = d.receipt_id
       WHERE d.receipt_id = $1 AND d.warehouse_id = $2`, [receipt, warehouse],
    );
    if (!row) throw new NotFoundException('Receipt delivery intent not found');
    const attempts = await client.query(
      `SELECT id,state,message_id AS "providerMessageId",error_code AS "errorCode",
       created_at AS "createdAt",updated_at AS "updatedAt" FROM receipt_whatsapp_attempts
       WHERE receipt_id = $1 ORDER BY created_at DESC LIMIT 50`, [receipt],
    );
    const hold = row.status === 'held' ? row.reason : row.status === 'queued' && row.consent !== 'opted_in' ? row.consent : null;
    return { ...row, hold, sendingEnabled: Boolean(this.provider.sender()), attempts: attempts.rows };
  }

  private async checkConsentNumber(client: PoolClient, warehouse: string, review: string, number: string) {
    const { rows: [row] } = await client.query<{ number: string | null }>(
      `SELECT a.snapshot->>'whatsAppNumber' AS number FROM receipt_reviews r
       LEFT JOIN receipt_approvals a ON a.review_id = r.id WHERE r.id = $1 AND r.warehouse_id = $2`, [review, warehouse],
    );
    if (!row) throw new NotFoundException('Receipt review not found');
    if (row.number && row.number !== number) throw new ConflictException('The number differs from the approved snapshot');
  }

  private async consentState(client: PoolClient, tenant: string, warehouse: string, number: string) {
    const { rows: [row] } = await client.query<{ status: string }>(
      'SELECT wa_office_consent($1,$2,$3) AS status', [tenant, warehouse, number],
    );
    return row.status ?? 'consent_missing';
  }

  private requireOffice(actor: AuthenticatedUser, warehouse: string, id: string) {
    if (!isOfficeRole(actor.role)) throw new ForbiddenException('Office access required');
    if (!isUuid(warehouse) || !isUuid(id)) throw new BadRequestException('Invalid warehouse or record identifier');
  }
}

function reference(value: unknown): value is string {
  return typeof value === 'string' && /^[a-zA-Z0-9_.:/-]{1,120}$/.test(value) && !/^\+?[\d-]{7,}$/.test(value);
}
