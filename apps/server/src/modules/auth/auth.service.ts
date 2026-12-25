import {
  BadRequestException,
  ForbiddenException,
  HttpException,
  Inject,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { sign } from 'jsonwebtoken';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import { DatabaseService } from '../../platform/database.service';
import { SERVER_CONFIG, ServerConfig } from '../../platform/server-config';
import { AuthenticatedUser, isUuid, UserRole } from '../tenancy/types';
import { hashPassword, verifySignInPassword } from './password';
import { normalizeSignInEmail } from './sign-in-email';
import { withLockedOfficeAccount } from './office-account-transaction';
import { OwnerMfaService, type OwnerMfaChallenge } from './owner-mfa.service';
import { revokeUserSessions } from './password-write';
import { describeSessionDevice, type DeviceBrowser, type DevicePlatform, sessionDeviceInfo } from './session-device';
import { SignInBudget } from './sign-in-budget';

const missingPasswordHash = hashPassword(randomBytes(32).toString('hex'));
const ACCESS_TOKEN_TTL_SECONDS = 15 * 60;
const WORKER_SESSION_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const REFRESH_TOKEN_TTL_MS = 30 * 24 * 60 * 60 * 1000;

interface LoginUserRow {
  id: string;
  tenant_id: string;
  name: string;
  role: UserRole;
  password_hash: string | null;
}

type LockedLoginUser = LoginUserRow & { version: number };

interface SessionRow {
  id: string;
  tenant_id: string;
  user_id: string;
  device_id: string;
  expires_at: Date;
  revoked_at: Date | null;
}

interface SessionListRow {
  id: string;
  device_id: string;
  created_at: Date;
  last_used_at: Date | null;
  device_browser: DeviceBrowser | null;
  device_platform: DevicePlatform | null;
  expires_at: Date;
}

export interface AuthTokens {
  accessToken: string;
  refreshToken: string;
  tokenType: 'Bearer';
  expiresIn: number;
  sessionId: string;
  sessionExpiresAt?: string;
  user: {
    id: string;
    tenantId: string;
    role: UserRole;
    name: string;
  };
}

export interface LoginInput {
  phone?: unknown;
  email?: unknown;
  password?: unknown;
  tenantId?: unknown;
  deviceId?: unknown;
}

@Injectable()
export class AuthService {
  constructor(
    private readonly database: DatabaseService,
    private readonly mfa: OwnerMfaService,
    private readonly signInBudget: SignInBudget,
    @Inject(SERVER_CONFIG) private readonly config: ServerConfig,
  ) {}

  async login(input: LoginInput, userAgent?: string, workerEmail = false, officeCookie = false): Promise<AuthTokens | OwnerMfaChallenge> {
    const phone = typeof input.phone === 'string' ? input.phone.trim() : '';
    const password = typeof input.password === 'string' ? input.password : '';
    const emailLogin = workerEmail || input.email !== undefined;
    const email = emailLogin ? normalizeSignInEmail(input.email) : null;
    const invalid = () => new UnauthorizedException('Invalid sign-in credentials');
    if (!password || password.length > 128 || (emailLogin ? !!phone : !phone || phone.length > 32)) throw invalid();
    if (emailLogin && !email) throw invalid();

    let tenantId: string | null = null;
    if (input.tenantId !== undefined && input.tenantId !== null && input.tenantId !== '') {
      if (!isUuid(input.tenantId)) {
        throw officeCookie ? invalid() : new BadRequestException('Malformed tenant id');
      }
      tenantId = input.tenantId;
    }

    const identity = await this.signInBudget.reserve('identifier', JSON.stringify([emailLogin ? 'email' : 'phone', email ?? phone]));
    const users = emailLogin
      ? await this.database.query<LoginUserRow>('SELECT * FROM auth_find_sign_in_email($1, $2, $3)', [email, tenantId, workerEmail])
      : await this.database.query<LoginUserRow>('SELECT * FROM auth_find_user($1, $2)', [phone, tenantId]);
    if (!emailLogin && !officeCookie && users.rows.length > 1) {
      throw new BadRequestException('tenantId is required for this phone');
    }
    const user = users.rows.length === 1 ? users.rows[0] : undefined;
    const account = user && await this.signInBudget.reserve('account', user.tenant_id + '/' + user.id);
    const validPassword = await verifySignInPassword(password, user?.password_hash ?? missingPasswordHash);
    if (!user?.password_hash || !validPassword || officeCookie && user.role === 'worker') throw invalid();

    await this.signInBudget.credit(identity);
    if (account) await this.signInBudget.credit(account);

    const deviceId =
      typeof input.deviceId === 'string' && input.deviceId.length <= 128 && input.deviceId.trim().length > 0
        ? input.deviceId.trim()
        : 'unknown';
    return this.database.withTenant(user.tenant_id, user.id, async client => {
      // Recheck the identifier and password under the user lock before creating a session.
      const { rows: [current] } = await client.query<LockedLoginUser>(
        `SELECT id, tenant_id, name, role, password_hash, version FROM users WHERE id = $1 AND tenant_id = $2 AND active
         AND CASE WHEN $3::text IS NULL THEN phone = $5
           ELSE sign_in_email = $3 AND
             CASE WHEN $4::boolean THEN role = 'worker' ELSE role IN ('owner', 'trader') END
         END FOR UPDATE`,
        [user.id, user.tenant_id, email, workerEmail, phone],
      );
      if (!current || current.password_hash !== user.password_hash || officeCookie && current.role === 'worker') throw invalid();
      if (current.role === 'owner') {
        const challenge = await this.mfa.issueChallenge(client, { id: current.id, tenantId: current.tenant_id }, current.version, deviceId);
        if (challenge) return challenge;
      }
      return this.createSession(client, current, deviceId, userAgent, false, officeCookie);
    });
  }

  async completeMfa(challengeToken: unknown, code: unknown, userAgent?: string, officeCookie = false) {
    const owner = await this.mfa.findChallenge(challengeToken);
    const result = await this.database.withTenant(owner.tenantId, owner.id, async client => {
      const { rows: [user] } = await client.query<LockedLoginUser>(
        `SELECT id, tenant_id, name, role, password_hash, version FROM users
         WHERE id = $1 AND tenant_id = $2 AND active AND role = 'owner' FOR UPDATE`,
        [owner.id, owner.tenantId],
      );
      if (!user) throw new UnauthorizedException({ code: 'MFA_CHALLENGE_INVALID', message: 'Sign in again to verify your authenticator' });
      const verified = await this.mfa.verifyChallenge(client, owner, user.version, owner.digest, code);
      if (verified instanceof HttpException) return verified;
      return this.createSession(client, user, verified.deviceId, userAgent, true, officeCookie);
    });
    if (result instanceof HttpException) throw result;
    return result;
  }

  private async createSession(client: PoolClient, user: LoginUserRow, deviceId: string, userAgent?: string,
    mfaVerified = false, officeCookie = false) {
    const device = describeSessionDevice(userAgent);
    const refreshToken = randomBytes(32).toString('hex');
    const expiresAt = new Date(Date.now() + (user.role === 'worker' ? WORKER_SESSION_TTL_MS : REFRESH_TOKEN_TTL_MS));
    const { rows: [session] } = await client.query<{ id: string }>(
      `INSERT INTO auth_sessions (tenant_id, user_id, device_id, refresh_token_hash, expires_at, device_browser, device_platform,
         mfa_verified_at, office_cookie) VALUES ($1, $2, $3, $4, $5, $6, $7, CASE WHEN $8 THEN now() END, $9) RETURNING id`,
      [user.tenant_id, user.id, deviceId, hashToken(refreshToken), expiresAt, device.browser, device.platform, mfaVerified, officeCookie],
    );
    await client.query(
      `INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action, after)
       VALUES ($1, $2, 'auth_session', $3, 'auth.sign_in', $4)`,
      [user.tenant_id, user.id, session.id, JSON.stringify({ deviceId })],
    );
    return this.buildTokens(user, session.id, refreshToken, expiresAt);
  }

  private async findRefreshSession(refreshToken: string) {
    const sessions = await this.database.query<SessionRow>(
      'SELECT * FROM auth_find_session($1)',
      [hashToken(refreshToken)],
    );
    return sessions.rows[0];
  }

  async refresh(refreshToken: unknown, userAgent?: string, officeSessionId?: string): Promise<AuthTokens> {
    if (typeof refreshToken !== 'string' || !/^[0-9a-f]{64}$/.test(refreshToken)) {
      throw new UnauthorizedException('Invalid refresh token');
    }
    const session = await this.findRefreshSession(refreshToken);
    if (!session || session.revoked_at !== null || session.expires_at.getTime() <= Date.now() ||
      officeSessionId !== undefined && officeSessionId !== session.id) {
      throw new UnauthorizedException('Invalid refresh token');
    }

    const nextRefreshToken = randomBytes(32).toString('hex');
    const nextRefreshHash = hashToken(nextRefreshToken);
    const presentedHash = hashToken(refreshToken);
    const device = describeSessionDevice(userAgent);

    const user = await this.database.withTenant(
      session.tenant_id,
      session.user_id,
      async (client) => {
        // Keep the user → session lock order consistent with administrative writes.
        const users = await client.query<LoginUserRow>(
          'SELECT id, tenant_id, name, role, password_hash FROM users WHERE id = $1 AND tenant_id = $2 AND active FOR UPDATE',
          [session.user_id, session.tenant_id],
        );
        const found = users.rows[0];
        if (!found || officeSessionId !== undefined && found.role === 'worker') throw new UnauthorizedException('Invalid refresh token');
        const rotated = await client.query(
          `UPDATE auth_sessions SET refresh_token_hash = $1, last_used_at = now(),
             device_browser = COALESCE(device_browser, $4), device_platform = COALESCE(device_platform, $5)
           WHERE id = $2 AND refresh_token_hash = $3 AND revoked_at IS NULL AND expires_at > now()
             AND office_cookie = $8 AND (NOT office_cookie OR coalesce(last_used_at, created_at) > now() - interval '30 minutes')
             AND (mfa_verified_at IS NOT NULL OR NOT EXISTS (
               SELECT 1 FROM owner_mfa WHERE tenant_id = $6 AND user_id = $7 AND secret IS NOT NULL
             ))`,
          [nextRefreshHash, session.id, presentedHash, device.browser, device.platform, session.tenant_id, session.user_id, officeSessionId !== undefined],
        );
        if (rotated.rowCount === 0) throw new UnauthorizedException('Invalid refresh token');

        await client.query(
          `INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action, after)
           VALUES ($1, $2, 'auth_session', $3, 'auth.refresh', $4)`,
          [session.tenant_id, session.user_id, session.id, JSON.stringify({ deviceId: session.device_id })],
        );
        return found;
      },
    );

    return this.buildTokens(user, session.id, nextRefreshToken, session.expires_at);
  }

  async logoutOffice(refreshToken: string, sessionId: string) {
    const session = await this.findRefreshSession(refreshToken);
    if (!session || session.id !== sessionId) throw new UnauthorizedException('Invalid refresh token');
    return this.database.withTenant(session.tenant_id, session.user_id, async client => {
      const result = await client.query(`UPDATE auth_sessions SET revoked_at = now()
        WHERE id = $1 AND refresh_token_hash = $2 AND office_cookie AND revoked_at IS NULL`, [session.id, hashToken(refreshToken)]);
      if (!result.rowCount) throw new UnauthorizedException('Invalid refresh token');
      await recordAudit(client, {
        tenantId: session.tenant_id, userId: session.user_id,
        entity: 'auth_session', entityId: session.id, action: 'auth.sign_out',
      });
    });
  }

  async logout(user: AuthenticatedUser): Promise<void> {
    await this.database.withTenant(user.tenantId, user.id, async (client) => {
      const revoked = await client.query(
        'UPDATE auth_sessions SET revoked_at = now() WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL',
        [user.sessionId, user.id],
      );
      if (!revoked.rowCount) return;
      await client.query(
        `INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action)
         VALUES ($1, $2, 'auth_session', $3, 'auth.sign_out')`,
        [user.tenantId, user.id, user.sessionId],
      );
    });
  }

  async listSessions(user: AuthenticatedUser) {
    return this.database.withTenant(user.tenantId, user.id, async (client) => {
      const sessions = await client.query<SessionListRow>(
        `SELECT id, device_id, device_browser, device_platform, created_at, last_used_at, expires_at
         FROM auth_sessions
         WHERE user_id = $1 AND revoked_at IS NULL AND expires_at > now()
         ORDER BY (id = $2) DESC, created_at DESC, id DESC`,
        [user.id, user.sessionId],
      );
      return sessions.rows.map((row) => ({
        id: row.id,
        deviceId: row.device_id,
        device: sessionDeviceInfo(row),
        createdAt: row.created_at,
        lastUsedAt: row.last_used_at,
        expiresAt: row.expires_at,
      }));
    });
  }

  revokeOtherSessions(user: AuthenticatedUser) {
    return withLockedOfficeAccount(this.database, user, async (client) => {
      const revokedCount = await revokeUserSessions(client, user.tenantId, user.id, user.sessionId);
      if (revokedCount) {
        await recordAudit(client, { tenantId: user.tenantId, userId: user.id, entity: 'user',
          entityId: user.id, action: 'auth.other_sessions_revoked', after: { revokedCount } });
      }
      return { revokedCount };
    });
  }

  async revokeSession(user: AuthenticatedUser, sessionId: unknown): Promise<void> {
    if (!isUuid(sessionId)) {
      throw new BadRequestException('Malformed session id');
    }

    await this.database.withTenant(user.tenantId, user.id, async (client) => {
      const sessions = await client.query<SessionRow>(
        'SELECT id, tenant_id, user_id, device_id, expires_at, revoked_at FROM auth_sessions WHERE id = $1',
        [sessionId],
      );
      const session = sessions.rows[0];
      if (!session) {
        throw new NotFoundException('Session not found');
      }
      if (session.user_id !== user.id && user.role !== 'owner') {
        throw new ForbiddenException('Session revocation denied');
      }
      if (session.tenant_id !== user.tenantId) {
        throw new ForbiddenException('Session revocation denied');
      }

      const revoked = await client.query('UPDATE auth_sessions SET revoked_at = now() WHERE id = $1 AND revoked_at IS NULL', [sessionId]);
      if (!revoked.rowCount) return;
      await client.query(
        `INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action, after)
         VALUES ($1, $2, 'auth_session', $3, 'auth.session_revoked', $4)`,
        [user.tenantId, user.id, sessionId, JSON.stringify({ revokedUserId: session.user_id })],
      );
    });
  }

  private buildTokens(user: LoginUserRow, sessionId: string, refreshToken: string, expiresAt: Date): AuthTokens {
    const accessToken = sign(
      { sub: user.id, tenantId: user.tenant_id, role: user.role, sid: sessionId },
      this.config.jwtSecret,
      { algorithm: 'HS256', expiresIn: ACCESS_TOKEN_TTL_SECONDS },
    );

    return {
      accessToken,
      refreshToken,
      tokenType: 'Bearer',
      expiresIn: ACCESS_TOKEN_TTL_SECONDS,
      sessionId,
      ...(user.role === 'worker' ? { sessionExpiresAt: expiresAt.toISOString() } : {}),
      user: {
        id: user.id,
        tenantId: user.tenant_id,
        role: user.role,
        name: user.name,
      },
    };
  }
}

function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}
