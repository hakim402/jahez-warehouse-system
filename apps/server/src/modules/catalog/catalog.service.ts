import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { DatabaseError, type PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { recordAudit } from '../../platform/audit';
import { catalogPhotoPath, readProductPhoto, saveProductPhoto, validateProductPhoto, type CatalogPhoto } from './product-photo';
import { lockCatalog, moveToTrash } from '../trash/trash-store';
import { AuthenticatedUser, isUuid } from '../tenancy/types';

interface PartyRow {
  id: string;
  tenant_id: string;
  name: string;
  name_cn: string | null;
  type: 'customer' | 'supplier';
  shipping_mark: string | null;
  phone: string | null;
  email: string | null;
  address: string | null;
  default_whatsapp_number: string | null;
  contact_person: string | null;
  wechat_id: string | null;
  photo_url: string | null;
}

interface ProductRow {
  id: string;
  tenant_id: string;
  name_ar: string | null;
  name_en: string | null;
  name_cn: string | null;
  model_no: string | null;
  photo_url: string | null;
  sku: string | null;
}

function optionalText(value: unknown): string | null | undefined {
  if (value === undefined) return undefined;
  if (value === null || value === '') return null;
  if (typeof value !== 'string') throw new BadRequestException('Invalid text field');
  return value.trim();
}

function requiredText(value: unknown, label: string): string {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new BadRequestException(`${label} is required`);
  }
  return value.trim();
}

function partyContacts(type: PartyRow['type'], input: Record<string, unknown>, before?: PartyRow) {
  const defaults = before?.type === type ? before : undefined;
  const number = optionalText(input.defaultWhatsAppNumber);
  const email = optionalText(input.email);
  const contact = optionalText(input.contactPerson);
  const wechat = optionalText(input.wechatId);
  if (number && !/^\+[1-9]\d{6,14}$/.test(number)) {
    throw new BadRequestException('The WhatsApp number must use international E.164 format');
  }
  if (email && (email.length > 254 || !/^[^\s@,;<>]+@[^\s@,;<>]+\.[^\s@,;<>]+$/.test(email))) {
    throw new BadRequestException('Enter a valid email address');
  }
  if (type !== 'supplier' && (contact || wechat)) {
    throw new BadRequestException('Contact person and WeChat ID are only available for suppliers');
  }
  return [
    number === undefined ? before?.default_whatsapp_number ?? null : number || null,
    contact === undefined ? defaults?.contact_person ?? null : contact || null,
    wechat === undefined ? defaults?.wechat_id ?? null : wechat || null,
    email === undefined ? before?.email ?? null : email || null,
  ];
}

export function catalogProductFields(input: Record<string, unknown>) {
  const text = (value: unknown) => {
    const result = optionalText(value) ?? null;
    if (result && (result.length > 2000 || result.includes('\0'))) throw new BadRequestException('Invalid product text');
    return result;
  };
  const fields = { nameAr: text(input.nameAr), nameEn: text(input.nameEn), nameCn: text(input.nameCn),
    modelNo: text(input.modelNo), sku: productSku(input.sku) };
  if (!fields.nameAr && !fields.nameEn && !fields.nameCn) throw new BadRequestException('At least one product name is required');
  return fields;
}

