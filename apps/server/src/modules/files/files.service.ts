import { lockOrderExpenseSets } from '../expenses/expense-lock';
import { StaffNotificationsService } from '../staff-notifications/staff-notifications.service';
import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Inject,
  Injectable,
  NotFoundException,
  PayloadTooLargeException,
} from '@nestjs/common';
import { createHash, randomUUID } from 'node:crypto';
import { Readable } from 'node:stream';
import { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { SERVER_CONFIG, ServerConfig } from '../../platform/server-config';
import { StorageService } from '../../platform/storage.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid, WarehouseAccess } from '../tenancy/types';

const PURPOSES = [
  'receipt_photo', 'piece_photo', 'damage_photo', 'carton_label', 'customer_mark', 'adjustment_photo',
  'expense_invoice', 'invoice_source', 'delivery_note', 'other', 'supplier_receipt', 'supplier_invoice',
] as const;
const ENTITY_TYPES = ['receipt', 'receipt_line', 'order', 'expense', 'adjustment', 'import'] as const;
const EXTENSIONS: Record<string, string> = {
  'image/jpeg': '.jpg',
  'image/png': '.png',
  'image/webp': '.webp',
  'image/heic': '.heic',
  'image/heif': '.heic',
  'application/pdf': '.pdf',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': '.xlsx',
  'application/vnd.ms-excel': '.xls',
  'text/csv': '.csv',
};
// Only serve known evidence types; an unrestricted inline HTML/SVG upload would be stored XSS on the API origin.
const ALLOWED_CONTENT_TYPES = new Set(Object.keys(EXTENSIONS));
// Invoice images expose prices and costs, so they stay office-only even though the files table is warehouse-wide.
const SUPPLIER_PAPERWORK = new Set(['supplier_receipt', 'supplier_invoice']);
const OFFICE_ONLY_UPLOADS = new Set(['expense_invoice', 'invoice_source']);
const OFFICE_ONLY_DOWNLOADS = new Set([...OFFICE_ONLY_UPLOADS, ...SUPPLIER_PAPERWORK]);
// Goods evidence belongs to the original receipt worker (or the uploader); Office keeps warehouse-wide access.
const GOODS_PHOTOS = new Set(['receipt_photo', 'piece_photo', 'damage_photo', 'carton_label', 'customer_mark', 'adjustment_photo']);

export interface FileRecord {
  id: string;
  warehouse_id: string;
  upload_id: string;
  purpose: string;
  entity_type: string | null;
  entity_id: string | null;
  provider: 'local' | 's3' | 'oss';
  object_key: string;
  original_name: string | null;
  content_type: string;
  size_bytes: string;
  sha256: string;
  taken_at: Date | null;
  uploaded_by: string;
  created_at: Date;
}

@Injectable()
export class FilesService {
  constructor(
    private readonly database: DatabaseService,
    private readonly tenancy: TenancyService,
    private readonly storage: StorageService,
    private readonly notices: StaffNotificationsService,
    @Inject(SERVER_CONFIG) private readonly config: ServerConfig,
  ) {}

  async upload(
    user: AuthenticatedUser,
    membership: WarehouseAccess,
    input: Record<string, unknown>,
    file: Express.Multer.File | undefined,
  ) {
    const uploadId = requireUuid(input.uploadId, 'Upload id');
    const purpose = typeof input.purpose === 'string' && (PURPOSES as readonly string[]).includes(input.purpose)
      ? input.purpose
      : null;
    if (!purpose) throw new BadRequestException(`Purpose must be one of ${PURPOSES.join(', ')}`);
    if (OFFICE_ONLY_UPLOADS.has(purpose) && !isOfficeRole(membership.role)) {
      throw new ForbiddenException('Invoice evidence is restricted to the owner and trader');
    }
    const entityType = optionalEnum(input.entityType, ENTITY_TYPES, 'Entity type');
    const entityId = input.entityId === undefined || input.entityId === null || input.entityId === ''
      ? null
      : requireUuid(input.entityId, 'Entity id');
    if ((entityType === null) !== (entityId === null)) {
      throw new BadRequestException('Entity type and entity id must be provided together');
    }
    const supplierPaperwork = SUPPLIER_PAPERWORK.has(purpose);
    if (supplierPaperwork && (entityType !== 'receipt' || !entityId)) {
      throw new BadRequestException('Supplier paperwork must link to a receipt');
    }
    const takenAt = optionalTimestamp(input.takenAt);
    if (!file || !file.buffer || file.buffer.length === 0) throw new BadRequestException('A file is required');
    if (file.buffer.length > this.config.storage.maxUploadBytes) {
      throw new PayloadTooLargeException('File exceeds the configured upload limit');
    }
    const contentType = file.mimetype || 'application/octet-stream';
    if (!ALLOWED_CONTENT_TYPES.has(contentType)) {
      throw new BadRequestException('Unsupported file type; upload photos, PDF, Excel, or CSV evidence');
    }
    if (['carton_label', 'customer_mark'].includes(purpose) &&
        (!contentType.startsWith('image/') || !entityId || !['receipt','receipt_line'].includes(entityType!))) {
      throw new BadRequestException('Attach this image to its receipt or goods row');
    }
    if (supplierPaperwork && !contentType.startsWith('image/')) {
      throw new BadRequestException('Supplier paperwork must be a supported photo');
    }
    const sha256 = createHash('sha256').update(file.buffer).digest('hex');

    if (entityType === 'receipt' || entityType === 'receipt_line') {
      // Commit the binding before touching storage. Only a successfully stored file fulfills an issue.
      await this.database.withTenant(user.tenantId, user.id, async client => {
        const source = supplierPaperwork
          ? await this.assertSupplierReceipt(client, membership, entityId!)
          : await this.assertEntityLink(client, membership, entityType, entityId, purpose);
        if (source === 'customer_delivery') {
          await client.query(
            `INSERT INTO customer_evidence_targets (tenant_id, warehouse_id, upload_id, actor_id, purpose, entity_type, entity_id)
             SELECT $1,$2,$3,$4,$5,$6,$7 WHERE NOT EXISTS (SELECT 1 FROM files WHERE upload_id=$3)
             ON CONFLICT DO NOTHING`, [user.tenantId, membership.warehouseId, uploadId, user.id, purpose, entityType, entityId],
          );
        }
      });
    }
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      // Claim the upload id first so an independent photo retry returns the original record instead of duplicating evidence.
      const id = randomUUID();
      const now = new Date();
      const extension = EXTENSIONS[contentType];
      const objectKey = `${user.tenantId}/${now.getUTCFullYear()}/${String(now.getUTCMonth() + 1).padStart(2, '0')}/${id}${extension}`;
      const provider = this.storage.writeProvider;
      const claimed = await client.query<FileRecord>(
        `INSERT INTO files
           (id, tenant_id, warehouse_id, upload_id, purpose, entity_type, entity_id, provider, object_key,
            original_name, content_type, size_bytes, sha256, taken_at, uploaded_by, created_by)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $15)
         ON CONFLICT (tenant_id, upload_id) DO NOTHING
         RETURNING *`,
        [
          id, user.tenantId, membership.warehouseId, uploadId, purpose, entityType, entityId,
          provider.driver, objectKey, file.originalname ?? null, contentType, file.buffer.length,
          sha256, takenAt, user.id,
        ],
      );
      if (claimed.rowCount === 0) {
        const existing = await client.query<FileRecord>('SELECT * FROM files WHERE upload_id = $1', [uploadId]);
        const row = existing.rows[0];
        if (!row) throw new ConflictException('Upload id is already recorded');
        const privateRetry = supplierPaperwork || SUPPLIER_PAPERWORK.has(row.purpose);
        if (row.uploaded_by !== user.id || row.purpose !== purpose || row.entity_type !== entityType || row.entity_id !== entityId) {
          throw new ConflictException('Upload ID belongs to a different uploader or evidence target');
        }
        if (row.warehouse_id !== membership.warehouseId || row.sha256 !== sha256 || (privateRetry && (
          row.uploaded_by !== user.id || row.purpose !== purpose || row.entity_type !== entityType ||
          row.entity_id !== entityId || row.content_type !== contentType ||
          row.original_name !== (file.originalname ?? null) || row.taken_at?.getTime() !== takenAt?.getTime()
        ))) {
          throw new ConflictException('Upload id is already recorded for a different file');
        }
        return uploadResponse(row, membership);
      }

      const row = claimed.rows[0];
      if (entityType !== 'receipt' && entityType !== 'receipt_line') await this.assertEntityLink(client, membership, entityType, entityId, purpose);
      // A failed storage write rolls back the claim so the worker can retry the same upload id.
      if (membership.role === 'worker' && (purpose === 'delivery_note' || purpose === 'supplier_invoice')) {
        await this.notices.workerDocument(client, row.id);
      }
      await provider.put(objectKey, file.buffer, contentType);
      await recordAudit(client, {
        tenantId: user.tenantId,
        userId: user.id,
        warehouseId: membership.warehouseId,
        entity: 'file',
        entityId: row.id,
        action: 'file.upload',
        after: toResponse(row),
      });
      return uploadResponse(row, membership);
    });
  }

  async list(membership: WarehouseAccess, query: Record<string, string>) {
    const entityType = optionalEnum(query.entityType, ENTITY_TYPES, 'Entity type');
    const entityId = query.entityId ? requireUuid(query.entityId, 'Entity id') : null;
    if ((entityType === null) !== (entityId === null)) {
      throw new BadRequestException('Entity type and entity id must be provided together');
    }
    const purpose = query.purpose ? optionalEnum(query.purpose, PURPOSES, 'Purpose') : null;
    if (purpose && OFFICE_ONLY_DOWNLOADS.has(purpose) && !isOfficeRole(membership.role)) {
      throw new ForbiddenException('Invoice evidence is restricted to the owner and trader');
    }
    const dispatchId = query.dispatchId === undefined ? null : requireUuid(query.dispatchId, 'Dispatch id');
    if (dispatchId && !isOfficeRole(membership.role)) throw new ForbiddenException('Supplier paperwork is restricted to office staff');
    if (dispatchId && (entityType || (purpose && !SUPPLIER_PAPERWORK.has(purpose)))) {
      throw new BadRequestException('Shipment lookup supports supplier paperwork only');
    }
    return this.database.withTenant(membership.tenantId, membership.userId, async (client) => {
      const clauses = ['warehouse_id = $1'];
      const params: unknown[] = [membership.warehouseId];
      if (!isOfficeRole(membership.role)) {
        params.push([...OFFICE_ONLY_DOWNLOADS]);
        clauses.push(`purpose <> ALL($${params.length})`);
        params.push(membership.userId);
        clauses.push(`(purpose <> 'delivery_note' OR uploaded_by = $${params.length})`);
        clauses.push(`(purpose <> ALL($${params.length + 1}) OR uploaded_by = $${params.length} OR EXISTS (
          SELECT 1 FROM receipts r WHERE r.id = CASE
            WHEN entity_type = 'receipt' THEN entity_id
            WHEN entity_type = 'receipt_line' THEN (SELECT line.receipt_id FROM receipt_lines line WHERE line.id = entity_id)
          END AND r.received_by = $${params.length}))`);
        params.push([...GOODS_PHOTOS]);
      }
      if (dispatchId) {
        const dispatch = await client.query('SELECT 1 FROM dispatches WHERE id = $1 AND warehouse_id = $2',
          [dispatchId, membership.warehouseId]);
        if (!dispatch.rowCount) throw new NotFoundException('Dispatch not found in this warehouse');
        params.push([...SUPPLIER_PAPERWORK], dispatchId);
        clauses.push(`purpose = ANY($${params.length - 1}) AND entity_type = 'receipt' AND EXISTS (
          SELECT 1 FROM dispatch_lines line
          JOIN dispatch_allocations allocation ON allocation.dispatch_line_id = line.id
          JOIN receipt_lines received ON received.id = allocation.receipt_line_id
          WHERE line.dispatch_id = $${params.length} AND received.receipt_id = files.entity_id
        )`);
      }
      if (entityType && entityId) {
        params.push(entityType, entityId);
        clauses.push(`entity_type = $${params.length - 1} AND entity_id = $${params.length}`);
      }
      if (purpose) {
        params.push(purpose);
        clauses.push(`purpose = $${params.length}`);
      }
      const result = await client.query<FileRecord>(
        `SELECT * FROM files WHERE ${clauses.join(' AND ')} ORDER BY created_at DESC, id DESC LIMIT 200`,
        params,
      );
      return { warehouseId: membership.warehouseId, files: result.rows.map(toResponse) };
    });
  }

  async getMetadata(user: AuthenticatedUser, id: string) {
    const { row } = await this.authorizedFile(user, id);
    return toResponse(row);
  }

  async download(user: AuthenticatedUser, id: string): Promise<{ row: FileRecord; stream: Readable }> {
    const { row } = await this.authorizedFile(user, id);
    const stream = await this.storage.providerFor(row.provider).get(row.object_key);
    return { row, stream };
  }

  private async authorizedFile(user: AuthenticatedUser, id: string) {
    const fileId = requireUuid(id, 'File id');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = await client.query<FileRecord>('SELECT * FROM files WHERE id = $1', [fileId]);
      const row = result.rows[0];
      if (!row) throw new NotFoundException('File not found');
      const membership = await this.tenancy.findWarehouseAccess(user.id, row.warehouse_id, user.tenantId);
      if (!membership) throw new ForbiddenException('Warehouse access denied');
      if (OFFICE_ONLY_DOWNLOADS.has(row.purpose) && !isOfficeRole(membership.role)) {
        throw new ForbiddenException('Invoice evidence is restricted to the owner and trader');
      }
      if (row.purpose === 'delivery_note' && !isOfficeRole(user.role) && row.uploaded_by !== user.id) {
        throw new NotFoundException('File not found');
      }
      if (GOODS_PHOTOS.has(row.purpose) && !isOfficeRole(membership.role) && row.uploaded_by !== user.id) {
        const own = await client.query(
          `SELECT 1 FROM receipts r WHERE r.received_by = $1 AND r.id = CASE
             WHEN $2 = 'receipt' THEN $3::uuid
             WHEN $2 = 'receipt_line' THEN (SELECT line.receipt_id FROM receipt_lines line WHERE line.id = $3::uuid)
           END`, [user.id, row.entity_type, row.entity_id],
        );
        if (!own.rowCount) throw new NotFoundException('File not found');
      }
      return { row };
    });
  }

  private async assertSupplierReceipt(client: PoolClient, membership: WarehouseAccess, receiptId: string) {
    const receipt = await client.query(
      `SELECT source FROM receipts WHERE id = $1 AND warehouse_id = $2 AND status IN ('held', 'confirmed')
       AND ($3::boolean OR received_by = $4)`, [receiptId, membership.warehouseId, isOfficeRole(membership.role), membership.userId],
    );
    if (!receipt.rowCount) throw new NotFoundException('Linked receipt is unavailable for supplier paperwork');
    return receipt.rows[0].source as string;
  }

  private async assertEntityLink(
    client: PoolClient,
    membership: WarehouseAccess,
    entityType: string | null,
    entityId: string | null,
    purpose: string,
  ) {
    const warehouseId = membership.warehouseId;
    if (!entityType || !entityId) return;
    if (entityType === 'receipt') {
      const found = await client.query(`SELECT source FROM receipts WHERE id = $1 AND warehouse_id = $2
        AND (source <> 'customer_delivery' OR $3 OR received_by = $4)`, [entityId, warehouseId, isOfficeRole(membership.role), membership.userId]);
      if (found.rows[0]?.source === 'customer_delivery' && !GOODS_PHOTOS.has(purpose)) throw new BadRequestException('Choose a receipt evidence purpose');
      if (found.rowCount === 0) throw new NotFoundException('Linked receipt not found in this warehouse');
      return found.rows[0].source as string;
    } else if (entityType === 'receipt_line') {
      const found = await client.query(
        `SELECT r.source FROM receipt_lines rl JOIN receipts r ON r.id = rl.receipt_id
         WHERE rl.id = $1 AND r.warehouse_id = $2 AND (r.source <> 'customer_delivery' OR $3 OR r.received_by = $4)`,
        [entityId, warehouseId, isOfficeRole(membership.role), membership.userId],
      );
      if (found.rows[0]?.source === 'customer_delivery' && !GOODS_PHOTOS.has(purpose)) throw new BadRequestException('Choose a receipt evidence purpose');
      if (found.rowCount === 0) throw new NotFoundException('Linked receipt line not found in this warehouse');
      return found.rows[0].source as string;
    } else if (entityType === 'order') {
      const found = await client.query('SELECT id FROM orders WHERE id = $1 AND warehouse_id = $2', [entityId, warehouseId]);
      if (found.rowCount === 0) throw new NotFoundException('Linked order not found in this warehouse');
    } else if (entityType === 'adjustment') {
      const found = await client.query('SELECT id FROM stock_adjustments WHERE id = $1 AND warehouse_id = $2', [entityId, warehouseId]);
      if (found.rowCount === 0) throw new NotFoundException('Linked adjustment not found in this warehouse');
    } else if (entityType === 'expense') {
      const found = await client.query('SELECT id,order_id FROM expenses WHERE id = $1 AND warehouse_id = $2 AND deleted_at IS NULL', [entityId, warehouseId]);
      if (found.rowCount === 0) throw new NotFoundException('Linked expense not found in this warehouse');
      await lockOrderExpenseSets(client, [found.rows[0].order_id], 'write');
      const current = await client.query('SELECT 1 FROM expenses WHERE id=$1 AND warehouse_id=$2 AND order_id IS NOT DISTINCT FROM $3 AND deleted_at IS NULL', [entityId,warehouseId,found.rows[0].order_id]);
      if (!current.rowCount) throw new ConflictException('Expense order changed; retry the attachment');
    } else if (entityType === 'import') {
      const found = await client.query('SELECT id FROM invoice_imports WHERE id = $1 AND warehouse_id = $2', [entityId, warehouseId]);
      if (found.rowCount === 0) throw new NotFoundException('Linked import not found in this warehouse');
    }
  }
}

