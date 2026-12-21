import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { JobsService } from '../jobs/jobs.service';
import { TenancyService } from '../tenancy/tenancy.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { INVOICE_EXTRACTION_QUEUE } from './ingestion.types';

const DELIVERY_NOTE_CONTENT_TYPES = ['image/jpeg', 'image/png', 'image/webp'];

export function isDeliveryNoteSource(file: { purpose: string; entityType: string | null; entityId: string | null; contentType: string }) {
  return file.purpose === 'delivery_note' && file.entityType === null && file.entityId === null &&
    DELIVERY_NOTE_CONTENT_TYPES.includes(file.contentType);
}

interface DeliveryNoteRow {
  file_id: string;
  delivery_note_closed: boolean;
  warehouse_id: string;
  original_name: string | null;
  created_at: Date;
  import_id: string | null;
  import_status: 'queued' | 'processing' | 'draft' | 'failed' | 'committed' | 'retake_requested' | null;
  order_id: string | null;
  order_no: string | null;
  order_status: string | null;
}

const NOTE_ROWS = `
  SELECT f.id AS file_id, f.delivery_note_closed, f.warehouse_id, f.original_name, f.created_at,
         i.id AS import_id, i.status AS import_status,
         o.id AS order_id, o.order_no, o.status AS order_status
  FROM files f
  LEFT JOIN invoice_imports i ON i.tenant_id = f.tenant_id AND i.warehouse_id = f.warehouse_id
    AND i.source_type = 'delivery_note' AND i.source_file_id = f.id
  LEFT JOIN orders o ON o.tenant_id = f.tenant_id AND o.warehouse_id = f.warehouse_id
    AND i.status = 'committed' AND o.id = i.committed_entity_id
  WHERE f.tenant_id = $1 AND f.purpose = 'delivery_note' AND f.entity_type IS NULL AND f.entity_id IS NULL
    AND f.content_type = ANY($2::text[]) AND ($3::uuid IS NULL OR f.uploaded_by = $3)`;

@Injectable()
export class DeliveryNotesService {
  constructor(
    private readonly database: DatabaseService,
    private readonly tenancy: TenancyService,
    private readonly jobs: JobsService,
  ) {}

