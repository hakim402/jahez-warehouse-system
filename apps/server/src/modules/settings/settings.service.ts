import { ConflictException, ForbiddenException, Injectable, NotFoundException, BadRequestException } from '@nestjs/common';
import { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { recordAudit } from '../../platform/audit';
import { readOfficeProfilePhoto } from '../auth/office-profile.service';
import { replacePassword, revokeUserSessions } from '../auth/password-write';
import { normalizeSignInEmail } from '../auth/sign-in-email';
import { hashPassword } from '../auth/password';
import { AuthenticatedUser, UserRole } from '../tenancy/types';
import { assignUserWarehouses, createCompanyUser, ensureUserWarehouses } from './user-provisioning';
import * as input from './settings-input';

interface UserRow {
  id: string; name: string; phone: string | null; role: UserRole; active: boolean; version: number; warehouse_ids: string[];
  suggested_sign_in_email: string | null; verified_sign_in_email: string | null; sign_in_email: string | null; has_photo: boolean;
}
const safeColumns = `u.id, u.name, u.phone, u.role, u.active, u.version, u.suggested_sign_in_email, u.verified_sign_in_email,
  u.sign_in_email,
  EXISTS (SELECT 1 FROM office_profile_photos p WHERE p.tenant_id = u.tenant_id AND p.user_id = u.id) AS has_photo,
  ARRAY(SELECT m.warehouse_id FROM memberships m WHERE m.tenant_id = u.tenant_id AND m.user_id = u.id ORDER BY m.warehouse_id) AS warehouse_ids`;
function safeUser(row: UserRow) {
  return { id: row.id, name: row.name, phone: row.phone, role: row.role, active: row.active, version: row.version, warehouseIds: row.warehouse_ids };
}


function managedUser(row: UserRow) {
  return {
    ...safeUser(row), suggestedSignInEmail: row.suggested_sign_in_email,
    signInEmail: row.sign_in_email, hasPhoto: row.has_photo,
  };
}

function signInEmail(value: unknown) {
  if (value === null || value === '' || value === undefined) return null;
  const email = normalizeSignInEmail(value);
  if (!email) throw new BadRequestException('Enter a valid sign-in email');
  return email;
}

function signInPhone(value: unknown) {
  return value === null || value === '' || value === undefined ? null : input.text(value, 'phone', 64);
}

function requireIdentifier(phone: string | null, email: string | null) {
  if (!phone && !email) {
    throw new BadRequestException({ code: 'SIGN_IN_IDENTIFIER_REQUIRED', message: 'Enter a phone number or sign-in email' });
  }
}

function requestedEmail(body: input.SettingsInput) {
  // Keep accepting the field used by the previous Office release.
  return body.signInEmail === undefined ? body.suggestedSignInEmail : body.signInEmail;
}

@Injectable()
export class SettingsService {
  constructor(private readonly database: DatabaseService) {}

  private owner<T>(actor: AuthenticatedUser, mutate: boolean, run: (client: PoolClient) => Promise<T>): Promise<T> {
    if (actor.role !== 'owner') throw new ForbiddenException('Owner access required');
    return this.database.withTenant(actor.tenantId, actor.id, async (client) => {
      // Serialize owner changes; NO KEY UPDATE permits concurrent session/audit foreign-key checks.
      if (mutate) await client.query('SELECT id FROM companies WHERE id = $1 FOR NO KEY UPDATE', [actor.tenantId]);
      const current = await client.query("SELECT id FROM users WHERE id = $1 AND tenant_id = $2 AND active AND role = 'owner'", [actor.id, actor.tenantId]);
      if (!current.rowCount) throw new ForbiddenException('Owner access required');
      try { return await run(client); }
      catch (error) {
        const violation = error as { code?: string; constraint?: string };
        if (violation.code === '23505') {
          if (violation.constraint === 'users_tenant_login_email_idx' || violation.constraint === 'users_tenant_verified_email_idx') {
            throw new ConflictException({ code: 'EMAIL_CONFLICT', message: 'Email already belongs to a company user' });
          }
          throw new ConflictException({ code: 'PHONE_CONFLICT', message: 'Phone already belongs to a company user' });
        }
        throw error;
      }
    });
  }

  listUsers(actor: AuthenticatedUser, query: input.SettingsInput) {
    const search = query.search === undefined || query.search === '' ? '' : input.text(query.search, 'search', 200);
    const role = query.role === undefined || query.role === '' ? null : input.role(query.role);
    if (query.active !== undefined && query.active !== '' && query.active !== 'true' && query.active !== 'false') throw new BadRequestException('Invalid active filter');
    const active = query.active === 'true' ? true : query.active === 'false' ? false : null;
    const cursor = query.cursor ? input.uuid(query.cursor) : null;
    const limit = query.limit === undefined ? 50 : Number(query.limit);
    if (!Number.isInteger(limit) || limit < 1 || limit > 200) throw new BadRequestException('Limit must be 1–200');
    return this.owner(actor, false, async (client) => {
      const result = await client.query<UserRow>(`SELECT ${safeColumns} FROM users u WHERE u.tenant_id = $1
        AND ($2::text = '' OR u.name ILIKE $2 OR u.phone ILIKE $2 OR u.sign_in_email ILIKE $2)
        AND ($3::text IS NULL OR u.role = $3)
        AND ($4::boolean IS NULL OR u.active = $4) AND ($5::uuid IS NULL OR u.id > $5)
        ORDER BY u.id LIMIT $6`, [actor.tenantId, search ? '%' + search.replace(/[\\%_]/g, '\\$&') + '%' : '', role, active, cursor, limit + 1]);
      const rows = result.rows.slice(0, limit);
      return { users: rows.map(managedUser), nextCursor: result.rows.length > limit ? rows.at(-1)!.id : null };
    });
  }

  getUser(actor: AuthenticatedUser, id: string) {
    return this.owner(actor, false, async client => {
      const result = await client.query<UserRow>(`SELECT ${safeColumns} FROM users u WHERE u.id = $1 AND u.tenant_id = $2`, [input.uuid(id), actor.tenantId]);
      if (!result.rows[0]) throw new NotFoundException('User not found');
      return managedUser(result.rows[0]);
    });
  }

  getUserPhoto(actor: AuthenticatedUser, id: string) {
    return this.owner(actor, false, client => readOfficeProfilePhoto(client, actor.tenantId, input.uuid(id)));
  }

  listWarehouses(actor: AuthenticatedUser) {
    return this.owner(actor, false, async (client) => ({ warehouses: (await client.query<{ id: string; name: string; code: string }>(
      'SELECT id, name, code FROM warehouses WHERE tenant_id = $1 ORDER BY name, id', [actor.tenantId])).rows }));
  }

  private async user(client: PoolClient, tenantId: string, id: string, expectedVersion?: unknown) {
    const result = await client.query<UserRow>(`SELECT ${safeColumns} FROM users u WHERE u.id = $1 AND u.tenant_id = $2 FOR UPDATE OF u`, [input.uuid(id), tenantId]);
    const row = result.rows[0];
    if (!row) throw new NotFoundException('User not found');
    if (expectedVersion !== undefined && row.version !== input.version(expectedVersion)) throw new ConflictException({ code: 'STALE_VERSION', message: 'User changed. Reload latest before saving.' });
    return row;
  }
  private async audit(client: PoolClient, actor: AuthenticatedUser, id: string, action: string, before?: unknown, after?: unknown) {
    await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, entity: 'user', entityId: id, action, before, after });
  }
  createUser(actor: AuthenticatedUser, body: input.SettingsInput) {
    const name = input.text(body.name, 'name', 200), phone = signInPhone(body.phone), role = input.role(body.role);
    const ids = input.warehouses(body.warehouseIds), passwordHash = hashPassword(input.password(body.initialPassword));
    const email = signInEmail(requestedEmail(body));
    requireIdentifier(phone, email);
    return this.owner(actor, true, async client => {
      const user = await createCompanyUser(client, actor, { name, phone, role, passwordHash, warehouseIds: ids, email });
      return { user: managedUser(await this.user(client, actor.tenantId, user.id)), sessionsRevoked: false };
    });
  }

  updateUser(actor: AuthenticatedUser, id: string, body: input.SettingsInput) {
    const expected = input.version(body.expectedVersion);
    return this.owner(actor, true, async (client) => {
      const before = await this.user(client, actor.tenantId, id, expected);
      const name = body.name === undefined ? before.name : input.text(body.name, 'name', 200);
      const phone = body.phone === undefined ? before.phone : signInPhone(body.phone);
      const role = body.role === undefined ? before.role : input.role(body.role);
      if (body.active !== undefined && typeof body.active !== 'boolean') throw new BadRequestException('Invalid active status');
      const active = body.active === undefined ? before.active : body.active as boolean;
      const emailInput = requestedEmail(body);
      const email = emailInput === undefined ? before.sign_in_email : signInEmail(emailInput);
      requireIdentifier(phone, email);
      const suggestion = emailInput === undefined ? before.suggested_sign_in_email : null;
      // An owner assignment provides a login identifier. Only the existing proven mailbox stays eligible for recovery.
      const recoveryEmail = role !== 'worker' && email === before.verified_sign_in_email ? before.verified_sign_in_email : null;
      const ids = body.warehouseIds === undefined ? before.warehouse_ids : input.warehouses(body.warehouseIds);
      if (id === actor.id && !active) throw new BadRequestException({ code: 'SELF_DISABLE', message: 'You cannot disable your own account' });
      if (before.active && before.role === 'owner' && (!active || role !== 'owner')) {
        const count = await client.query<{ count: number }>("SELECT count(*)::int AS count FROM users WHERE tenant_id = $1 AND active AND role = 'owner'", [actor.tenantId]);
        if (count.rows[0].count <= 1) throw new ConflictException({ code: 'LAST_OWNER', message: 'Keep at least one active owner' });
      }
      await ensureUserWarehouses(client, actor.tenantId, ids);
      const accessChanged = ids.join(',') !== before.warehouse_ids.join(',');
      await client.query(
        `UPDATE users SET name = $1, phone = $2, role = $3, active = $4, suggested_sign_in_email = $5,
           verified_sign_in_email = $6, sign_in_email = $7,
           worker_sign_in_email = CASE WHEN $3 = 'worker' THEN $7 ELSE NULL END, version = version + 1
         WHERE id = $8 AND tenant_id = $9`,
        [name, phone, role, active, suggestion, recoveryEmail, email, id, actor.tenantId],
      );
      if (accessChanged) {
        await client.query('DELETE FROM memberships WHERE tenant_id = $1 AND user_id = $2', [actor.tenantId, id]);
        await assignUserWarehouses(client, actor, id, ids);
      }
      const sessionsRevoked = accessChanged || role !== before.role || active !== before.active;
      if (sessionsRevoked) await revokeUserSessions(client, actor.tenantId, id);
      const updated = await this.user(client, actor.tenantId, id);
      await this.audit(client, actor, id, 'user.updated', safeUser(before), {
        ...safeUser(updated), ...(email !== before.sign_in_email && { signInEmailChanged: true }),
      });
      return { user: managedUser(updated), sessionsRevoked };
    });
  }

  resetPassword(actor: AuthenticatedUser, id: string, body: input.SettingsInput) {
    const expected = input.version(body.expectedVersion), passwordHash = hashPassword(input.password(body.newPassword));
    return this.owner(actor, true, async (client) => {
      await this.user(client, actor.tenantId, id, expected);
      await replacePassword(client, actor.tenantId, id, passwordHash);
      await this.audit(client, actor, id, 'user.password_reset', undefined, { sessionsRevoked: true });
      return { user: managedUser(await this.user(client, actor.tenantId, id)), sessionsRevoked: true };
    });
  }

  private async tolerances(client: PoolClient, tenantId: string) {
    const result = await client.query<{ cbmTolerancePercent: string; weightTolerancePercent: string; version: number }>(
      'SELECT cbm_tolerance_percent AS "cbmTolerancePercent", weight_tolerance_percent AS "weightTolerancePercent", version FROM companies WHERE id = $1', [tenantId]);
    if (!result.rows[0]) throw new NotFoundException('Company not found');
    return result.rows[0];
  }
  getTolerances(actor: AuthenticatedUser) { return this.owner(actor, false, client => this.tolerances(client, actor.tenantId)); }
  updateTolerances(actor: AuthenticatedUser, body: input.SettingsInput) {
    const cbm = input.percent(body.cbmTolerancePercent), weight = input.percent(body.weightTolerancePercent), expected = input.version(body.expectedVersion);
    return this.owner(actor, true, async client => {
      const before = await this.tolerances(client, actor.tenantId);
      if (before.version !== expected) throw new ConflictException({ code: 'STALE_VERSION', message: 'Tolerances changed. Reload latest before saving.' });
      await client.query('UPDATE companies SET cbm_tolerance_percent = $1, weight_tolerance_percent = $2, version = version + 1 WHERE id = $3', [cbm, weight, actor.tenantId]);
      const after = await this.tolerances(client, actor.tenantId);
      await recordAudit(client, { tenantId: actor.tenantId, userId: actor.id, entity: 'company', entityId: actor.tenantId, action: 'settings.receiving_tolerances_updated', before, after });
      return after;
    });
  }
}