function uploadResponse(row: FileRecord, membership: WarehouseAccess) {
  if (SUPPLIER_PAPERWORK.has(row.purpose) && !isOfficeRole(membership.role)) {
    return {
      id: row.id, warehouseId: row.warehouse_id, uploadId: row.upload_id, purpose: row.purpose,
      entityType: row.entity_type, entityId: row.entity_id, contentType: row.content_type,
    };
  }
  return toResponse(row);
}

function toResponse(row: FileRecord) {
  return {
    id: row.id,
    warehouseId: row.warehouse_id,
    uploadId: row.upload_id,
    purpose: row.purpose,
    entityType: row.entity_type,
    entityId: row.entity_id,
    provider: row.provider,
    originalName: row.original_name,
    contentType: row.content_type,
    sizeBytes: Number(row.size_bytes),
    sha256: row.sha256,
    takenAt: row.taken_at instanceof Date ? row.taken_at.toISOString() : row.taken_at,
    uploadedBy: row.uploaded_by,
    createdAt: row.created_at instanceof Date ? row.created_at.toISOString() : row.created_at,
  };
}

function requireUuid(value: unknown, label: string): string {
  if (!isUuid(value)) throw new BadRequestException(`${label} is required and must be a UUID`);
  return value.toLowerCase();
}

function optionalEnum<T extends string>(value: unknown, allowed: readonly T[], label: string): T | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string' || !(allowed as readonly string[]).includes(value)) {
    throw new BadRequestException(`${label} must be one of ${allowed.join(', ')}`);
  }
  return value as T;
}

function optionalTimestamp(value: unknown): Date | null {
  if (value === undefined || value === null || value === '') return null;
  if (typeof value !== 'string') throw new BadRequestException('Taken at must be an ISO timestamp');
  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) throw new BadRequestException('Taken at must be an ISO timestamp');
  return parsed;
}
