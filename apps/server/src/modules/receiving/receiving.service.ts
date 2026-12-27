import { issueEvidenceTarget } from './receipt-evidence';
import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash, randomUUID } from 'node:crypto';
import { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { recordAudit } from '../../platform/audit';
import { InventoryService } from '../inventory/inventory.service';
import { RealtimeService } from '../realtime/realtime.service';
import { recordWarehouseChange, WarehouseChange } from '../sync/warehouse-change';
import { StaffNotificationsService } from '../staff-notifications/staff-notifications.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import {
  checkReceiptBalance, lockReceivingOrder, MAX_RECEIPT_QUANTITY, OrderLineBalance, refreshReceivingOrder,
} from './receipt-order-balance';
import { createReceiptReview, readReceiptActual } from './receipt-review-store';
import { compareReceipt, ExpectedLine, receivingTolerance, saveReceiptFindings } from './receipt-discrepancies';

import { calculateCbm, DeliveryGoods, deliveryTotals, measurementBasis } from './delivery-measurements';

// Parties are tenant-wide. Worker selection is limited to customers already associated with this warehouse.
const warehouseCustomers = `FROM parties p WHERE p.type = 'customer' AND (
  EXISTS (SELECT 1 FROM orders o WHERE o.customer_id = p.id AND o.warehouse_id = $1) OR
  EXISTS (SELECT 1 FROM receipts r WHERE r.customer_id = p.id AND r.warehouse_id = $1))`;

const EVIDENCE_PURPOSES = ['receipt_photo', 'piece_photo', 'damage_photo', 'carton_label', 'customer_mark'];

interface OrderLineRow extends OrderLineBalance {
  brand: string | null;
  size: string | null;
  cartons: number;
  model_no: string | null;
  length_cm: string | null;
  width_cm: string | null;
  height_cm: string | null;
  cbm: string | null;
  weight: string | null;
}

interface SavedReceiptLine {
  id: string;
  order_line_id: string | null;
  product_id: string;
  cartons: number;
  qty: number | null;
  cbm: string | null;
  weight_kg: string | null;
  condition: 'ok' | 'damaged';
  brand: string | null;
}

interface ReceiptLineInput {
  orderLineId: string | null;
  productId: string | null;
  cartons: number;
  lengthCm: number | null;
  widthCm: number | null;
  heightCm: number | null;
  weightKg: number | null;
  condition: 'ok' | 'damaged';
  brand: string | null;
  size: string | null;
  unitsPerCarton?: number;
  totalUnits?: number;
  modelNo?: string;
  observation?: string;
  deliveryGoods?: DeliveryGoods;
  receiptLineId?: string;
  unexpectedKind?: 'wrong' | 'additional';
  observedName?: string;
}

@Injectable()
export class ReceivingService {
  constructor(
    private readonly database: DatabaseService,
    private readonly tenancy: TenancyService,
    private readonly staff: StaffNotificationsService,
    private readonly inventory: InventoryService,
    private readonly realtime: RealtimeService,
  ) {}

  async confirmReceipt(user: AuthenticatedUser, input: Record<string, unknown>) {
    const operationId = requireUuid(input.clientOperationId, 'Client operation id');
    const warehouseId = requireUuid(input.warehouseId, 'Warehouse id');
    if (input.source !== undefined && !['purchase_order', 'customer_delivery'].includes(String(input.source))) {
      throw new BadRequestException('Unsupported receipt source');
    }
    const delivery = input.source === 'customer_delivery' ? deliveryHeader(input) : null;
    const orderId = delivery ? null : requireUuid(input.orderId, 'Order id');
    const lines = normalizeLines(input.lines, Boolean(delivery));
    const receivedAt = optionalTimestamp(input.receivedAt);
    if (delivery && !receivedAt) throw new BadRequestException('Arrival time is required');
    const workerNote = optionalObservation(input.workerNote, 'Worker note');
    const requestHash = createHash('sha256')
      .update(JSON.stringify({
        warehouseId, orderId, ...(delivery ? { delivery } : {}), lines, receivedAt: receivedAt?.toISOString() ?? null,
        ...(workerNote === undefined ? {} : { workerNote }),
      }))
      .digest('hex');

    const membership = await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId);
    if (!membership) throw new ForbiddenException('Warehouse access denied');

    if (delivery && membership.role !== 'worker') throw new ForbiddenException('Worker access required to submit a customer delivery');