export async function createCatalogProduct(
  client: PoolClient, user: AuthenticatedUser, fields: ReturnType<typeof catalogProductFields>, photoUrl: string | null = null,
) {
  await lockCatalog(client, user.tenantId);
  let product: ProductRow;
  try {
    const inserted = await client.query<ProductRow>(
      `INSERT INTO products (tenant_id, name_ar, name_en, name_cn, model_no, photo_url, sku, created_by)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
      [user.tenantId, fields.nameAr, fields.nameEn, fields.nameCn, fields.modelNo, photoUrl, fields.sku, user.id],
    );
    product = inserted.rows[0];
  } catch (error) { productWriteError(error); }
  await recordAudit(client, { tenantId: user.tenantId, userId: user.id, entity: 'product',
    entityId: product.id, action: 'product.create', after: product });
  return toProduct(product);
}

function productSku(value: unknown) {
  const sku = optionalText(value) || null;
  if (sku && (sku.length > 128 || sku.includes('\0'))) throw new BadRequestException('SKU must be 128 characters or fewer without null characters');
  return sku;
}

function productWriteError(error: unknown): never {
  if (error instanceof DatabaseError && error.code === '23505' && error.constraint === 'products_tenant_sku_unique') {
    throw new ConflictException({ code: 'PRODUCT_SKU_EXISTS', message: 'This SKU is already in use' });
  }
  throw error;
}

@Injectable()
export class CatalogService {
  constructor(private readonly database: DatabaseService) {}

  async createParty(user: AuthenticatedUser, input: Record<string, unknown>, file?: Express.Multer.File) {
    const name = requiredText(input.name, 'Party name');
    if (input.type !== 'customer' && input.type !== 'supplier') {
      throw new BadRequestException('Party type must be customer or supplier');
    }
    const nameCn = optionalText(input.nameCn) ?? null;
    const shippingMark = optionalText(input.shippingMark) ?? null;
    const phone = optionalText(input.phone) ?? null;
    const address = optionalText(input.address) ?? null;
    const contacts = partyContacts(input.type, input);
    const photo = file ? await validateProductPhoto(file.buffer) : undefined;
    const link = externalPhotoUrl(input.photoUrl);

    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      await lockCatalog(client, user.tenantId);
      const photoUrl = photo ? await saveProductPhoto(client, user.tenantId, photo) : link;
      const inserted = await client.query<PartyRow>(
        `INSERT INTO parties (tenant_id, name, name_cn, type, shipping_mark, phone, address,
                              default_whatsapp_number, contact_person, wechat_id, email, photo_url, created_by)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
         RETURNING *`,
        [user.tenantId, name, nameCn, input.type, shippingMark, phone, address, ...contacts, photoUrl, user.id],
      );
      const party = inserted.rows[0];
      await recordAudit(client, {
        tenantId: user.tenantId,
        userId: user.id,
        entity: 'party',
        entityId: party.id,
        action: 'party.create',
        after: party,
      });
      return toParty(party);
    });
  }

  async listParties(user: AuthenticatedUser, type?: unknown) {
    if (type !== undefined && type !== 'customer' && type !== 'supplier') {
      throw new BadRequestException('Party type must be customer or supplier');
    }
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = type
        ? await client.query<PartyRow>('SELECT * FROM parties WHERE type = $1 ORDER BY name', [type])
        : await client.query<PartyRow>('SELECT * FROM parties ORDER BY name');
      return result.rows.map(toParty);
    });
  }

  async getParty(user: AuthenticatedUser, id: string) {
    if (!isUuid(id)) throw new BadRequestException('Malformed party id');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = await client.query<PartyRow>('SELECT * FROM parties WHERE id = $1', [id]);
      const party = result.rows[0];
      if (!party) throw new NotFoundException('Party not found');
      return toParty(party);
    });
  }

  async updateParty(user: AuthenticatedUser, id: string, input: Record<string, unknown>, file?: Express.Multer.File) {
    if (!isUuid(id)) throw new BadRequestException('Malformed party id');
    const photo = file ? await validateProductPhoto(file.buffer) : undefined;
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      await lockCatalog(client, user.tenantId);
      const existing = await client.query<PartyRow>('SELECT * FROM parties WHERE id = $1 FOR UPDATE', [id]);
      const before = existing.rows[0];
      if (!before) throw new NotFoundException('Party not found');

      const name = input.name === undefined ? before.name : requiredText(input.name, 'Party name');
      const type = input.type === undefined ? before.type : input.type;
      if (type !== 'customer' && type !== 'supplier') {
        throw new BadRequestException('Party type must be customer or supplier');
      }
      const nameCn = input.nameCn === undefined ? before.name_cn : optionalText(input.nameCn);
      const shippingMark = input.shippingMark === undefined ? before.shipping_mark : optionalText(input.shippingMark);
      const phone = input.phone === undefined ? before.phone : optionalText(input.phone);
      const address = input.address === undefined ? before.address : optionalText(input.address);
      const contacts = partyContacts(type, input, before);
      const photoUrl = await updateCatalogPhoto(client, user, {
        before, kind: 'party_photo', name: before.name, photo, value: input.photoUrl,
      });

      let after: PartyRow;
      try {
        const updated = await client.query<PartyRow>(
          `UPDATE parties SET name = $1, name_cn = $2, type = $3, shipping_mark = $4, phone = $5, address = $6,
                              default_whatsapp_number = $7, contact_person = $8, wechat_id = $9, email = $10, photo_url = $11
           WHERE id = $12 RETURNING *`,
          [name, nameCn, type, shippingMark, phone, address, ...contacts, photoUrl, id],
        );
        after = updated.rows[0];
      } catch (error) {
        if (
          error instanceof DatabaseError && error.code === '23503' &&
          (error.constraint === 'orders_customer_party_fk' || error.constraint === 'orders_supplier_party_fk')
        ) {
          throw new ConflictException('Party type cannot change while referenced by an order');
        }
        throw error;
      }
      await recordAudit(client, {
        tenantId: user.tenantId,
        userId: user.id,
        entity: 'party',
        entityId: id,
        action: 'party.update',
        before,
        after,
      });
      return toParty(after);
    });
  }

  async createProduct(user: AuthenticatedUser, input: Record<string, unknown>, file?: Express.Multer.File) {
    const fields = catalogProductFields(input);
    const photo = file ? await validateProductPhoto(file.buffer) : undefined;
    const link = externalPhotoUrl(input.photoUrl);

    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      await lockCatalog(client, user.tenantId);
      const photoUrl = photo ? await saveProductPhoto(client, user.tenantId, photo) : link;
      return createCatalogProduct(client, user, fields, photoUrl);
    }).catch(productWriteError);
  }

  async getProductPhoto(user: AuthenticatedUser, digest: string) {
    const photo = await this.database.withTenant(user.tenantId, user.id, client => readProductPhoto(client, digest));
    if (!photo) throw new NotFoundException('Product photo not found');
    return photo;
  }

  async listProducts(user: AuthenticatedUser) {
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = await client.query<ProductRow>('SELECT * FROM products ORDER BY created_at');
      return result.rows.map(toProduct);
    });
  }

  async getProduct(user: AuthenticatedUser, id: string) {
    if (!isUuid(id)) throw new BadRequestException('Malformed product id');
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const result = await client.query<ProductRow>('SELECT * FROM products WHERE id = $1', [id]);
      const product = result.rows[0];
      if (!product) throw new NotFoundException('Product not found');
      return toProduct(product);
    });
  }

  async deleteRecord(user: AuthenticatedUser, id: string, entity: 'product' | 'party') {
    if (user.role !== 'owner') throw new ForbiddenException('Only owners can delete catalog records');
    if (!isUuid(id)) throw new BadRequestException('Malformed catalog record ID');
    try {
      await this.database.withTenant(user.tenantId, user.id, async client => {
        await lockCatalog(client, user.tenantId);
        const table = entity === 'product' ? 'products' : 'parties';
        const { rows: [before] } = await client.query(`DELETE FROM ${table} WHERE id = $1 AND tenant_id = $2 RETURNING *`, [id, user.tenantId]);
        if (!before) throw new NotFoundException('Catalog record not found');
        const kind = entity === 'product' ? 'product' : before.type as PartyRow['type'];
        const name = entity === 'product' ? productLabel(before as ProductRow) : before.name;
        await moveToTrash(client, user, kind, id, name, before);
        await recordAudit(client, {
          tenantId: user.tenantId, userId: user.id, entity, entityId: id, action: entity + '.delete',
        });
      });
    } catch (error) {
      if (error instanceof DatabaseError && error.code === '23503') {
        throw new ConflictException('This catalog record is used by another record');
      }
      throw error;
    }
  }

  async updateProduct(user: AuthenticatedUser, id: string, input: Record<string, unknown>, file?: Express.Multer.File) {
    if (!isUuid(id)) throw new BadRequestException('Malformed product id');
    const photo = file ? await validateProductPhoto(file.buffer) : undefined;
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      await lockCatalog(client, user.tenantId);
      const existing = await client.query<ProductRow>('SELECT * FROM products WHERE id = $1 FOR UPDATE', [id]);
      const before = existing.rows[0];
      if (!before) throw new NotFoundException('Product not found');

      const nameAr = input.nameAr === undefined ? before.name_ar : optionalText(input.nameAr);
      const nameEn = input.nameEn === undefined ? before.name_en : optionalText(input.nameEn);
      const nameCn = input.nameCn === undefined ? before.name_cn : optionalText(input.nameCn);
      if (!nameAr && !nameEn && !nameCn) {
        throw new BadRequestException('At least one product name is required');
      }
      const modelNo = input.modelNo === undefined ? before.model_no : optionalText(input.modelNo);
      const sku = input.sku === undefined ? before.sku : productSku(input.sku);
      const photoUrl = await updateCatalogPhoto(client, user, {
        before, kind: 'product_photo', name: productLabel(before), photo, value: input.photoUrl,
      });

      const updated = await client.query<ProductRow>(
        `UPDATE products SET name_ar = $1, name_en = $2, name_cn = $3, model_no = $4, photo_url = $5, sku = $6
         WHERE id = $7 RETURNING *`,
        [nameAr, nameEn, nameCn, modelNo, photoUrl, sku, id],
      );
      const after = updated.rows[0];
      await recordAudit(client, {
        tenantId: user.tenantId,
        userId: user.id,
        entity: 'product',
        entityId: id,
        action: 'product.update',
        before,
        after,
      });
      return toProduct(after);
    }).catch(productWriteError);
  }
}

function productLabel(product: ProductRow) {
  return product.name_en || product.name_ar || product.name_cn || product.model_no || product.id;
}

function externalPhotoUrl(value: unknown) {
  const url = optionalText(value) ?? null;
  if (url?.startsWith(catalogPhotoPath)) throw new BadRequestException('Upload a file to set a catalog photo');
  return url;
}

async function updateCatalogPhoto(client: PoolClient, user: AuthenticatedUser, { before, kind, name, photo, value }: {
  before: { id: string; photo_url: string | null };
  kind: 'product_photo' | 'party_photo';
  name: string;
  photo?: CatalogPhoto;
  value: unknown;
}) {
  let photoUrl = before.photo_url;
  if (photo) photoUrl = await saveProductPhoto(client, user.tenantId, photo);
  else if (value !== undefined && value !== before.photo_url) photoUrl = externalPhotoUrl(value);
  if (before.photo_url && photoUrl !== before.photo_url) {
    await moveToTrash(client, user, kind, before.id, name, { photo_url: before.photo_url });
  }
  return photoUrl;
}

function toParty(row: PartyRow) {
  return {
    id: row.id,
    tenantId: row.tenant_id,
    name: row.name,
    nameCn: row.name_cn,
    type: row.type,
    shippingMark: row.shipping_mark,
    phone: row.phone,
    email: row.email,
    address: row.address,
    defaultWhatsAppNumber: row.default_whatsapp_number,
    contactPerson: row.contact_person,
    wechatId: row.wechat_id,
    photoUrl: row.photo_url,
  };
}

function toProduct(row: ProductRow) {
  return {
    id: row.id,
    tenantId: row.tenant_id,
    nameAr: row.name_ar,
    nameEn: row.name_en,
    nameCn: row.name_cn,
    modelNo: row.model_no,
    photoUrl: row.photo_url,
    sku: row.sku,
  };
}