  async list(user: AuthenticatedUser, warehouseId: unknown) {
    const warehouse = requireId(warehouseId, 'Warehouse id');
    if (!await this.tenancy.findWarehouseAccess(user.id, warehouse, user.tenantId)) {
      throw new ForbiddenException('Warehouse access denied');
    }
    const office = isOfficeRole(user.role);
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const notes = await client.query<DeliveryNoteRow>(
        `${NOTE_ROWS} AND f.warehouse_id = $4 ORDER BY f.created_at DESC, f.id DESC LIMIT 100`,
        [...noteParams(user), warehouse],
      );
      return { warehouseId: warehouse, deliveryNotes: notes.rows.map((note) => toStatus(note, office)) };
    });
  }

  async get(user: AuthenticatedUser, id: string) {
    const fileId = requireId(id, 'Delivery note file id');
    return this.database.withTenant(user.tenantId, user.id, async (client) =>
      toStatus(await loadNote(client, user, fileId), isOfficeRole(user.role)),
    );
  }

  async extract(user: AuthenticatedUser, id: string, retryFailed: boolean) {
    const fileId = requireId(id, 'Delivery note file id');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const note = await loadNote(client, user, fileId);
      if (note.delivery_note_closed) return toStatus(note, isOfficeRole(user.role));
      const { rows: created } = await client.query<{ id: string; version: number }>(
        `INSERT INTO invoice_imports
           (tenant_id, warehouse_id, kind, source_type, source_file_id, requested_by, created_by)
         VALUES ($1, $2, 'purchase', 'delivery_note', $3, $4, $4)
         ON CONFLICT (tenant_id, source_file_id) WHERE source_type = 'delivery_note' DO NOTHING
         RETURNING id, version`,
        [user.tenantId, note.warehouse_id, fileId, user.id],
      );
      let attempt = created[0];
      if (!attempt && retryFailed) {
        const updated = await client.query<{ id: string; version: number }>(
          `UPDATE invoice_imports SET status = 'queued', error = NULL, version = version + 1
           WHERE tenant_id = $1 AND warehouse_id = $2 AND source_file_id = $3
             AND source_type = 'delivery_note' AND status = 'failed'
           RETURNING id, version`,
          [user.tenantId, note.warehouse_id, fileId],
        );
        attempt = updated.rows[0];
      }
      if (attempt) {
        // A failed enqueue rolls back the intake; the already saved file can safely be replayed.
        try {
          await this.jobs.send(INVOICE_EXTRACTION_QUEUE, {
            importId: attempt.id, tenantId: user.tenantId, requestedBy: user.id, version: attempt.version,
          }, `${attempt.id}:${attempt.version}`, client);
        } catch {
          throw new ServiceUnavailableException('Delivery note extraction could not be queued');
        }
        await recordAudit(client, {
          tenantId: user.tenantId, userId: user.id, warehouseId: note.warehouse_id,
          entity: 'import', entityId: attempt.id,
          action: attempt.version === 1 ? 'delivery_note.extraction.queued' : 'delivery_note.extraction.retried',
          after: { fileId, version: attempt.version },
        });
      }
      return toStatus(await loadNote(client, user, fileId), isOfficeRole(user.role));
    });
  }

  async requestRetake(user: AuthenticatedUser, id: string) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException('Only the office can request a retake');
    const fileId = requireId(id, 'Delivery note file id');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const note = await loadNote(client, user, fileId);
      const updated = await client.query<{ id: string }>(
        `UPDATE invoice_imports SET status = 'retake_requested', error = NULL
         WHERE id = $1 AND source_type = 'delivery_note' AND status IN ('draft', 'failed') RETURNING id`,
        [note.import_id],
      );
      const current = await loadNote(client, user, fileId);
      if (current.import_status !== 'retake_requested') {
        throw new ConflictException('A retake can be requested for a note in review or after failed extraction');
      }
      if (updated.rows[0]) {
        await recordAudit(client, {
          tenantId: user.tenantId, userId: user.id, warehouseId: note.warehouse_id,
          entity: 'import', entityId: updated.rows[0].id, action: 'delivery_note.retake.requested', after: { fileId },
        });
      }
      return toStatus(current, true);
    });
  }
}

function noteParams(user: AuthenticatedUser) {
  return [user.tenantId, DELIVERY_NOTE_CONTENT_TYPES, isOfficeRole(user.role) ? null : user.id];
}

async function loadNote(client: PoolClient, user: AuthenticatedUser, id: string) {
  const result = await client.query<DeliveryNoteRow>(
    `${NOTE_ROWS} AND f.id = $4 AND public.app_has_warehouse_access(f.warehouse_id)`,
    [...noteParams(user), id],
  );
  if (!result.rows[0]) throw new NotFoundException('Delivery note not found');
  return result.rows[0];
}

function toStatus(note: DeliveryNoteRow, office: boolean) {
  const ready = note.order_status === 'ready' || note.order_status === 'partly_received';
  const status = note.delivery_note_closed ? 'cancelled' : ready ? 'order_ready'
    : note.order_status === 'received' ? 'received'
    : note.order_status === 'cancelled' ? 'cancelled'
    : note.import_status === 'draft' || note.import_status === 'committed' ? 'waiting_for_review'
    : note.import_status ?? 'uploaded';
  return {
    fileId: note.file_id, warehouseId: note.warehouse_id, status, createdAt: note.created_at.toISOString(),
    order: ready ? { id: note.order_id, orderNo: note.order_no } : null,
    ...(office && { originalName: note.original_name, importId: note.import_id }),
  };
}

function requireId(value: unknown, label: string) {
  if (!isUuid(value)) throw new BadRequestException(`${label} is required and must be a UUID`);
  return value.toLowerCase();
}