    const { response, change } = await this.database.withTenant(user.tenantId, user.id, async (client) => {
      // Claim the operation in the same transaction as its receipt and acknowledgment.
      const claimed = await client.query(
        `INSERT INTO client_operations (tenant_id, operation_id, user_id, warehouse_id, kind, request_hash, created_by)
         VALUES ($1, $2, $3, $4, 'receipt.confirm', $5, $3)
         ON CONFLICT (tenant_id, operation_id) DO NOTHING
         RETURNING id`,
        [user.tenantId, operationId, user.id, warehouseId, requestHash],
      );
      if (claimed.rowCount === 0) {
        const existing = await client.query<{ response: Awaited<ReturnType<ReceivingService['loadReceiptResponse']>> & { reviewId?: string } | null }>(
          `SELECT response FROM client_operations
           WHERE operation_id = $1 AND user_id = $2 AND warehouse_id = $3
             AND kind = 'receipt.confirm' AND request_hash = $4`,
          [operationId, user.id, warehouseId, requestHash],
        );
        const response = existing.rows[0]?.response;
        if (!response) throw new ConflictException('Client operation is already recorded for a different request');
        return { response, change: null };
      }

      if (delivery?.customerId && !(await client.query(`SELECT p.id ${warehouseCustomers} AND p.id = $2`,
        [warehouseId, delivery.customerId])).rowCount) throw new BadRequestException('Select a customer in this warehouse or enter a proposed name');
      const order = orderId ? await lockReceivingOrder(client, orderId, warehouseId) : null;
      const { rows: [warehouse] } = await client.query<{ receipt_review_enabled: boolean; has_held_receipts: boolean }>(
        `SELECT w.receipt_review_enabled, EXISTS (
           SELECT 1 FROM receipts WHERE order_id = $2 AND warehouse_id = w.id AND status = 'held'
         ) AS has_held_receipts FROM warehouses w WHERE w.id = $1`, [warehouseId, orderId],
      );
      if (!warehouse) throw new ForbiddenException('Warehouse access denied');
      const hold = Boolean(delivery) || warehouse.receipt_review_enabled;
      if (!hold && lines.some(line => line.unexpectedKind)) {
        throw new ConflictException({ code: 'RECEIPT_REVIEW_REQUIRED', message: 'Unexpected products require warehouse receipt review' });
      }
      if (!hold && warehouse.has_held_receipts) {
        throw new ConflictException('Existing held receipts must be resolved before receiving without review');
      }

      const orderLines = orderId ? (await client.query<OrderLineRow>(
        `SELECT l.id, l.product_id, l.brand, l.size, l.cartons, l.qty, l.qty_per_carton, l.cbm, l.weight,
                l.length_cm, l.width_cm, l.height_cm, p.model_no, progress.*
         FROM order_lines l JOIN products p ON p.id = l.product_id CROSS JOIN LATERAL receiving_line_progress(l.order_id, l.id) progress
         WHERE l.order_id = $1`,
        [orderId],
      )).rows : [];
      const byId = new Map(orderLines.map((row) => [row.id, row]));
      const prepared = await prepareLines(client, lines, byId);
      if (hold && order) checkReceiptBalance(prepared, byId);
      const counter = await client.query<{ next_value: string }>(
        `INSERT INTO document_counters (tenant_id, kind, next_value)
         VALUES ($1, 'receipt', 1)
         ON CONFLICT (tenant_id, kind)
         DO UPDATE SET next_value = document_counters.next_value + 1
         RETURNING next_value`,
        [user.tenantId],
      );
      const receiptNo = `RCPT-${String(counter.rows[0].next_value).padStart(6, '0')}`;

      const inserted = await client.query(
        `INSERT INTO receipts
           (tenant_id, warehouse_id, receipt_no, order_id, customer_id, supplier_id, received_by, received_at, status, created_by, worker_note, id, source, delivery)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $7, $10, $11, $12, $13)
         ON CONFLICT (id) DO NOTHING RETURNING *`,
        [user.tenantId, warehouseId, receiptNo, orderId, order?.customer_id ?? delivery?.customerId, order?.supplier_id, user.id, receivedAt ?? new Date(), hold ? 'held' : 'confirmed', workerNote ?? null,
          delivery ? operationId : randomUUID(), delivery ? 'customer_delivery' : 'purchase_order', delivery],
      );
      if (!inserted.rowCount) throw new ConflictException('Receipt ID is already in use');
      const receipt = inserted.rows[0];

      const savedLines: SavedReceiptLine[] = [];
      for (const line of prepared) {
        const { cbm, weightKg } = line.deliveryGoods ? deliveryTotals(line, line.deliveryGoods) : { cbm: calculateCbm(line), weightKg: line.weightKg };
        const saved = await client.query<SavedReceiptLine>(
          `INSERT INTO receipt_lines
             (tenant_id, receipt_id, order_line_id, product_id, cartons, qty, length_cm, width_cm, height_cm, cbm, weight_kg, condition, brand, size, created_by,
              observed_units_per_carton, observed_model_no, observed_unit_count, observation, id, unexpected_kind, observed_name, delivery_goods)
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, $20, $21, $22, $23)
           ON CONFLICT (id) DO NOTHING
           RETURNING *`,
          [
            user.tenantId, receipt.id, line.orderLineId, line.productId, line.cartons, line.qty,
            line.lengthCm, line.widthCm, line.heightCm, cbm, weightKg, line.condition,
            line.brand, line.size, user.id, line.unitsPerCarton ?? null, line.modelNo ?? null,
            line.totalUnits !== undefined || line.unitsPerCarton !== undefined, line.observation ?? null,
            line.receiptLineId ?? randomUUID(), line.unexpectedKind ?? null, line.observedName ?? null, line.deliveryGoods ?? null,
          ],
        );
        if (!saved.rowCount) throw new ConflictException('Receipt line ID is already in use');
        savedLines.push(saved.rows[0]);
      }

      const expected = orderLines.map(expectedLine);
      const actual = await readReceiptActual(client, receipt.id);
      const enhanced = hold || workerNote !== undefined ||
        lines.some(line => line.unitsPerCarton !== undefined || line.totalUnits !== undefined ||
          line.modelNo !== undefined || line.observation !== undefined);
      const tolerance = await receivingTolerance(client, user.tenantId);
      await saveReceiptFindings(client, user.tenantId, user.id, receipt.id,
        compareReceipt(expected, actual, tolerance, enhanced, workerNote));

      let reviewId: string | undefined;
      if (hold) {
        const review = await createReceiptReview(client, user, warehouseId, {
          id: receipt.id, orderId, workerId: user.id, arrivedAt: receipt.received_at, submittedAt: receipt.created_at,
        }, null, { expected, actual }, true);
        reviewId = review.id;
        await this.staff.record(client, review.id, review.revision, 'submitted');
      } else if (order) {
        await this.inventory.postReceiptMovements(client, {
          tenantId: user.tenantId,
          userId: user.id,
          warehouseId,
          receiptId: receipt.id,
          supplierId: order.supplier_id,
          customerId: order.customer_id,
          lines: savedLines.map((line) => ({
            receiptLineId: line.id,
            productId: line.product_id,
            brand: line.brand,
            cartons: line.cartons,
            qty: line.qty,
            cbm: toNumber(line.cbm),
          })),
        });
      }

      if (orderId) await refreshReceivingOrder(client, orderId, warehouseId);
      const detail = await this.loadReceiptResponse(client, receipt.id, user);
      const response = reviewId ? { ...detail, reviewId } : detail;
      await client.query(
        'UPDATE client_operations SET receipt_id = $1, response = $2 WHERE operation_id = $3',
        [receipt.id, JSON.stringify(response), operationId],
      );
      await recordAudit(client, {
        tenantId: user.tenantId,
        userId: user.id,
        warehouseId,
        entity: 'receipt',
        entityId: receipt.id,
        action: hold ? 'receipt.submit' : 'receipt.confirm',
        after: response,
      });
      const change: WarehouseChange = {
        tenantId: user.tenantId, warehouseId, entity: 'receipt', entityId: receipt.id,
        action: hold ? 'receipt.submitted' : 'receipt.confirmed',
        payload: enhanced
          ? { id: receipt.id, orderId, warehouseId, status: receipt.status, orderStatus: detail.orderStatus }
          : response,
      };
      await recordWarehouseChange(client, change);
      return { response, change };
    });
    // Notify subscribers only after the transaction commits; replays and rollbacks emit nothing.
    if (change) this.realtime.publish(change);
    return response;
  }

  async customers(user: AuthenticatedUser, warehouse: string, query = '') {
    const warehouseId = requireUuid(warehouse, 'Warehouse id');
    if (typeof query !== 'string' || query.length > 200 || query.includes('\0')) throw new BadRequestException('Invalid customer search');
    if (!await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId)) throw new ForbiddenException('Warehouse access denied');
    return this.database.withTenant(user.tenantId, user.id, async client => (await client.query(
      `SELECT p.id, p.name, p.shipping_mark AS "shippingMark" ${warehouseCustomers}
       AND position(lower($2) in lower(concat_ws(' ', p.name, p.shipping_mark))) > 0
       ORDER BY p.name, p.id LIMIT 100`, [warehouseId, query.trim()],
    )).rows);
  }

  async catalogProducts(user: AuthenticatedUser, warehouse: string, query?: string) {
    if (query !== undefined && (typeof query !== 'string' || query.length > 200 || query.includes('\0'))) {
      throw new BadRequestException('Invalid catalog search');
    }
    const search = query?.trim() ?? '';
    const warehouseId = requireUuid(warehouse, 'Warehouse id');
    const membership = await this.tenancy.findWarehouseAccess(user.id, warehouseId, user.tenantId);
    if (!membership) throw new ForbiddenException('Warehouse access denied');
    return this.database.withTenant(user.tenantId, user.id, async client => (await client.query(
      `SELECT id, name_ar AS "nameAr", name_en AS "nameEn", name_cn AS "nameCn", model_no AS "modelNo", photo_url AS "photoUrl"
       FROM products WHERE $1 = '' OR position(lower($1) in lower(concat_ws(' ', name_ar, name_en, name_cn, model_no))) > 0
       ORDER BY id LIMIT 500`, [search],
    )).rows);
  }

  async getReceiptEvidence(user: AuthenticatedUser, id: string, after?: string) {
    const receiptId = requireUuid(id, 'Receipt id');
    const cursor = after === undefined ? null : requireUuid(after, 'Cursor');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows: [receipt] } = await client.query<{ warehouse_id: string; received_by: string | null; source: string }>(
        'SELECT warehouse_id, received_by, source FROM receipts WHERE id = $1', [receiptId],
      );
      if (!receipt) throw new NotFoundException('Receipt not found');
      const membership = await this.tenancy.findWarehouseAccess(user.id, receipt.warehouse_id, user.tenantId);
      if (!membership) throw new ForbiddenException('Warehouse access denied');
      if (!isOfficeRole(membership.role) && receipt.received_by !== user.id) {
        throw new NotFoundException('Receipt not found');
      }
      const targets = `(f.entity_type = 'receipt' AND f.entity_id = $1) OR
        (f.entity_type = 'receipt_line' AND EXISTS (SELECT 1 FROM receipt_lines line WHERE line.id = f.entity_id AND line.receipt_id = $1))`;
      const files = await client.query(
        `SELECT f.id, f.upload_id AS "uploadId", f.purpose, f.entity_type AS "entityType", f.entity_id AS "entityId",
                f.content_type AS "contentType", f.size_bytes AS "sizeBytes", f.sha256,
                f.taken_at AS "takenAt", f.created_at AS "createdAt"
         FROM files f
         WHERE f.warehouse_id = $2 AND f.purpose = ANY($3) AND (${targets})
           ${cursor ? 'AND (f.created_at, f.id) > (SELECT created_at, id FROM files WHERE id = $4)' : ''}
         ORDER BY f.created_at, f.id LIMIT 101`,
        cursor ? [receiptId, receipt.warehouse_id, EVIDENCE_PURPOSES, cursor] : [receiptId, receipt.warehouse_id, EVIDENCE_PURPOSES],
      );
      const rows = files.rows.slice(0, 100);
      const issues = await client.query(
        `SELECT i.id AS "issueId", i.receipt_line_id AS "receiptLineId", i.status,
                i.required_evidence AS "requiredEvidence",
                ARRAY(SELECT purpose FROM unnest(i.required_evidence) AS required(purpose)
                  WHERE EXISTS (SELECT 1 FROM files f WHERE f.warehouse_id = $2 AND f.purpose = required.purpose AND
                    ${issueEvidenceTarget('$1', '$3::boolean')})) AS fulfilled
         FROM receipt_review_issues i
         WHERE i.review_id = (SELECT id FROM receipt_reviews WHERE receipt_id = $1)
         ORDER BY i.created_revision, i.id`, [receiptId, receipt.warehouse_id, receipt.source === 'customer_delivery'],
      );
      const { rows: [paperwork] } = await client.query<{ uploaded: boolean }>(
        `SELECT EXISTS (SELECT 1 FROM files f WHERE f.warehouse_id = $2
           AND f.purpose = ANY($3) AND f.entity_type = 'receipt' AND f.entity_id = $1) AS uploaded`,
        [receiptId, receipt.warehouse_id, ['supplier_receipt', 'supplier_invoice']],
      );
      return {
        receiptId,
        warehouseId: receipt.warehouse_id,
        entries: rows.map(row => ({
          ...row,
          sizeBytes: Number(row.sizeBytes),
          takenAt: row.takenAt instanceof Date ? row.takenAt.toISOString() : row.takenAt,
          createdAt: row.createdAt instanceof Date ? row.createdAt.toISOString() : row.createdAt,
        })),
        nextCursor: files.rows.length > 100 ? rows.at(-1)?.id ?? null : null,
        issues: issues.rows.map(issue => ({
          issueId: issue.issueId,
          receiptLineId: issue.receiptLineId,
          status: issue.status,
          required: (issue.requiredEvidence as string[]).map(purpose => ({
            purpose,
            fulfilled: (issue.fulfilled as string[]).includes(purpose),
          })),
        })),
        supplierPaperwork: { uploaded: paperwork?.uploaded === true },
      };
    });
  }

  async getReceipt(user: AuthenticatedUser, id: string) {
    const receiptId = requireUuid(id, 'Receipt id');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const receipt = await this.loadReceiptResponse(client, receiptId, user);
      if (!isOfficeRole(user.role)) return receipt;
      const { rows: [review] } = await client.query<{ id: string }>(
        'SELECT id FROM receipt_reviews WHERE receipt_id = $1', [receiptId],
      );
      return review ? { ...receipt, reviewId: review.id } : receipt;
    });
  }

  private async loadReceiptResponse(client: PoolClient, receiptId: string, user: AuthenticatedUser) {
    const receipts = await client.query('SELECT * FROM receipts WHERE id = $1', [receiptId]);
    const receipt = receipts.rows[0];
    if (!receipt || (receipt.source === 'customer_delivery' && !isOfficeRole(user.role) && receipt.received_by !== user.id)) {
      throw new NotFoundException('Receipt not found');
    }
    const lines = await client.query(
      `SELECT * FROM receipt_lines WHERE receipt_id = $1 ORDER BY (delivery_goods->>'position')::int, created_at, id`, [receiptId],
    );
    const findings = await client.query('SELECT * FROM findings WHERE receipt_id = $1 ORDER BY created_at, id', [receiptId]);
    const movements = receipt.status === 'held' ? null : await client.query(
      "SELECT * FROM stock_movements WHERE ref_id = $1 AND kind = 'receipt' ORDER BY created_at, id",
      [receiptId],
    );
    const orders = await client.query('SELECT status FROM orders WHERE id = $1', [receipt.order_id]);
    const orderStatus = orders.rows[0]?.status ?? null;
    const canReadNotes = isOfficeRole(user.role) || receipt.received_by === user.id;
    const response = this.toResponse(receipt, lines.rows, findings.rows, movements?.rows ?? [], orderStatus, canReadNotes);
    if (!receipt.released_at || !lines.rows.some(line => line.unexpected_kind)) return response;
    const approved = await client.query(
      `SELECT item->>'receiptLineId' AS id, item->>'orderLineId' AS "orderLineId", item->>'productId' AS "productId",
              item->>'unexpectedKind' AS "unexpectedKind", item->>'observedName' AS "observedName",
              (item->>'cartons')::integer AS cartons, (item->>'totalUnits')::integer AS "totalUnits",
              jsonb_build_object('nameAr', p.name_ar, 'nameEn', p.name_en, 'nameCn', p.name_cn,
                                 'modelNo', p.model_no, 'photoUrl', p.photo_url) AS product
       FROM receipt_reviews review JOIN receipt_review_revisions revision ON revision.review_id = review.id
       CROSS JOIN LATERAL jsonb_array_elements(revision.actual_lines) item
       JOIN products p ON p.id = (item->>'productId')::uuid
       WHERE review.receipt_id = $1 AND revision.revision = $2`,
      [receiptId, receipt.released_actual_revision],
    );
    const balance = await client.query(
      `SELECT line.id AS "orderLineId", line.qty AS "orderedUnits", progress.approved_units::integer AS "approvedUnits",
              GREATEST(0, line.qty - progress.approved_units)::integer AS "remainingUnits"
       FROM order_lines line CROSS JOIN LATERAL receiving_line_progress(line.order_id, line.id) progress
       WHERE line.order_id = $1`, [receipt.order_id],
    );
    return { ...response, approvedLines: approved.rows, orderBalance: balance.rows };
  }

  private toResponse(receipt: any, lines: any[], findings: any[], movements: any[], orderStatus: string | null, canReadNotes: boolean) {
    return {
      id: receipt.id,
      receiptNo: receipt.receipt_no,
      ...(receipt.delivery ? { source: receipt.source, delivery: receipt.delivery } : {}),
      orderId: receipt.order_id,
      warehouseId: receipt.warehouse_id,
      status: receipt.status,
      ...(receipt.status === 'held' || receipt.released_at ? {
        stockState: receipt.status === 'held' ? 'held' : 'released',
        submittedAt: receipt.created_at,
        releasedAt: receipt.released_at,
        approvedActualRevision: receipt.released_actual_revision,
      } : {}),
      receivedAt: receipt.received_at instanceof Date ? receipt.received_at.toISOString() : receipt.received_at,
      receivedBy: receipt.received_by,
      ...(canReadNotes && receipt.worker_note ? { workerNote: receipt.worker_note } : {}),
      orderStatus,
      lines: lines.map((line) => ({
        id: line.id,
        orderLineId: line.order_line_id,
        productId: line.product_id,
        ...(line.delivery_goods ? { description: line.observed_name, ...line.delivery_goods } : {}),
        brand: line.brand,
        size: line.size,
        cartons: line.cartons,
        qty: line.qty ?? null,
        lengthCm: toNumber(line.length_cm),
        widthCm: toNumber(line.width_cm),
        heightCm: toNumber(line.height_cm),
        cbm: toNumber(line.cbm),
        weightKg: toNumber(line.weight_kg),
        condition: line.condition,
        ...(line.observed_units_per_carton !== null ? { unitsPerCarton: line.observed_units_per_carton } : {}),
        ...(line.observed_unit_count ? { totalUnits: line.qty } : {}),
        ...(line.observed_model_no !== null ? { modelNo: line.observed_model_no } : {}),
        ...(line.unexpected_kind ? { unexpectedKind: line.unexpected_kind, observedName: line.observed_name } : {}),
        ...(canReadNotes && line.observation ? { observation: line.observation } : {}),
      })),
      findings: findings.filter(finding => canReadNotes || finding.type !== 'worker_concern').map((finding) => ({
        id: finding.id,
        receiptLineId: finding.receipt_line_id,
        orderLineId: finding.order_line_id,
        type: finding.type,
        expected: toNumber(finding.expected),
        actual: toNumber(finding.actual),
        ...(finding.expected_text !== null ? { expectedText: finding.expected_text } : {}),
        ...(finding.actual_text !== null ? { actualText: finding.actual_text } : {}),
        status: finding.status,
        note: finding.note,
      })),
      stockMovements: movements.map((movement) => ({
        id: movement.id,
        productId: movement.product_id,
        cartons: movement.cartons,
        qty: movement.qty,
        cbm: toNumber(movement.cbm),
        kind: movement.kind,
      })),
    };
  }
}

