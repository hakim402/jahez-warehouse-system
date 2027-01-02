import { EXPENSE_PDF_LAYOUT_VERSION } from '../exports/expense-pdf-template';
import { loadOrderExpenseSnapshot } from '../exports/order-expense-snapshot';
import { lockExpenseRevision } from '../expenses/expense-lock';
import { approvedVoucher } from '../exports/approved-voucher';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, OnModuleInit, ServiceUnavailableException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import type { StorageDriver } from '../../platform/server-config';
import { StorageService } from '../../platform/storage.service';
import { normalizeSignInEmail } from '../auth/sign-in-email';
import { JobsService } from '../jobs/jobs.service';
import { type AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { DocumentEmailProvider, type DocumentEmailKind, type EmailOutcome, type EmailTransport } from './document-email.provider';

type Claim = { id: string; lease: string; send_key: string; recipient: string; kind: DocumentEmailKind;
  storage_provider: StorageDriver; object_key: string; file_name: string };
type OfficeDelivery = { status: string; reason: string | null; recipient: string | null;
  documentStatus: string; canRecover: boolean; transport: EmailTransport | null; kind: DocumentEmailKind };

@Injectable()
export class DocumentEmailService implements OnModuleInit {
  constructor(private readonly database: DatabaseService, private readonly jobs: JobsService,
    private readonly storage: StorageService, private readonly provider: DocumentEmailProvider) {}

  onModuleInit() {
    this.jobs.register('document.email', () => this.sweep());
    this.jobs.registerSchedule('document.email', '* * * * *', {});
  }

  async recordApproval(client: PoolClient, actor: AuthenticatedUser, warehouse: string, job: string, address: string | null | undefined) {
    await this.insert(client, actor, warehouse, job, address ?? null, 'receipt_voucher');
  }

  private async insert(client: PoolClient, actor: AuthenticatedUser, warehouse: string, job: string, recipient: string | null,
    kind: DocumentEmailKind) {
    const reason = !recipient ? 'missing_email' : !this.provider.supports(kind) ? 'sending_disabled' : null;
    const inserted = await client.query(
      `INSERT INTO document_email_deliveries(tenant_id,warehouse_id,document_job_id,recipient,status,reason)
       VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT (document_job_id) DO NOTHING RETURNING id`,
      [actor.tenantId, warehouse, job, recipient, reason ? 'held' : 'queued', reason],
    );
    return Boolean(inserted.rowCount);
  }

  async sweep() {
    const transport = this.provider.transport;
    if (!transport || !this.provider.available) return;
    for (let index = 0; index < 10; index += 1) {
      const { rows: [job] } = await this.database.query<Claim>('SELECT * FROM claim_document_email($1)', [transport]);
      if (!job) break;
      const outcome = await this.sendClaim(job, transport);
      await this.database.query('SELECT finish_document_email($1,$2,$3,$4,$5)', [
        job.id, job.lease, outcome.status, outcome.status === 'accepted' ? null : outcome.reason,
        outcome.status === 'accepted' ? outcome.id : null,
      ]);
    }
  }

  private async sendClaim(job: Claim, transport: EmailTransport): Promise<EmailOutcome> {
    let attachment: Buffer;
    try {
      const stream = await this.storage.providerFor(job.storage_provider).get(job.object_key);
      const chunks: Buffer[] = [];
      let size = 0;
      for await (const chunk of stream) {
        const bytes = Buffer.from(chunk);
        size += bytes.length;
        if (size > 20 * 1024 * 1024) return { status: 'failed', reason: 'document_invalid' };
        chunks.push(bytes);
      }
      attachment = Buffer.concat(chunks);
    } catch {
      return { status: 'queued', reason: 'document_unavailable' };
    }
    const valid = job.kind !== 'purchase_order' ? attachment.subarray(0, 5).toString() === '%PDF-' :
      attachment.subarray(0, 2).toString() === 'PK';
    if (!valid) return { status: 'failed', reason: 'document_invalid' };
    if (transport !== this.provider.transport || !this.provider.supports(job.kind)) {
      return { status: 'queued', reason: 'sending_disabled' };
    }
    try {
      return await this.provider.send(job.recipient, job.kind, job.file_name, attachment, job.send_key);
    } catch {
      return { status: transport === 'hostinger' ? 'uncertain' : 'queued', reason: 'provider_response_unknown' };
    }
  }

  async recordEvent(provider: string, status: 'delivered' | 'failed') {
    await this.database.query('SELECT record_document_email_event($1,$2)', [provider, status]);
  }

  receiptStatus(actor: AuthenticatedUser, warehouse: string, receipt: string) {
    return this.office(actor, warehouse, receipt, async client => {
      const voucher = await approvedVoucher(client, warehouse, receipt);
      return this.status(client, voucher.id);
    });
  }

  sendReceipt(actor: AuthenticatedUser, warehouse: string, receipt: string, value: unknown) {
    return this.office(actor, warehouse, receipt, async client => {
      const voucher = await approvedVoucher(client, warehouse, receipt);
      if (voucher.source !== 'customer_delivery') throw new ConflictException('Use the configured receipt email workflow');
      if (!voucher.email || voucher.email !== this.recipient(value)) throw new ConflictException('Use the email reviewed at approval');
      if (voucher.status !== 'completed') throw new ConflictException('Wait for the approved PDF');
      this.requireSending('receipt_voucher');
      if (await this.insert(client, actor, warehouse, voucher.id, voucher.email, 'receipt_voucher')) {
        await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, warehouseId: warehouse, entity: 'receipt',
          entityId: receipt, action: 'document_email.requested' });
      }
      return this.status(client, voucher.id);
    });
  }

  recoverReceipt(actor: AuthenticatedUser, warehouse: string, receipt: string, value: unknown) {
    const recipient = this.recipient(value);
    return this.office(actor, warehouse, receipt, async client => {
      this.requireSending('receipt_voucher');
      const voucher = await approvedVoucher(client, warehouse, receipt);
      if (voucher.source === 'customer_delivery' && recipient !== voucher.email) throw new ConflictException('Use the email reviewed at approval');
      const job = voucher.id;
      const updated = await client.query(
        `UPDATE document_email_deliveries SET status = 'queued', recipient = $2, reason = NULL,
           first_attempt_at = NULL, transport = NULL, lease = NULL, send_key = gen_random_uuid(), due_at = now(), updated_at = now()
         WHERE document_job_id = $1 AND status IN ('held','failed') AND provider_id IS NULL
           AND (first_attempt_at IS NULL OR reason = 'provider_rejected') RETURNING id`, [job, recipient],
      );
      if (!updated.rowCount) throw new ConflictException('This email cannot be retried');
      await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, entity: 'receipt',
        entityId: receipt, action: 'document_email.requeued' });
      return this.status(client, job);
    });
  }

  orderStatus(actor: AuthenticatedUser, warehouse: string, order: string, job: string) {
    return this.office(actor, warehouse, order, async client => {
      await this.orderDocument(client, warehouse, order, job);
      return this.status(client, job);
    });
  }

  sendOrder(actor: AuthenticatedUser, warehouse: string, order: string, job: string, value: unknown) {
    return this.sendDocument(actor,warehouse,order,job,value,'order');
  }

  expenseStatus(actor: AuthenticatedUser, warehouse: string, expense: string, job: string) {
    return this.office(actor,warehouse,expense,async client => {
      await this.expenseDocument(client,warehouse,expense,job);
      return this.status(client,job);
    });
  }

  sendExpense(actor: AuthenticatedUser, warehouse: string, expense: string, job: string, value: unknown) {
    return this.sendDocument(actor,warehouse,expense,job,value,'expense');
  }

  orderExpenseStatus(actor: AuthenticatedUser, warehouse: string, order: string, job: string) {
    return this.office(actor,warehouse,order,async client => {
      await this.orderExpenseDocument(client,warehouse,order,job);
      return this.status(client,job);
    });
  }

  sendOrderExpenses(actor: AuthenticatedUser, warehouse: string, order: string, job: string, recipient: unknown) {
    return this.sendDocument(actor,warehouse,order,job,recipient,'order_expenses');
  }

  private async orderExpenseDocument(client: PoolClient, warehouse: string, order: string, job: string) {
    if (!isUuid(job)) throw new BadRequestException('Invalid expense document');
    const { rows: [document] } = await client.query(`SELECT j.status,j.kind,j.expense_snapshot,j.expense_pdf_layout_version,c.email FROM export_jobs j
      JOIN orders o ON o.id=$2 AND o.warehouse_id=j.warehouse_id AND o.tenant_id=j.tenant_id
      LEFT JOIN parties c ON c.id=o.customer_id AND c.tenant_id=o.tenant_id
      WHERE j.id=$3 AND j.warehouse_id=$1 AND j.kind='order_expenses_pdf' AND j.filters->>'orderId'=o.id::text`, [warehouse,order,job]);
    if (!document) throw new NotFoundException('Order expense document not found');
    if (document.expense_pdf_layout_version !== EXPENSE_PDF_LAYOUT_VERSION) throw new ConflictException('Expense PDF layout changed. Prepare a new invoice PDF.');
    await loadOrderExpenseSnapshot(client,warehouse,order,document.expense_snapshot);
    return document;
  }

  private sendDocument(actor: AuthenticatedUser, warehouse: string, record: string, job: string, value: unknown, entity: 'order' | 'expense' | 'order_expenses') {
    const recipient = this.recipient(value);
    return this.office(actor, warehouse, record, async client => {
      const document = entity === 'order' ? await this.orderDocument(client,warehouse,record,job) : entity === 'order_expenses' ? await this.orderExpenseDocument(client,warehouse,record,job) : await this.expenseDocument(client,warehouse,record,job);
      this.requireSending(document.kind);
      if (document.status !== 'completed') throw new ConflictException('Document is not ready');
      const contactEmail = normalizeSignInEmail(document.email);
      if ((document.kind === 'purchase_order' || contactEmail) && recipient !== contactEmail) {
        throw new ConflictException('Use the current document contact email');
      }
      const before = await this.status(client, job);
      if (before.status === 'not_requested' && await this.insert(client, actor, warehouse, job, recipient, document.kind)) {
        await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, entity,
          entityId: record, action: 'document_email.requested' });
      }
      if (document.kind !== 'purchase_order' && before.canRecover && before.recipient === recipient) {
        const recovered = await client.query(
          `UPDATE document_email_deliveries SET status = 'queued', reason = NULL,
             first_attempt_at = NULL, transport = NULL, lease = NULL, send_key = gen_random_uuid(), due_at = now(), updated_at = now()
           WHERE document_job_id = $1 AND recipient = $2 AND status IN ('held','failed') AND provider_id IS NULL
             AND (first_attempt_at IS NULL OR reason = 'provider_rejected') RETURNING id`, [job, recipient],
        );
        if (recovered.rowCount) await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, entity,
          entityId: record, action: 'document_email.requeued' });
      }
      const delivery = await this.status(client, job);
      if (delivery.recipient !== recipient) {
        throw new ConflictException('This document already has a delivery recipient');
      }
      return delivery;
    });
  }

  private async status(client: PoolClient, job: string) {
    const { rows: [value] } = await client.query<OfficeDelivery>(
      `SELECT COALESCE(d.status, 'not_requested') AS status, d.reason, d.recipient, d.transport, j.kind, j.status AS "documentStatus",
         COALESCE(d.status IN ('held','failed') AND d.provider_id IS NULL
           AND (d.first_attempt_at IS NULL OR d.reason = 'provider_rejected'), false) AS "canRecover"
       FROM export_jobs j LEFT JOIN document_email_deliveries d ON d.document_job_id = j.id WHERE j.id = $1`, [job],
    );
    if (!value) throw new NotFoundException('Document not found');
    const { kind, ...status } = value;
    return { ...status, sendingEnabled: this.provider.supports(kind) };
  }

  private async orderDocument(client: PoolClient, warehouse: string, order: string, job: string) {
    if (!isUuid(job)) throw new BadRequestException('Invalid workbook');
    const { rows: [document] } = await client.query<{ status: string; email: string | null; kind: 'purchase_order' | 'purchase_order_pdf' }>(
      `SELECT j.status, j.kind, p.email FROM export_jobs j JOIN orders o ON o.id = $2 AND o.warehouse_id = j.warehouse_id
       JOIN parties p ON p.id = CASE WHEN j.kind = 'purchase_order_pdf' THEN o.customer_id ELSE o.supplier_id END
         AND p.tenant_id = j.tenant_id
       WHERE j.id = $3 AND j.warehouse_id = $1 AND j.kind IN ('purchase_order','purchase_order_pdf')
         AND j.filters->>'orderId' = o.id::text AND o.status IN ('ready','partly_received','received')`,
      [warehouse, order, job],
    );
    if (!document) throw new NotFoundException('Purchase order workbook not found');
    return document;
  }

  private async expenseDocument(client: PoolClient, warehouse: string, expense: string, job: string) {
    await lockExpenseRevision(client, expense, 'read');
    if (!isUuid(job)) throw new BadRequestException('Invalid document');
    const { rows: [document] } = await client.query<{ status: string; email: string | null; kind: 'expense_pdf' }>(
      `SELECT j.status,j.kind,c.email FROM export_jobs j
       JOIN expenses e ON e.id=$2 AND e.warehouse_id=j.warehouse_id AND e.tenant_id=j.tenant_id
       LEFT JOIN orders o ON o.id=e.order_id AND o.tenant_id=e.tenant_id
       LEFT JOIN parties c ON c.id=COALESCE(e.customer_id,o.customer_id) AND c.tenant_id=e.tenant_id
       WHERE j.id=$3 AND j.warehouse_id=$1 AND j.kind='expense_pdf' AND j.filters->>'expenseId'=e.id::text
         AND e.deleted_at IS NULL AND e.version=j.expense_version AND j.expense_pdf_layout_version=${EXPENSE_PDF_LAYOUT_VERSION}`,
      [warehouse,expense,job]);
    if (!document) throw new NotFoundException('Expense document not found');
    return document;
  }

  private office<T>(actor: AuthenticatedUser, warehouse: string, record: string, run: (client: PoolClient) => Promise<T>) {
    if (!isOfficeRole(actor.role)) throw new ForbiddenException('Office access required');
    if (!isUuid(warehouse) || !isUuid(record)) throw new BadRequestException('Invalid document scope');
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const { rows } = await client.query<{ allowed: boolean }>(
        "SELECT app_has_warehouse_access($1) AND app_current_user_role() IN ('owner','trader') AS allowed", [warehouse],
      );
      if (!rows[0]?.allowed) throw new ForbiddenException('Warehouse access required');
      return run(client);
    });
  }

  private recipient(value: unknown) {
    const email = normalizeSignInEmail(value);
    if (!email) throw new BadRequestException('Enter a valid recipient email');
    return email;
  }

  private requireSending(kind: DocumentEmailKind) {
    if (!this.provider.supports(kind)) throw new ServiceUnavailableException('Document email is disabled');
  }
}
