import { BadRequestException, ForbiddenException, Injectable } from '@nestjs/common';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedUser, isOfficeRole, isUuid } from '../tenancy/types';
import { type DeviceBrowser, type DevicePlatform, sessionDeviceInfo } from './session-device';

interface ActivityRow {
  id: string;
  action: string;
  created_at: Date;
  device_browser: DeviceBrowser | null;
  device_platform: DevicePlatform | null;
}

@Injectable()
export class OfficeAccountActivityService {
  constructor(private readonly database: DatabaseService) {}

  list(user: AuthenticatedUser, query: { cursor?: unknown; limit?: unknown }) {
    if (!isOfficeRole(user.role)) throw new ForbiddenException();
    const cursor = query.cursor ?? null;
    if (cursor !== null && !isUuid(cursor)) throw new BadRequestException('Invalid activity cursor');
    const limit = query.limit ?? '20';
    if (typeof limit !== 'string' || !/^(?:[1-9][0-9]?|100)$/.test(limit)) {
      throw new BadRequestException('Activity limit must be between 1 and 100');
    }
    const pageSize = Number(limit);

    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      // Select by the affected account. Administrative actor IDs and audit payloads stay private.
      const { rows } = await client.query<ActivityRow>(
        `WITH activity AS NOT MATERIALIZED (
           SELECT a.id, a.action, a.created_at, NULL::text AS device_browser, NULL::text AS device_platform
           FROM audit_events a
           WHERE a.tenant_id = $1 AND a.entity = 'user' AND a.entity_id = $2
             AND a.action IN ('user.created', 'user.updated', 'profile.name_updated', 'profile.photo_updated',
               'profile.photo_removed', 'profile.email_verified', 'user.password_changed', 'user.password_recovered',
               'user.password_reset', 'auth.other_sessions_revoked', 'auth.mfa_enabled', 'auth.mfa_replaced', 'auth.mfa_recovery_used')
           UNION ALL
           SELECT a.id, a.action, a.created_at, s.device_browser, s.device_platform
           FROM auth_sessions s
           JOIN audit_events a ON a.entity_id = s.id AND a.tenant_id = s.tenant_id
           WHERE s.tenant_id = $1 AND s.user_id = $2 AND a.entity = 'auth_session'
             AND a.action IN ('auth.sign_in', 'auth.sign_out', 'auth.session_revoked')
         )
         SELECT id, action, created_at, device_browser, device_platform FROM activity
         WHERE ($3::uuid IS NULL OR (created_at, id) < (SELECT created_at, id FROM activity WHERE id = $3))
         ORDER BY created_at DESC, id DESC LIMIT $4`,
        [user.tenantId, user.id, cursor, pageSize + 1],
      );
      const page = rows.slice(0, pageSize);
      return {
        items: page.map((row) => ({ id: row.id, kind: row.action, occurredAt: row.created_at, device: sessionDeviceInfo(row) })),
        nextCursor: rows.length > pageSize ? page.at(-1)!.id : null,
      };
    });
  }
}