function requireUuid(value: unknown, label: string): string {
  if (!isUuid(value)) throw new BadRequestException(`${label} is required and must be a UUID`);
  return value.toLowerCase();
}

function optionalUuid(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (!isUuid(value)) throw new BadRequestException('Malformed UUID');
  return value.toLowerCase();
}

function optionalMeasurement(value: unknown, scale: number, maxExclusive: number): number | null {
  if (value === undefined || value === null || value === '') return null;
  const parsed = typeof value === 'number' || typeof value === 'string' ? Number(value) : NaN;
  if (!Number.isFinite(parsed) || parsed < 0) throw new BadRequestException('Invalid numeric value');
  const rounded = Number(parsed.toFixed(scale));
  if (rounded >= maxExclusive) throw new BadRequestException('Measurement exceeds the maximum value');
  return rounded;
}

function optionalString(value: unknown): string | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string') throw new BadRequestException('Invalid text field');
  return value.trim();
}

function optionalTimestamp(value: unknown): Date | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string') throw new BadRequestException('Invalid timestamp');
  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) throw new BadRequestException('Invalid timestamp');
  return parsed;
}

function positiveInt(value: unknown, label: string): number {
  const parsed = typeof value === 'number' || typeof value === 'string' ? Number(value) : NaN;
  if (!Number.isInteger(parsed) || parsed <= 0 || parsed > MAX_RECEIPT_QUANTITY) {
    throw new BadRequestException(`${label} must be a positive integer no greater than ${MAX_RECEIPT_QUANTITY}`);
  }
  return parsed;
}

