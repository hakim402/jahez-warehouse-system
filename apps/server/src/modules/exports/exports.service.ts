import { EXPENSE_PDF_LAYOUT_VERSION } from './expense-pdf-template';
import { loadOrderExpenseSnapshot } from './order-expense-snapshot';
import { lockExpenseRevision } from '../expenses/expense-lock';
import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { Readable } from 'node:stream';
import { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { recordAudit } from '../../platform/audit';
import { StorageService } from '../../platform/storage.service';
import { JobsService } from '../jobs/jobs.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { loadReceiptSnapshot } from '../receiving/receipt-approval-store';
import { requireCustomerDeliverySnapshot } from './reports/customer-delivery-workbook';
import { parseFilters } from './reports/filters';
import { isReportKind } from './reports/registry';

export const EXPORT_QUEUE = 'export.excel';
type ReceiptDocumentKind = 'receipt_voucher' | 'approved_receipt' | 'customer_delivery_excel';
const XLSX_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

@Injectable()
export class ExportsService {
  constructor(
    private readonly database: DatabaseService,
    private readonly storage: StorageService,
    private readonly tenancy: TenancyService,
    private readonly jobs: JobsService,
  ) {}

  async createExport(user: AuthenticatedUser, input: Record<string, unknown>) {
    this.requireOffice(user);
    const kind = input.kind;
    if (kind !== 'receipt_voucher' && !isReportKind(kind)) throw new BadRequestException('Unknown report kind');
    const warehouseId = requireUuid(input.warehouseId, 'Warehouse id');
    const filters = parseFilters(input.filters);
    if (kind !== 'bulk_customer_deliveries' && filters.status) {
      throw new BadRequestException('Review status applies only to bulk customer deliveries');
    }
    if (kind === 'bulk_customer_deliveries' && (filters.orderId || filters.supplierId)) {
      throw new BadRequestException('Customer deliveries support customer, review status and arrival dates');
    }
    const receiptDocument = kind === 'receipt_voucher' || kind === 'approved_receipt' || kind === 'customer_delivery_excel';
    if (receiptDocument && (!filters.receiptId || Object.keys(filters).length !== 1)) {
      throw new BadRequestException('Receipt documents require filters.receiptId only');
    }
    if (!receiptDocument && filters.receiptId) throw new BadRequestException('This export does not use filters.receiptId');
    if ((kind === 'purchase_order' || kind === 'purchase_order_pdf') && !filters.orderId) {
      throw new BadRequestException('Purchase Order requires filters.orderId');
    }
    if ((kind === 'purchase_order_pdf' || kind === 'order_expenses_pdf') && (!filters.orderId || Object.keys(filters).length !== 1)) {
      throw new BadRequestException('Purchase order PDF requires filters.orderId only');
    }
    if (kind === 'expense_pdf' && (!filters.expenseId || Object.keys(filters).length !== 1)) {
      throw new BadRequestException('Expense PDF requires filters.expenseId only');
    }
    if (kind !== 'expense_pdf' && filters.expenseId) throw new BadRequestException('This export does not use expenseId');
    const membership = await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId);
    if (!membership) throw new ForbiddenException('Warehouse access denied');

    if (receiptDocument) {
      return this.database.withTenant(user.tenantId, user.id, async client => {
        const snapshot = await loadReceiptSnapshot(client, warehouseId, filters.receiptId!);
        if (kind === 'customer_delivery_excel') requireCustomerDeliverySnapshot(snapshot);
        return this.queueReceiptDocument(client, user, warehouseId, filters.receiptId!, kind);
      });
    }

    let reused = false;
    const job = await this.database.withTenant(user.tenantId, user.id, async (client) => {
      let expenseVersion: number | null = null;
      let snapshot: unknown = null;
      if (kind === 'order_expenses_pdf') {
        await client.query("SELECT pg_advisory_xact_lock(hashtextextended($1,0))", ['jahez.order-expenses.prepare:' + filters.orderId]);
        snapshot = (await loadOrderExpenseSnapshot(client, warehouseId, filters.orderId!)).expenses;
        const { rows: [existing] } = await client.query(`SELECT * FROM export_jobs WHERE warehouse_id=$1 AND kind='order_expenses_pdf'
          AND filters->>'orderId'=$2 AND expense_snapshot=$3::jsonb AND expense_pdf_layout_version=${EXPENSE_PDF_LAYOUT_VERSION} AND status IN ('queued','processing','completed')
          ORDER BY created_at DESC,id DESC LIMIT 1`, [warehouseId,filters.orderId,JSON.stringify(snapshot)]);
        if (existing) { reused = true; return toExport(existing); }
      }
      if (kind === 'purchase_order' || kind === 'purchase_order_pdf') {
        const order = await client.query('SELECT 1 FROM orders WHERE id = $1 AND warehouse_id = $2', [filters.orderId, warehouseId]);
        if (!order.rowCount) throw new NotFoundException('Purchase order not found');
      }
      if (kind === 'expense_pdf') {
        await lockExpenseRevision(client, filters.expenseId!, 'read');
        const expense = await client.query('SELECT version FROM expenses WHERE id=$1 AND warehouse_id=$2 AND deleted_at IS NULL', [filters.expenseId,warehouseId]);
        if (!expense.rowCount) throw new NotFoundException('Expense not found in this warehouse');
        expenseVersion = expense.rows[0].version;
      }
      const inserted = await client.query(
        `INSERT INTO export_jobs (tenant_id, warehouse_id, kind, filters, requested_by, created_by, expense_version, expense_pdf_layout_version, expense_snapshot)
         VALUES ($1, $2, $3, $4, $5, $5, $6, $7, $8) RETURNING *`,
        [user.tenantId, warehouseId, kind, JSON.stringify(filters), user.id, expenseVersion, kind === 'expense_pdf' || kind === 'order_expenses_pdf' ? EXPENSE_PDF_LAYOUT_VERSION : null, JSON.stringify(snapshot)],
      );
      const row = toExport(inserted.rows[0]);
      await recordAudit(client, {
        tenantId: user.tenantId, userId: user.id, warehouseId, entity: 'export',
        entityId: row.id, action: 'export.created', after: { kind, filters },
      });
      return row;
    });

    if (reused) return job;
    // Enqueue after commit so the worker only ever sees a persisted job row.
    try {
      await this.jobs.send(EXPORT_QUEUE, { exportJobId: job.id, tenantId: user.tenantId, requestedBy: user.id }, job.id);
    } catch (error) {
      await this.markUnsendable(user, job.id);
      throw new ConflictException('Export could not be queued');
    }
    return job;
  }

  async queueReceiptDocument(
    client: PoolClient, user: AuthenticatedUser, warehouseId: string, receiptId: string, kind: ReceiptDocumentKind,
  ) {
    const filters = { receiptId };
    const inserted = await client.query(
      `INSERT INTO export_jobs (tenant_id, warehouse_id, kind, filters, requested_by, created_by, approval_receipt_id)
       VALUES ($1, $2, $3, $4, $5, $5, $6)
       ON CONFLICT (kind, approval_receipt_id) WHERE approval_receipt_id IS NOT NULL DO NOTHING RETURNING *`,
      [user.tenantId, warehouseId, kind, JSON.stringify(filters), user.id, receiptId],
    );
    let row = inserted.rows[0];
    if (!row) {
      const existing = await client.query(
        'SELECT * FROM export_jobs WHERE kind = $1 AND approval_receipt_id = $2 AND warehouse_id = $3 FOR UPDATE',
        [kind, receiptId, warehouseId],
      );
      row = existing.rows[0];
      if (!row) throw new NotFoundException('Receipt document not found');
      if (row.status !== 'failed') return toExport(row);
      const retried = await client.query(
        "UPDATE export_jobs SET status = 'queued', error = NULL WHERE id = $1 RETURNING *", [row.id],
      );
      row = retried.rows[0];
    }
    await this.jobs.send(EXPORT_QUEUE, { exportJobId: row.id, tenantId: user.tenantId, requestedBy: user.id }, undefined, client);
    await recordAudit(client, {
      tenantId: user.tenantId, userId: user.id, warehouseId, entity: 'export', entityId: row.id,
      action: inserted.rowCount ? 'export.created' : 'export.retried', after: { kind, filters },
    });
    return toExport(row);
  }

  async voucher(user: AuthenticatedUser, warehouse: unknown, receipt: string) {
    this.requireOffice(user);
    const warehouseId = requireUuid(warehouse, 'Warehouse id');
    const receiptId = requireUuid(receipt, 'Receipt id');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows: [row] } = await client.query(
        "SELECT * FROM export_jobs WHERE warehouse_id = $1 AND approval_receipt_id = $2 AND kind = 'receipt_voucher'",
        [warehouseId, receiptId],
      );
      if (!row) throw new NotFoundException('Receipt voucher not found');
      return toExport(row);
    });
  }

  async listExports(user: AuthenticatedUser, warehouseId: string) {
    this.requireOffice(user);
    const warehouse = requireUuid(warehouseId, 'Warehouse id');
    const membership = await this.tenancy.findWarehouseAccess(user.id, warehouse, user.tenantId);
    if (!membership) throw new ForbiddenException('Warehouse access denied');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = await client.query(
        `SELECT * FROM export_jobs WHERE warehouse_id = $1
         ORDER BY created_at DESC, id DESC LIMIT 100`,
        [warehouse],
      );
      return { warehouseId: warehouse, exports: result.rows.map(toExport) };
    });
  }

  async getExport(user: AuthenticatedUser, id: string) {
    this.requireOffice(user);
    const exportId = requireUuid(id, 'Export id');
    return this.database.withTenant(user.tenantId, user.id, (client) => this.loadExport(client, exportId));
  }

  /** Streams the generated workbook. Office-only and RLS-scoped; 409 until the job completes. */
  async downloadExport(user: AuthenticatedUser, id: string): Promise<{ stream: Readable; fileName: string; contentType: string }> {
    this.requireOffice(user);
    const exportId = requireUuid(id, 'Export id');
    const job = await this.database.withTenant(user.tenantId, user.id, (client) => this.loadExport(client, exportId));
    if (job.status !== 'completed' || !job.storageProvider || !job.objectKey) {
      throw new ConflictException(job.status === 'failed' ? 'Export failed' : 'Export is not ready yet');
    }
    const stream = await this.storage.providerFor(job.storageProvider).get(job.objectKey);
    const voucher = job.kind === 'receipt_voucher' || job.kind === 'purchase_order_pdf' || job.kind === 'expense_pdf' || job.kind === 'order_expenses_pdf';
    return {
      stream, fileName: job.fileName ?? `${exportId}.${voucher ? 'pdf' : 'xlsx'}`,
      contentType: voucher ? 'application/pdf' : XLSX_CONTENT_TYPE,
    };
  }

  private async loadExport(client: import('pg').PoolClient, exportId: string) {
    const result = await client.query('SELECT * FROM export_jobs WHERE id = $1', [exportId]);
    if (result.rowCount === 0) throw new NotFoundException('Export not found');
    const row = result.rows[0];
    if (row.kind === 'order_expenses_pdf') {
      if (row.expense_pdf_layout_version !== EXPENSE_PDF_LAYOUT_VERSION) throw new ConflictException('Expense PDF layout changed. Prepare a new invoice PDF.');
      await loadOrderExpenseSnapshot(client, row.warehouse_id, row.filters.orderId, row.expense_snapshot);
    }
    if (row.kind === 'expense_pdf') {
      if (row.expense_pdf_layout_version !== EXPENSE_PDF_LAYOUT_VERSION) throw new ConflictException('Expense PDF layout changed. Generate a new PDF.');
      const expense = await client.query('SELECT 1 FROM expenses WHERE id=$1 AND warehouse_id=$2 AND deleted_at IS NULL AND version=$3',
        [row.filters.expenseId, row.warehouse_id, row.expense_version]);
      if (!expense.rowCount) throw new ConflictException('Expense changed or was deleted. Generate a new PDF.');
    }
    return toExport(row);
  }

  private async markUnsendable(user: AuthenticatedUser, exportId: string) {
    await this.database
      .withTenant(user.tenantId, user.id, (client) =>
        client.query("UPDATE export_jobs SET status = 'failed', error = 'Queue unavailable' WHERE id = $1", [exportId]),
      )
      .catch(() => undefined);
  }

  private requireOffice(user: AuthenticatedUser) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException('Exports are restricted to the owner and trader');
  }
}

function toExport(row: any) {
  return {
    id: row.id,
    warehouseId: row.warehouse_id,
    kind: row.kind,
    filters: row.filters,
    status: row.status,
    fileName: row.file_name ?? null,
    sizeBytes: row.size_bytes === null || row.size_bytes === undefined ? null : Number(row.size_bytes),
    storageProvider: row.storage_provider ?? null,
    objectKey: row.object_key ?? null,
    error: row.error ?? null,
    expenseCount: Array.isArray(row.expense_snapshot) ? row.expense_snapshot.length : undefined,
    expenseVersion: row.expense_version ?? null,
    expensePdfLayoutVersion: row.expense_pdf_layout_version ?? null,
    completedAt: row.completed_at instanceof Date ? row.completed_at.toISOString() : row.completed_at ?? null,
    createdAt: row.created_at instanceof Date ? row.created_at.toISOString() : row.created_at,
  };
}

function requireUuid(value: unknown, label: string): string {
  if (!isUuid(value)) throw new BadRequestException(`${label} is required and must be a UUID`);
  return value.toLowerCase();
}
