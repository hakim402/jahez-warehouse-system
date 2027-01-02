import { BadRequestException, ConflictException, Injectable, NotFoundException, OnModuleInit } from '@nestjs/common';
import { DatabaseError } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { RealtimeService } from '../realtime/realtime.service';
import { JobsService } from '../jobs/jobs.service';
import { AuthenticatedUser, isUuid } from '../tenancy/types';
import { lockCatalog, trashKinds, type TrashKind } from './trash-store';

const queue = 'trash.expire';
const pageSize = 8;

interface TrashRow {
  id: string;
  kind: TrashKind;
  name: string;
  deletedAt: string;
  expiresAt: string;
}

@Injectable()
export class TrashService implements OnModuleInit {
  constructor(private readonly database: DatabaseService, private readonly jobs: JobsService, private readonly realtime: RealtimeService) {}

  onModuleInit() {
    this.jobs.register(queue, async () => {
      const result = await this.database.query<{ purged: number }>('SELECT purge_expired_trash() AS purged');
      // Continue bounded batches when the queue recovers from downtime.
      if (result.rows[0].purged === 100) await this.jobs.send(queue, {});
    });
    this.jobs.registerSchedule(queue, '* * * * *', {});
  }

  list(user: AuthenticatedUser, { page, kind, search }: { page?: string; kind?: string; search?: string }) {
    const offset = page === undefined ? 0 : (Number(page) - 1) * pageSize;
    if (!Number.isSafeInteger(offset) || offset < 0 || offset > 1_000_000) {
      throw new BadRequestException('Invalid Trash page');
    }
    if (kind !== undefined && !trashKinds.some(value => value === kind)) throw new BadRequestException('Invalid Trash type');
    if (search !== undefined && (typeof search !== 'string' || search.length > 200)) throw new BadRequestException('Invalid Trash search');
    return this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows } = await client.query<TrashRow>(
        `SELECT id, kind, name, deleted_at AS "deletedAt", expires_at AS "expiresAt" FROM system_trash
         WHERE tenant_id = $1 AND expires_at > statement_timestamp()
           AND ($2::text IS NULL OR kind = $2)
           AND ($3::text = '' OR strpos(lower(name), lower($3)) > 0)
         ORDER BY deleted_at DESC, id DESC LIMIT $4 OFFSET $5`,
        [user.tenantId, kind ?? null, search?.trim() ?? '', pageSize + 1, offset],
      );
      return { items: rows.slice(0, pageSize), hasMore: rows.length > pageSize };
    });
  }

  async remove(user: AuthenticatedUser, id: string) {
    if (!isUuid(id)) throw new BadRequestException('Malformed Trash ID');
    await this.database.withTenant(user.tenantId, user.id, async client => {
      const { rows: [item] } = await client.query<{ record_id: string; kind: TrashKind; warehouse_id: string | null }>(
        'SELECT * FROM purge_trash_entry($1)', [id],
      );
      if (!item) throw new NotFoundException('Trash entry is unavailable or has expired');
      await recordAudit(client, {
        tenantId: user.tenantId, userId: user.id, warehouseId: item.warehouse_id ?? undefined,
        entity: 'trash', entityId: item.record_id, action: item.kind + '.permanently_deleted',
      });
    });
  }

  async restore(user: AuthenticatedUser, id: string) {
    if (!isUuid(id)) throw new BadRequestException('Malformed Trash ID');
    try {
      return await this.database.withTenant(user.tenantId, user.id, async client => {
        await lockCatalog(client, user.tenantId);
        const { rows: [expense] } = await client.query<{ expense_id: string; warehouse_id: string; version: number }>(
          'SELECT * FROM restore_expense_from_trash($1)', [id]);
        if (expense) {
          await recordAudit(client, { tenantId:user.tenantId, userId:user.id, warehouseId:expense.warehouse_id,
            entity:'expense', entityId:expense.expense_id, action:'expense.restored', after:{ version:expense.version } });
          this.database.afterCommit(() => this.realtime.publish({ tenantId:user.tenantId, warehouseId:expense.warehouse_id,
            entity:'expense', entityId:expense.expense_id, action:'expense.restored', payload:{ id:expense.expense_id, version:expense.version } }));
          return { id, kind:'expense', recordId:expense.expense_id };
        }
        const restored = await client.query('SELECT restore_invoice_import($1) AS id', [id]);
        if (restored.rows[0].id) {
          const recordId: string = restored.rows[0].id;
          await recordAudit(client, { tenantId: user.tenantId, userId: user.id, entity: 'import', entityId: recordId, action: 'invoice.import.restore' });
          return { id, kind: 'invoice_import', recordId };
        }
        const { rows: [item] } = await client.query<{kind: TrashKind; record_id: string; record_data: Record<string, unknown>}>(
          'DELETE FROM system_trash WHERE id = $1 AND expires_at > statement_timestamp() RETURNING kind, record_id, record_data', [id],
        );
        if (!item) throw new NotFoundException('Trash entry is unavailable or has expired');
        const { kind, record_id: recordId, record_data: snapshot } = item;
        if (kind === 'product') {
          await client.query(
            `INSERT INTO products (id, tenant_id, name_ar, name_en, name_cn, model_no, photo_url, sku, created_at, created_by, version)
             SELECT id, tenant_id, name_ar, name_en, name_cn, model_no, photo_url, sku, created_at, created_by, version
             FROM jsonb_populate_record(NULL::products, $1::jsonb)`, [snapshot],
          );
        } else if (kind === 'expense_category') {
          await client.query(
            `INSERT INTO expense_categories (id, tenant_id, name, name_cn, active, created_at, created_by, version)
             SELECT id, tenant_id, name, name_cn, active, created_at, created_by, version
             FROM jsonb_populate_record(NULL::expense_categories, $1::jsonb)`, [snapshot],
          );
        } else if (kind === 'product_photo' || kind === 'party_photo') {
          const table = kind === 'product_photo' ? 'products' : 'parties';
          const updated = await client.query(
            `UPDATE ${table} SET photo_url = $1 WHERE id = $2 AND photo_url IS NULL`,
            [snapshot.photo_url, recordId],
          );
          if (updated.rowCount !== 1) throw new ConflictException('Restore the catalog record first and clear its current photo');
        } else {
          await client.query(
            `INSERT INTO parties (id, tenant_id, name, name_cn, type, shipping_mark, phone, address,
                                 default_whatsapp_number, contact_person, wechat_id, email, photo_url, created_at, created_by, version)
             SELECT id, tenant_id, name, name_cn, type, shipping_mark, phone, address,
                    default_whatsapp_number, contact_person, wechat_id, email, photo_url, created_at, created_by, version
             FROM jsonb_populate_record(NULL::parties, $1::jsonb)`, [snapshot],
          );
        }
        await recordAudit(client, {
          tenantId: user.tenantId, userId: user.id, entity: kind === 'expense_category' ? 'expense_category' : kind === 'product' || kind === 'product_photo' ? 'product' : 'party',
          entityId: recordId, action: kind + '.restore',
        });
        return { id, kind, recordId };
      });
    } catch (error) {
      if (error instanceof DatabaseError && error.code === '23514') throw new ConflictException('Expense revision is unavailable for restore');
      if (error instanceof DatabaseError && error.code === '23505') {
        throw new ConflictException('A catalog record with this identity already exists');
      }
      throw error;
    }
  }
}
