import { EXPENSE_PDF_LAYOUT_VERSION } from './expense-pdf-template';
import { renderOrderExpensePdf } from './order-expense-pdf';
import { Injectable, Logger, OnModuleInit } from '@nestjs/common';
import { DatabaseService } from '../../platform/database.service';
import { StorageService } from '../../platform/storage.service';
import { JobsService } from '../jobs/jobs.service';
import { loadReceiptSnapshot } from '../receiving/receipt-approval-store';
import { EXPORT_QUEUE } from './exports.service';
import { renderExpensePdf } from './expense-pdf';
import { renderWorkbookPdf } from '../../platform/workbook-pdf';
import { renderReceiptVoucher } from './receipt-voucher';
import { buildWorkbook } from './reports/excel';
import { REPORTS, ReportKind } from './reports/registry';

const XLSX_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

interface ExportJobData {
  exportJobId: string;
  tenantId: string;
  requestedBy: string;
}

/**
 * Executes queued Excel and PDF exports on the worker. The handler runs inside the requesting user's tenant
 * context, so RLS and office-only policies scope every report query exactly as an interactive read
 * would. Generation is idempotent: a completed job is never reprocessed and the object key is
 * stable, so a retry overwrites the same file rather than creating a duplicate.
 */
@Injectable()
export class ExportJobRunner implements OnModuleInit {
  private readonly logger = new Logger(ExportJobRunner.name);

  constructor(
    private readonly database: DatabaseService,
    private readonly storage: StorageService,
    private readonly jobs: JobsService,
  ) {}

  onModuleInit(): void {
    this.jobs.register(EXPORT_QUEUE, (data) => this.run(data as unknown as ExportJobData), {
      workOptions: { pollingIntervalSeconds: 1 },
    });
  }

  private async run(data: ExportJobData): Promise<void> {
    const { exportJobId, tenantId, requestedBy } = data;
    try {
      await this.database.withTenant(tenantId, requestedBy, async (client) => {
        const existing = await client.query(
          'SELECT id, kind, warehouse_id, filters, status, approval_receipt_id, expense_version, expense_snapshot FROM export_jobs WHERE id = $1 FOR UPDATE',
          [exportJobId],
        );
        if (existing.rowCount === 0) return;
        const job = existing.rows[0];
        // Terminal guard: a retried or duplicated delivery of a finished job does nothing.
        if (job.status === 'completed') return;

        await client.query("UPDATE export_jobs SET status = 'processing' WHERE id = $1", [exportJobId]);

        let buffer: Buffer;
        let fileName: string;
        let contentType = XLSX_CONTENT_TYPE;
        let extension = 'xlsx';
        if (job.kind === 'receipt_voucher') {
          const snapshot = await loadReceiptSnapshot(client, job.warehouse_id, job.approval_receipt_id);
          buffer = await renderReceiptVoucher(snapshot);
          const reference = snapshot.receiptNo.replace(/[^a-zA-Z0-9_-]/g, '-');
          fileName = `goods-receipt-${reference}.pdf`;
          contentType = 'application/pdf';
          extension = 'pdf';
        } else if (job.kind === 'order_expenses_pdf') {
          buffer = await renderOrderExpensePdf(client, this.storage, job.warehouse_id, job.filters.orderId, job.expense_snapshot);
          extension='pdf'; contentType='application/pdf'; fileName=`order-expenses-${exportJobId.slice(0,8)}.pdf`;
        } else if (job.kind === 'expense_pdf') {
          buffer = await renderExpensePdf(client, this.storage, job.warehouse_id, job.filters.expenseId, job.expense_version);
          extension = 'pdf'; contentType = 'application/pdf'; fileName = `expense-${exportJobId.slice(0,8)}.pdf`;
        } else {
          const definition = REPORTS[job.kind as ReportKind];
          if (!definition.build) throw new Error('Export builder unavailable');
          const sheet = await definition.build(client, job.warehouse_id, job.filters ?? {});
          buffer = await buildWorkbook(sheet, client);
          fileName = `${definition.label.toLowerCase().replace(/\s+/g, '-')}-${exportJobId.slice(0, 8)}.xlsx`;
          if (job.kind === 'purchase_order_pdf') {
            buffer = await renderWorkbookPdf(buffer);
            extension = 'pdf';
            contentType = 'application/pdf';
            fileName = `purchase-order-${exportJobId.slice(0, 8)}.pdf`;
          }
        }

        const provider = this.storage.writeProvider;
        const objectKey = `exports/${tenantId}/${job.warehouse_id}/${exportJobId}.${extension}`;
        await provider.put(objectKey, buffer, contentType);

        await client.query(
          `UPDATE export_jobs
             SET status = 'completed', storage_provider = $1, object_key = $2, file_name = $3,
                 size_bytes = $4, error = NULL, completed_at = now(),
                 expense_pdf_layout_version = CASE WHEN kind IN ('expense_pdf','order_expenses_pdf') THEN ${EXPENSE_PDF_LAYOUT_VERSION} ELSE expense_pdf_layout_version END
           WHERE id = $5`,
          [provider.driver, objectKey, fileName, buffer.length, exportJobId],
        );
      });
    } catch (error) {
      // Record the failure in a separate transaction so it survives the rollback of the failed run.
      const message = 'Could not generate or store the export';
      await this.database
        .withTenant(tenantId, requestedBy, (client) =>
          client.query(
            "UPDATE export_jobs SET status = 'failed', error = $1 WHERE id = $2 AND status <> 'completed'",
            [message, exportJobId],
          ),
        )
        .catch(() => this.logger.warn('Could not record export failure'));
      // Rethrow so pg-boss applies its retry/backoff policy.
      throw error;
    }
  }
}
