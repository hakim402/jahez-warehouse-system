import {
  BadRequestException, ConflictException, ForbiddenException, HttpException, HttpStatus, Injectable,
  NotFoundException, ServiceUnavailableException,
} from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { accountEmailLink } from '../auth/account-email-link';
import { AccountEmailProvider } from '../auth/account-email.provider';
import { withLockedOfficeAccount } from '../auth/office-account-transaction';
import { hashPassword, validateNewPassword } from '../auth/password';
import { normalizeSignInEmail } from '../auth/sign-in-email';
import { AuthenticatedUser, type UserRole } from '../tenancy/types';
import * as input from './settings-input';
import { renderStaffInvitationEmail } from './staff-invitation-email';
import { createCompanyUser } from './user-provisioning';

const digest = (token: string) => createHash('sha256').update(token).digest();
const lifetime = "interval '7 days'";
const projection = `id, tenant_id, invited_by, email, phone, role, warehouse_ids, created_at, sent_at, expires_at,
  delivery, accepted_at, revoked_at, accepted_user_id`;

type Invitation = {
  id: string; tenant_id: string; invited_by: string;
  email: string; phone: string | null; role: UserRole; warehouse_ids: string[];
  created_at: Date; sent_at: Date; expires_at: Date; delivery: 'pending' | 'sent' | 'failed';
  accepted_at: Date | null; revoked_at: Date | null; accepted_user_id: string | null;
};

function status(invite: Invitation) {
  if (invite.accepted_at) return 'accepted';
  if (invite.revoked_at) return 'revoked';
  return invite.expires_at.getTime() <= Date.now() ? 'expired' : 'pending';
}

function view(row: Invitation) {
  return {
    id: row.id, email: row.email, phone: row.phone, role: row.role, warehouseIds: row.warehouse_ids,
    createdAt: row.created_at, expiresAt: row.expires_at, delivery: row.delivery, status: status(row),
    acceptedAt: row.accepted_at, revokedAt: row.revoked_at, acceptedUserId: row.accepted_user_id,
  };
}

function invitationPhone(value: unknown) {
  if (value === undefined || value === null) return null;
  if (typeof value === 'string') {
    const phone = value.trim();
    if (!phone) return null;
    if (/^\+[1-9][0-9]{7,14}$/.test(phone)) return phone;
  }
  throw new BadRequestException({ code: 'INVALID_INVITATION_PHONE', message: 'Use an international phone number' });
}

function inviteUrl() {
  return accountEmailLink(process.env.STAFF_INVITATION_ORIGIN, '/accept-invitation');
}

@Injectable()
export class StaffInvitationsService {
  constructor(private readonly database: DatabaseService, private readonly mail: AccountEmailProvider) {}