function optionalObservation(value: unknown, label: string): string | undefined {
  if (value == null || value === '') return undefined;
  if (typeof value !== 'string' || !value.trim() || value.trim().length > 2000 || value.includes('\0')) {
    throw new BadRequestException(`${label} must contain between 1 and 2000 characters`);
  }
  return value.trim();
}

function deliveryHeader(input: Record<string, unknown>) {
  const proposedCustomerName = optionalObservation(input.proposedCustomerName, 'Proposed customer name') ?? null;
  const customerId = optionalUuid(input.customerId);
  if (input.orderId != null || input.supplierId != null || Boolean(customerId) === Boolean(proposedCustomerName)) {
    throw new BadRequestException('Customer deliveries require one customer ID or proposed name and no order or supplier');
  }
  return {
    customerId, proposedCustomerName, shippingMark: optionalObservation(input.shippingMark, 'Shipping mark'),
    sender: optionalObservation(input.sender, 'Sender'), carrier: optionalObservation(input.carrier, 'Carrier'),
    trackingReference: optionalObservation(input.trackingReference, 'Tracking reference'),
    receivingArea: optionalObservation(input.receivingArea, 'Receiving area'),
  };
}

function normalizeLines(value: unknown, direct: boolean): ReceiptLineInput[] {
  if (!Array.isArray(value) || value.length === 0 || value.length > 250) {
    throw new BadRequestException('Between 1 and 250 receipt lines are required');
  }
  const ids = new Set<string>();
  return value.map((raw, position) => {
    if (typeof raw !== 'object' || raw === null) throw new BadRequestException('Invalid receipt line');
    const line = raw as Record<string, unknown>;
    const condition = line.condition === undefined ? 'ok' : line.condition;
    if (condition !== 'ok' && condition !== 'damaged') {
      throw new BadRequestException('Condition must be ok or damaged');
    }
    const modelNo = optionalObservation(line.modelNo, 'Model');
    const observation = optionalObservation(line.observation, 'Line observation');
    const observedName = optionalObservation(direct ? line.description : line.observedName, 'Observed name');
    const unexpectedKind = line.unexpectedKind;
    if (unexpectedKind !== undefined && unexpectedKind !== 'wrong' && unexpectedKind !== 'additional') {
      throw new BadRequestException('Unexpected kind must be wrong or additional');
    }
    const receiptLineId = line.receiptLineId === undefined ? undefined : requireUuid(line.receiptLineId, 'Receipt line id');
    if (receiptLineId && ids.has(receiptLineId)) throw new BadRequestException('Duplicate receipt line id');
    if (receiptLineId) ids.add(receiptLineId);
    if (unexpectedKind && (!receiptLineId || (unexpectedKind === 'wrong' ? !line.orderLineId : line.orderLineId != null))) {
      throw new BadRequestException('Unexpected products require a stable line id and valid order context');
    }
    if (unexpectedKind && !line.productId && !observedName) throw new BadRequestException('Unidentified products require an observed name');
    let deliveryGoods: DeliveryGoods | undefined;
    if (direct) {
      if (!receiptLineId || !observedName || line.orderLineId != null || unexpectedKind || line.weightKg != null || line.cbm != null) {
        throw new BadRequestException('Customer goods require a stable row ID, description and explicit measurement basis');
      }
      deliveryGoods = {
        position,
        cbmBasis: measurementBasis(line.cbmBasis, true), cbmValue: optionalMeasurement(line.cbmValue, 6, 1_000_000),
        weightBasis: measurementBasis(line.weightBasis, false), weightValue: optionalMeasurement(line.weightValue, 3, 1_000_000_000),
        material: optionalObservation(line.material, 'Material') ?? null, shippingMark: optionalObservation(line.shippingMark, 'Mark') ?? null,
        declaredCartons: line.declaredCartons == null ? null : positiveInt(line.declaredCartons, 'Declared cartons'),
        carrierLabel: optionalObservation(line.carrierLabel, 'Carrier label') ?? null,
      };
    }
    return {
      ...(deliveryGoods ? { deliveryGoods } : {}),
      ...(receiptLineId === undefined ? {} : { receiptLineId }),
      ...(unexpectedKind === undefined ? {} : { unexpectedKind }),
      ...(observedName === undefined ? {} : { observedName }),
      orderLineId: optionalUuid(line.orderLineId),
      productId: optionalUuid(line.productId),
      cartons: positiveInt(line.cartons, 'Cartons'),
      lengthCm: optionalMeasurement(line.lengthCm, 2, 100_000_000),
      widthCm: optionalMeasurement(line.widthCm, 2, 100_000_000),
      heightCm: optionalMeasurement(line.heightCm, 2, 100_000_000),
      weightKg: optionalMeasurement(line.weightKg, 3, 1_000_000_000),
      condition,
      brand: optionalString(line.brand),
      size: optionalString(line.size),
      ...(line.unitsPerCarton != null ? { unitsPerCarton: positiveInt(line.unitsPerCarton, 'Pieces per carton') } : {}),
      ...(line.totalUnits != null ? { totalUnits: positiveInt(line.totalUnits, 'Total units') } : {}),
      ...(modelNo === undefined ? {} : { modelNo }),
      ...(observation === undefined ? {} : { observation }),
    };
  });
}

