import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { normalizePhoto, type StoredPhoto } from '../../platform/photo';
import { AccountEmailProvider } from './account-email.provider';
import { auditOfficeAccount, withLockedOfficeAccount } from './office-account-transaction';
import { AuthenticatedUser, isOfficeRole } from '../tenancy/types';

interface ProfileRow {
  name: string;
  phone: string;
  role: string;
  has_photo: boolean;
  verified_sign_in_email: string | null;
  suggested_sign_in_email: string | null;
  pending_email: string | null;
}

@Injectable()
export class OfficeProfileService {
  constructor(private readonly database: DatabaseService, private readonly email: AccountEmailProvider) {}

  get(user: AuthenticatedUser) {
    return this.withProfile(user, async (client) => {
      const { rows } = await client.query<ProfileRow>(
        `SELECT name, phone, role, verified_sign_in_email, suggested_sign_in_email, EXISTS (
           SELECT 1 FROM office_profile_photos p WHERE p.user_id = users.id
         ) AS has_photo, (
           SELECT email FROM office_email_verifications WHERE user_id = users.id AND session_id = $3 AND expires_at > now()
         ) AS pending_email FROM users WHERE id = $1 AND tenant_id = $2 AND active`,
        [user.id, user.tenantId, user.sessionId],
      );
      const profile = rows[0];
      if (!profile || !isOfficeRole(profile.role)) throw new ForbiddenException();
      return {
        name: profile.name, phone: profile.phone, role: profile.role, hasPhoto: profile.has_photo,
        signInEmail: profile.verified_sign_in_email, pendingEmail: profile.pending_email, emailAvailable: this.email.available,
        ...(profile.suggested_sign_in_email && { suggestedSignInEmail: profile.suggested_sign_in_email }),
      };
    });
  }

  updateName(user: AuthenticatedUser, value: unknown) {
    const name = typeof value === 'string' ? value.trim() : '';
    if (!name || name.length > 120) throw new BadRequestException('Display name must be 1 to 120 characters');
    return withLockedOfficeAccount(this.database, user, async (client) => {
      const updated = await client.query(
        'UPDATE users SET name = $1, version = version + 1 WHERE id = $2 AND tenant_id = $3 AND name <> $1',
        [name, user.id, user.tenantId],
      );
      if (updated.rowCount) await auditOfficeAccount(client, user, 'profile.name_updated');
    });
  }

  getPhoto(user: AuthenticatedUser) {
    return this.withProfile(user, async (client) => {
      const { rows } = await client.query<StoredPhoto>(
        'SELECT extension, image_bytes AS buffer FROM office_profile_photos WHERE user_id = $1 AND tenant_id = $2',
        [user.id, user.tenantId],
      );
      if (!rows[0]) throw new NotFoundException();
      return rows[0];
    });
  }

  async setPhoto(user: AuthenticatedUser, buffer: Buffer | undefined) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException();
    if (!buffer) throw new BadRequestException('Photo is required');
    const photo = await normalizePhoto(buffer, 512, false);
    return withLockedOfficeAccount(this.database, user, async (client) => {
      const updated = await client.query(
        `INSERT INTO office_profile_photos (tenant_id, user_id, extension, image_bytes)
         VALUES ($1, $2, $3, $4)
         ON CONFLICT (user_id) DO UPDATE SET extension = EXCLUDED.extension, image_bytes = EXCLUDED.image_bytes
         WHERE office_profile_photos.image_bytes <> EXCLUDED.image_bytes`,
        [user.tenantId, user.id, photo.extension, photo.buffer],
      );
      if (updated.rowCount) await auditOfficeAccount(client, user, 'profile.photo_updated');
    });
  }

  removePhoto(user: AuthenticatedUser) {
    return withLockedOfficeAccount(this.database, user, async (client) => {
      const removed = await client.query(
        'DELETE FROM office_profile_photos WHERE user_id = $1 AND tenant_id = $2', [user.id, user.tenantId],
      );
      if (removed.rowCount) await auditOfficeAccount(client, user, 'profile.photo_removed');
    });
  }

  private withProfile<T>(user: AuthenticatedUser, action: (client: PoolClient) => Promise<T>) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException();
    return this.database.withTenant(user.tenantId, user.id, action);
  }
}