  list(actor: AuthenticatedUser, cursorValue: unknown) {
    if (actor.role !== 'owner') throw new ForbiddenException('Owner access required');
    const cursor = cursorValue === undefined ? null : input.uuid(cursorValue);
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const { rows } = await client.query<Invitation>(
        `SELECT ${projection} FROM staff_invitations WHERE tenant_id = $1
         AND ($2::uuid IS NULL OR (created_at,id) < (
           SELECT created_at,id FROM staff_invitations WHERE tenant_id = $1 AND id = $2
         )) ORDER BY created_at DESC,id DESC LIMIT 31`, [actor.tenantId, cursor],
      );
      return { items: rows.slice(0, 30).map(view), nextCursor: rows.length > 30 ? rows[29].id : null,
        emailAvailable: Boolean(this.mail.available && inviteUrl()) };
    });
  }

  async create(actor: AuthenticatedUser, body: input.SettingsInput) {
    const email = normalizeSignInEmail(body.email);
    if (!email) throw new BadRequestException({ code: 'INVALID_EMAIL', message: 'Enter a valid staff email' });
    const phone = invitationPhone(body.phone);
    const role = input.role(body.role);
    const warehouseIds = [...new Set(input.warehouses(body.warehouseIds).map(id => id.toLowerCase()))].sort();
    if (!warehouseIds.length) {
      throw new BadRequestException({ code: 'INVALID_WAREHOUSE', message: 'Choose at least one warehouse' });
    }
    const operationId = input.uuid(body.clientOperationId);
    const token = randomBytes(32).toString('base64url');
    const result = await this.ownerWrite(actor, async (client, company) => {
      const { rows: [previous] } = await client.query<Invitation>(
        `SELECT ${projection} FROM staff_invitations WHERE tenant_id = $1 AND invited_by = $2 AND operation_id = $3`,
        [actor.tenantId, actor.id, operationId],
      );
      if (previous) {
        if (previous.email !== email || previous.phone !== phone || previous.role !== role ||
            previous.warehouse_ids.join() !== warehouseIds.join()) {
          throw new ConflictException({ code: 'INVITATION_OPERATION_CONFLICT', message: 'This request ID belongs to a different invitation' });
        }
        return { invitation: previous };
      }

      const link = this.deliveryLink(token);
      if (!await this.hasAssignments(client, actor.tenantId, actor.id, warehouseIds)) {
        throw new BadRequestException({ code: 'INVALID_WAREHOUSE', message: 'A warehouse is not assigned to this owner' });
      }
      await this.assertAvailable(client, actor.tenantId, email, phone);
      const pending = await client.query(
        `SELECT 1 FROM staff_invitations WHERE tenant_id = $1 AND (email = $2 OR phone = $3)
         AND revoked_at IS NULL AND accepted_at IS NULL AND expires_at > clock_timestamp() LIMIT 1`,
        [actor.tenantId, email, phone],
      );
      if (pending.rowCount) {
        throw new ConflictException({ code: 'INVITATION_PENDING', message: 'A pending invitation already uses this email or phone' });
      }
      const { rows: [invitation] } = await client.query<Invitation>(
        `INSERT INTO staff_invitations
         (tenant_id, invited_by, operation_id, email, phone, role, warehouse_ids, token_digest, expires_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,now() + ${lifetime}) RETURNING ${projection}`,
        [actor.tenantId, actor.id, operationId, email, phone, role, warehouseIds, digest(token)],
      );
      await this.audit(client, actor.tenantId, actor.id, invitation.id, 'staff_invitation.created');
      return { invitation, link, company };
    });
    if (!result.link) return view(result.invitation);
    return this.deliver(actor, result.invitation, result.company, result.link, token);
  }

  async resend(actor: AuthenticatedUser, idValue: unknown) {
    const id = input.uuid(idValue);
    const token = randomBytes(32).toString('base64url');
    const link = this.deliveryLink(token);
    const { invite, company } = await this.ownerWrite(actor, async (client, company) => {
      const previous = await this.get(client, actor.tenantId, id);
      if (status(previous) !== 'pending') throw this.invalidLink();
      await this.assertIssuer(client, previous);
      await this.assertAvailable(client, previous.tenant_id, previous.email, previous.phone);
      const { rows: [next] } = await client.query<Invitation>(
        `UPDATE staff_invitations SET token_digest = $3, sent_at = now(), delivery = 'pending'
         WHERE tenant_id = $1 AND id = $2 AND sent_at <= clock_timestamp() - interval '1 minute'
         RETURNING ${projection}`,
        [actor.tenantId, id, digest(token)],
      );
      if (!next) throw new HttpException('Wait one minute before resending', HttpStatus.TOO_MANY_REQUESTS);
      await this.audit(client, actor.tenantId, actor.id, id, 'staff_invitation.resent');
      return { invite: next, company };
    });
    return this.deliver(actor, invite, company, link, token);
  }

  revoke(actor: AuthenticatedUser, idValue: unknown) {
    const id = input.uuid(idValue);
    return this.ownerWrite(actor, async client => {
      const invite = await this.get(client, actor.tenantId, id);
      if (invite.revoked_at) return view(invite);
      if (status(invite) !== 'pending') throw this.invalidLink();
      const { rows: [revoked] } = await client.query<Invitation>(
        `UPDATE staff_invitations SET revoked_at = now() WHERE tenant_id = $1 AND id = $2 RETURNING ${projection}`,
        [actor.tenantId, id],
      );
      await this.audit(client, actor.tenantId, actor.id, id, 'staff_invitation.revoked');
      return view(revoked);
    });
  }

  async accept(body: input.SettingsInput) {
    const { token } = body;
    if (typeof token !== 'string' || !/^[a-zA-Z0-9_-]{43}$/.test(token)) throw this.invalidLink();
    const key = digest(token);
    const name = input.text(body.name, 'name', 200);
    const password = validateNewPassword(body.password);
    const { rows: [identity] } = await this.database.query<Pick<Invitation, 'id' | 'tenant_id' | 'invited_by'>>(
      'SELECT * FROM auth_find_staff_invitation($1)', [key],
    );
    if (!identity) throw this.invalidLink();

    return this.database.withTenant(identity.tenant_id, identity.invited_by, async client => {
      await this.lockCompany(client, identity.tenant_id);
      const { rows: [invite] } = await client.query<Invitation>(
        `SELECT ${projection} FROM staff_invitations
         WHERE tenant_id = $1 AND id = $2 AND token_digest = $3 AND expires_at > clock_timestamp()
           AND revoked_at IS NULL AND accepted_at IS NULL FOR UPDATE`,
        [identity.tenant_id, identity.id, key],
      );
      if (!invite) throw this.invalidLink();
      await this.assertIssuer(client, invite);
      await this.assertAvailable(client, invite.tenant_id, invite.email, invite.phone);
      const user = await createCompanyUser(client, { id: invite.invited_by, tenantId: invite.tenant_id }, {
        name, phone: invite.phone, role: invite.role, passwordHash: hashPassword(password),
        email: invite.email, recoveryEmail: invite.email, warehouseIds: invite.warehouse_ids,
      });
      await client.query(
        'UPDATE staff_invitations SET accepted_at = now(), accepted_user_id = $3 WHERE tenant_id = $1 AND id = $2',
        [invite.tenant_id, invite.id, user.id],
      );
      await this.audit(client, invite.tenant_id, user.id, invite.id, 'staff_invitation.accepted');
      return { role: user.role };
    }).catch(error => {
      if ((error as { code?: string }).code === '23505') throw this.accountConflict();
      throw error;
    });
  }

  private ownerWrite<T>(actor: AuthenticatedUser, action: (client: PoolClient, company: string) => Promise<T>) {
    if (actor.role !== 'owner') throw new ForbiddenException('Owner access required');
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const company = await this.lockCompany(client, actor.tenantId);
      return withLockedOfficeAccount(this.database, actor, (locked, user) => {
        if (user.role !== 'owner') throw new ForbiddenException('Owner access required');
        return action(locked, company ?? '');
      });
    });
  }

  private async lockCompany(client: PoolClient, tenant: string) {
    const { rows: [company] } = await client.query<{ name: string }>(
      'SELECT name FROM companies WHERE id = $1 FOR NO KEY UPDATE', [tenant],
    );
    return company?.name;
  }

  private async assertIssuer(client: PoolClient, invite: Invitation) {
    const owner = await client.query(
      `SELECT id FROM users WHERE id = $1 AND tenant_id = $2 AND active AND role = 'owner' FOR UPDATE`,
      [invite.invited_by, invite.tenant_id],
    );
    if (!owner.rowCount || !await this.hasAssignments(client, invite.tenant_id, invite.invited_by, invite.warehouse_ids)) {
      throw this.invalidLink();
    }
  }

  private async hasAssignments(client: PoolClient, tenantId: string, issuerId: string, warehouseIds: string[]) {
    const memberships = await client.query(
      'SELECT warehouse_id FROM memberships WHERE tenant_id = $1 AND user_id = $2 AND warehouse_id = ANY($3::uuid[])',
      [tenantId, issuerId, warehouseIds],
    );
    return memberships.rowCount === warehouseIds.length;
  }

  private async assertAvailable(client: PoolClient, tenantId: string, email: string, phone: string | null) {
    const existing = await client.query(
      'SELECT 1 FROM users WHERE tenant_id = $1 AND (sign_in_email = $2 OR phone = $3) LIMIT 1',
      [tenantId, email, phone],
    );
    if (existing.rowCount) throw this.accountConflict();
  }

  private async get(client: PoolClient, tenantId: string, id: string) {
    const { rows: [invite] } = await client.query<Invitation>(
      `SELECT ${projection} FROM staff_invitations WHERE tenant_id = $1 AND id = $2 FOR UPDATE`,
      [tenantId, id],
    );
    if (!invite) throw new NotFoundException('Invitation not found');
    return invite;
  }

  private deliveryLink(token: string) {
    const link = inviteUrl();
    if (!link || !this.mail.available) throw new ServiceUnavailableException('Staff invitation email is unavailable');
    link.hash = new URLSearchParams({ token }).toString();
    return link;
  }

  private async deliver(actor: AuthenticatedUser, invite: Invitation, company: string, link: URL, token: string) {
    let delivery: Invitation['delivery'] = 'sent';
    try {
      const { subject, text, markup } = await renderStaffInvitationEmail({
        company, role: invite.role, phone: invite.phone, expiresAt: invite.expires_at, link,
      });
      await this.mail.send(invite.email, subject, text, markup);
    } catch {
      delivery = 'failed';
    }
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const { rows: [updated] } = await client.query<Invitation>(
        `UPDATE staff_invitations SET delivery = $4 WHERE tenant_id = $1 AND id = $2 AND token_digest = $3
         RETURNING ${projection}`, [actor.tenantId, invite.id, digest(token), delivery],
      );
      return view(updated ?? invite);
    });
  }

  private audit(client: PoolClient, tenantId: string, userId: string, id: string, action: string) {
    return recordAudit(client, { tenantId, userId, entity: 'staff_invitation', entityId: id, action });
  }

  private invalidLink() {
    return new BadRequestException({ code: 'INVITATION_INVALID', message: 'Invitation is invalid, expired or already used' });
  }

  private accountConflict() {
    return new ConflictException({ code: 'INVITATION_ACCOUNT_CONFLICT', message: 'A company account already uses this email or phone' });
  }
}