async function prepareLines(client: PoolClient, lines: ReceiptLineInput[], byId: Map<string, OrderLineRow>) {
  const prepared = [];
  for (const line of lines) {
    const orderLine = line.orderLineId ? byId.get(line.orderLineId) : undefined;
    if (line.orderLineId && !orderLine) throw new BadRequestException('Invalid order line id');
    const packedUnits = line.unitsPerCarton === undefined ? undefined : line.cartons * line.unitsPerCarton;
    if (packedUnits !== undefined && line.totalUnits !== undefined && packedUnits !== line.totalUnits) {
      throw new BadRequestException('Total units must match cartons times pieces per carton. Use separate lines for split packing.');
    }
    const observedUnits = line.totalUnits ?? packedUnits;
    if (observedUnits !== undefined && observedUnits > MAX_RECEIPT_QUANTITY) {
      throw new BadRequestException(`Quantity must not exceed ${MAX_RECEIPT_QUANTITY}`);
    }
    if (line.unexpectedKind && observedUnits === undefined) throw new BadRequestException('Unexpected products require counted units');
    if (!line.unexpectedKind && orderLine && (!line.productId || line.productId === orderLine.product_id)) {
      const qty = observedUnits ?? line.cartons * orderLine.qty_per_carton;
      if (qty > MAX_RECEIPT_QUANTITY) throw new BadRequestException(`Quantity must not exceed ${MAX_RECEIPT_QUANTITY}`);
      prepared.push({
        ...line,
        productId: orderLine.product_id,
        brand: line.brand ?? orderLine.brand,
        size: line.size ?? orderLine.size,
        qty,
      });
    } else {
      if (!line.productId && !line.unexpectedKind && !line.deliveryGoods) throw new BadRequestException('Product id is required for an unmatched line');
      if (line.productId) {
        const products = await client.query('SELECT id FROM products WHERE id = $1', [line.productId]);
        if (products.rows.length === 0) throw new BadRequestException('Invalid product id');
      }
      prepared.push({ ...line, productId: line.productId, qty: observedUnits ?? null });
    }
  }
  return prepared;
}

function expectedLine(line: OrderLineRow): ExpectedLine {
  return {
    orderLineId: line.id, productId: line.product_id, modelNo: line.model_no,
    cartons: line.cartons, unitsPerCarton: line.qty_per_carton, totalUnits: line.qty,
    remainingCartons: Math.max(0, line.cartons - Number(line.approved_cartons) - Number(line.pending_cartons)),
    remainingUnits: Math.max(0, line.qty - Number(line.approved_units) - Number(line.pending_units)),
    cbm: toNumber(line.cbm), weightKg: toNumber(line.weight),
    lengthCm: toNumber(line.length_cm), widthCm: toNumber(line.width_cm), heightCm: toNumber(line.height_cm),
    brand: line.brand, size: line.size,
  };
}

function toNumber(value: string | number | null): number | null {
  return value === null || value === undefined ? null : Number(value);
}
