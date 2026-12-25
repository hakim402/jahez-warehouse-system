import { BadRequestException, ConflictException, Injectable } from '@nestjs/common';
import { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { InventoryService, lockWarehouseStock } from '../inventory/inventory.service';
import { recordWarehouseChange, WarehouseChange } from '../sync/warehouse-change';
import { AuthenticatedUser } from '../tenancy/types';
import {
  checkReceiptBalance, lockReceivingOrder, MAX_RECEIPT_QUANTITY, OrderLineBalance, refreshReceivingOrder,
} from './receipt-order-balance';
import type { ReleasedReceipt } from './receipt-approval-store';
import { ActualLine } from './receipt-review-input';
import { ReviewRow } from './receipt-review-store';

@Injectable()
export class ReceiptReleaseService {
  constructor(private readonly inventory: InventoryService) {}

  async reserveCorrection(client: PoolClient, review: ReviewRow, lines: ActualLine[]) {
    // Lock before reading balances so corrections and new deliveries see each other's reservations.
    await lockReceivingOrder(client, review.order_id, review.warehouse_id);
    await this.checkBalance(client, review, lines);
  }

  async releaseHeldReceipt(client: PoolClient, actor: AuthenticatedUser, review: ReviewRow): Promise<ReleasedReceipt | undefined> {
    if (review.stock_status !== 'held') return;

    const order = await lockReceivingOrder(client, review.order_id, review.warehouse_id);
    const { rows: [revision] } = await client.query<{ revision: number; actual_lines: ActualLine[] }>(
      `SELECT revision, actual_lines FROM receipt_review_revisions
       WHERE review_id = $1 ORDER BY revision DESC LIMIT 1`, [review.id],
    );
    if (!revision) throw new ConflictException('Held receipt has no recorded actual quantities');
    if (revision.actual_lines.some(line => !line.productId || line.unexpectedKind &&
        (line.disposition !== 'accepted' || line.totalUnits === null || line.totalUnits <= 0))) {
      throw new ConflictException({ code: 'UNEXPECTED_PRODUCTS_UNRESOLVED', message: 'Verify and accept every unexpected product before approval' });
    }
    await this.checkBalance(client, review, revision.actual_lines);

    const { rows: [release] } = await client.query<{ released_at: Date; received_by: string; receipt_no: string }>(
      `UPDATE receipts
       SET status = 'confirmed', released_at = date_trunc('milliseconds', clock_timestamp()), released_actual_revision = $2
       WHERE id = $1 AND status = 'held' RETURNING released_at, received_by, receipt_no`,
      [review.receipt_id, revision.revision],
    );
    if (!release) throw new ConflictException('Receipt is no longer held for release');

    const brands = await client.query<{ id: string; brand: string | null }>(
      'SELECT id, brand FROM receipt_lines WHERE receipt_id = $1', [review.receipt_id],
    );
    const brandByLine = new Map(brands.rows.map((line) => [line.id, line.brand]));
    await lockWarehouseStock(client, actor.tenantId, review.warehouse_id);
    await this.inventory.postReceiptMovements(client, {
      tenantId: actor.tenantId, userId: release.received_by, warehouseId: review.warehouse_id,
      receiptId: review.receipt_id, supplierId: order.supplier_id, customerId: order.customer_id,
      lines: revision.actual_lines.map((line) => ({
        receiptLineId: line.receiptLineId, productId: line.productId!, brand: brandByLine.get(line.receiptLineId) ?? null,
        cartons: line.cartons, qty: line.totalUnits, cbm: line.cbm, releasedWeightKg: line.weightKg,
      })),
    });
    const orderStatus = await refreshReceivingOrder(client, order.id, review.warehouse_id);
    const payload = {
      id: review.receipt_id, warehouseId: review.warehouse_id, orderId: order.id, orderStatus,
      status: 'confirmed', stockState: 'released', releasedAt: release.released_at.toISOString(),
    };
    await recordAudit(client, {
      tenantId: actor.tenantId, userId: actor.id, warehouseId: review.warehouse_id,
      entity: 'receipt', entityId: review.receipt_id, action: 'receipt.release',
      after: { ...payload, workerId: release.received_by, actualRevision: revision.revision },
    });
    const change: WarehouseChange = {
      tenantId: actor.tenantId, warehouseId: review.warehouse_id, entity: 'receipt', entityId: review.receipt_id,
      action: 'receipt.confirmed', payload,
    };
    await recordWarehouseChange(client, change);
    return {
      change,
      receiptNo: release.receipt_no, customerId: order.customer_id, actualRevision: revision.revision,
      actualLines: revision.actual_lines, at: release.released_at,
    };
  }

  private async checkBalance(client: PoolClient, review: ReviewRow, lines: ActualLine[]) {
    const result = await client.query<OrderLineBalance>(
      `SELECT l.id, l.product_id, l.qty, l.qty_per_carton, progress.*
       FROM order_lines l CROSS JOIN LATERAL receiving_line_progress(l.order_id, l.id, $2) progress
       WHERE l.order_id = $1`, [review.order_id, review.receipt_id],
    );
    const orderLines = new Map(result.rows.map((line) => [line.id, line]));
    for (const line of lines) {
      const ordered = line.orderLineId ? orderLines.get(line.orderLineId) : undefined;
      const perCarton = line.unitsPerCarton ?? (!line.unexpectedKind && ordered?.product_id === line.productId ? ordered.qty_per_carton : null);
      line.totalUnits ??= perCarton === null ? null : perCarton * line.cartons;
      if (line.totalUnits !== null && line.totalUnits > MAX_RECEIPT_QUANTITY) {
        throw new BadRequestException(`Quantity must not exceed ${MAX_RECEIPT_QUANTITY}`);
      }
      if (line.weightKg !== null) {
        line.weightKg = Number(line.weightKg.toFixed(3));
        if (line.weightKg >= 1_000_000_000) throw new BadRequestException('Weight exceeds the maximum value');
      }
    }
    checkReceiptBalance(lines.map((line) => ({ ...line, qty: line.totalUnits })), orderLines);
  }
}
