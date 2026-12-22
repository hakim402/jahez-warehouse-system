import {
  BadRequestException, ForbiddenException, HttpException, HttpStatus, Injectable, UnauthorizedException,
} from '@nestjs/common';
import { randomBytes } from 'node:crypto';
import { generateSecret, generateURI } from 'otplib';
import type { PoolClient } from 'pg';
import { toDataURL } from 'qrcode';
import { DatabaseService } from '../../platform/database.service';
import type { AuthenticatedUser } from '../tenancy/types';
import { auditOfficeAccount, withLockedOfficeAccount } from './office-account-transaction';
import {
  mfaDigest, mfaUnavailable, ownerMfaKey, recoveryCodes, recoveryDigest, sealAuthenticatorSecret, verifyAuthenticatorSecret,
} from './owner-mfa-credentials';
import { verifyPassword } from './password';
import { revokeUserSessions } from './password-write';

type Owner = { id: string; tenantId: string };
type Factor = {
  secret: string | null;
  recovery_digests: string[];
  last_time_step: string | null;
  setup_secret: string | null;
  setup_session_id: string | null;
  setup_valid: boolean;
  challenge_digest: string | null;
  challenge_valid: boolean;
  challenge_user_version: number | null;
  challenge_device_id: string | null;
  failed_attempts: number;
  attempt_window_active: boolean;
};

export type OwnerMfaChallenge = { status: 'mfa_required'; challengeToken: string; expiresIn: number };

const challengeLifetime = 300;
const completedChallenge = `challenge_digest = NULL, challenge_expires_at = NULL,
  challenge_user_version = NULL, challenge_device_id = NULL`;
const completedSetup = 'setup_secret = NULL, setup_session_id = NULL, setup_expires_at = NULL';
const resetAttempts = 'failed_attempts = 0, attempt_window_expires_at = NULL';

function scope(owner: Owner) {
  return `${owner.tenantId}:${owner.id}`;
}

function invalidChallenge() {
  return new UnauthorizedException({ code: 'MFA_CHALLENGE_INVALID', message: 'Sign in again to verify your authenticator' });
}

function invalidCode() {
  return new BadRequestException({ code: 'MFA_CODE_INVALID', message: 'Enter a new authenticator or unused recovery code' });
}

function throttle() {
  return new HttpException({ code: 'MFA_RATE_LIMITED', message: 'Too many verification attempts. Try again in five minutes' },
    HttpStatus.TOO_MANY_REQUESTS);
}

function codeValue(value: unknown) {
  return typeof value === 'string' && value.length <= 40 ? value.trim() : '';
}

@Injectable()
export class OwnerMfaService {
  constructor(private readonly database: DatabaseService) {}

  status(actor: AuthenticatedUser) {
    this.assertOwner(actor);
    return this.database.withTenant(actor.tenantId, actor.id, async client => {
      const factor = await this.factor(client, actor);
      return { enabled: Boolean(factor?.secret), available: ownerMfaKey() !== null,
        recoveryCodesRemaining: factor?.recovery_digests.length ?? 0 };
    });
  }

  beginSetup(actor: AuthenticatedUser, currentPassword: unknown) {
    this.assertOwner(actor);
    return withLockedOfficeAccount(this.database, actor, async (client, account) => {
      if (account.role !== 'owner') throw new ForbiddenException();
      const key = ownerMfaKey();
      if (!key) throw mfaUnavailable();
      if (typeof currentPassword !== 'string' || currentPassword.length > 128 ||
          !verifyPassword(currentPassword, account.password_hash)) {
        throw new BadRequestException({ code: 'CURRENT_PASSWORD_INVALID', message: 'The current password is incorrect' });
      }
      const current = await this.factor(client, actor);
      if (current?.secret) {
        const recent = await client.query(
          "SELECT 1 FROM auth_sessions WHERE id = $1 AND mfa_verified_at > clock_timestamp() - interval '10 minutes'",
          [actor.sessionId],
        );
        if (!recent.rowCount) {
          throw new ForbiddenException({ code: 'MFA_REAUTH_REQUIRED', message: 'Sign in again before replacing your authenticator' });
        }
      }

      const secret = generateSecret();
      const uri = generateURI({ issuer: 'Jahez Office', label: account.sign_in_email ?? account.phone ?? actor.id, secret });
      await client.query(
        `INSERT INTO owner_mfa (user_id, tenant_id, setup_session_id, setup_secret, setup_expires_at)
         VALUES ($1, $2, $3, $4, now() + interval '10 minutes')
         ON CONFLICT (user_id) DO UPDATE SET setup_session_id = EXCLUDED.setup_session_id,
           setup_secret = EXCLUDED.setup_secret, setup_expires_at = EXCLUDED.setup_expires_at`,
        [actor.id, actor.tenantId, actor.sessionId, sealAuthenticatorSecret(secret, key, scope(actor))],
      );
      return { secret, qrCode: await toDataURL(uri, { width: 192, margin: 2 }), expiresIn: 600 };
    });
  }

  async confirmSetup(actor: AuthenticatedUser, code: unknown) {
    this.assertOwner(actor);
    const result = await withLockedOfficeAccount(this.database, actor, async (client, account) => {
      if (account.role !== 'owner') throw new ForbiddenException();
      const factor = await this.factor(client, actor);
      if (!factor?.setup_valid || !factor.setup_secret || factor.setup_session_id !== actor.sessionId) {
        throw new BadRequestException({ code: 'MFA_SETUP_EXPIRED', message: 'Start authenticator setup again' });
      }
      if (this.lockedOut(factor)) return throttle();
      const timeStep = await verifyAuthenticatorSecret(factor.setup_secret, scope(actor), codeValue(code));
      if (timeStep === null) return this.recordFailure(client, actor, factor);

      const codes = recoveryCodes();
      await client.query(
        `UPDATE owner_mfa SET secret = setup_secret, recovery_digests = $3, last_time_step = $4,
           ${completedSetup}, ${completedChallenge}, ${resetAttempts} WHERE user_id = $1 AND tenant_id = $2`,
        [actor.id, actor.tenantId, codes.map(code => recoveryDigest(code)), timeStep],
      );
      await client.query('UPDATE auth_sessions SET mfa_verified_at = now() WHERE id = $1', [actor.sessionId]);
      await revokeUserSessions(client, actor.tenantId, actor.id, actor.sessionId);
      await auditOfficeAccount(client, actor, factor.secret ? 'auth.mfa_replaced' : 'auth.mfa_enabled');
      return { recoveryCodes: codes };
    });
    if (result instanceof HttpException) throw result;
    return result;
  }

  // The caller holds the user lock for sign-in and verification.
  async issueChallenge(client: PoolClient, owner: Owner, version: number, deviceId: string): Promise<OwnerMfaChallenge | null> {
    const factor = await this.factor(client, owner);
    if (!factor?.secret) return null;
    if (!ownerMfaKey()) throw mfaUnavailable();
    if (this.lockedOut(factor)) throw throttle();

    const token = randomBytes(32).toString('base64url');
    await client.query(
      `UPDATE owner_mfa SET challenge_digest = $3, challenge_expires_at = now() + $4 * interval '1 second',
         challenge_user_version = $5, challenge_device_id = $6 WHERE user_id = $1 AND tenant_id = $2`,
      [owner.id, owner.tenantId, mfaDigest(token), challengeLifetime, version, deviceId],
    );
    return { status: 'mfa_required', challengeToken: token, expiresIn: challengeLifetime };
  }

  async findChallenge(token: unknown) {
    if (typeof token !== 'string' || !/^[a-zA-Z0-9_-]{43}$/.test(token)) throw invalidChallenge();
    const digest = mfaDigest(token);
    const { rows: [identity] } = await this.database.query<{ user_id: string; tenant_id: string }>(
      'SELECT * FROM auth_find_owner_mfa_challenge($1)', [digest],
    );
    if (!identity) throw invalidChallenge();
    return { id: identity.user_id, tenantId: identity.tenant_id, digest };
  }

  async verifyChallenge(client: PoolClient, owner: Owner, version: number, digest: string, code: unknown) {
    const factor = await this.factor(client, owner);
    if (!factor?.secret || !factor.challenge_valid || factor.challenge_digest !== digest ||
        factor.challenge_user_version !== version || !factor.challenge_device_id) throw invalidChallenge();
    if (this.lockedOut(factor)) return throttle();
    if (!ownerMfaKey()) throw mfaUnavailable();

    const value = codeValue(code);
    const recovery = recoveryDigest(value);
    const acceptedRecovery = recovery !== null && factor.recovery_digests.includes(recovery);
    const lastTimeStep = factor.last_time_step === null ? undefined : Number(factor.last_time_step);
    const usedTimeStep = recovery === null
      ? await verifyAuthenticatorSecret(factor.secret, scope(owner), value, lastTimeStep) : null;
    if (!acceptedRecovery && usedTimeStep === null) return this.recordFailure(client, owner, factor);

    await client.query(
      `UPDATE owner_mfa SET last_time_step = COALESCE($3, last_time_step),
         recovery_digests = array_remove(recovery_digests, $4), ${completedChallenge}, ${resetAttempts}
       WHERE user_id = $1 AND tenant_id = $2`, [owner.id, owner.tenantId, usedTimeStep, recovery],
    );
    if (acceptedRecovery) {
      await revokeUserSessions(client, owner.tenantId, owner.id);
      await auditOfficeAccount(client, owner, 'auth.mfa_recovery_used');
    }
    return { deviceId: factor.challenge_device_id };
  }

  private async factor(client: PoolClient, owner: Owner) {
    const { rows: [factor] } = await client.query<Factor>(
      `SELECT secret, recovery_digests, last_time_step, setup_secret, setup_session_id,
         COALESCE(setup_expires_at > clock_timestamp(), false) AS setup_valid,
         challenge_digest, challenge_user_version, challenge_device_id,
         COALESCE(challenge_expires_at > clock_timestamp(), false) AS challenge_valid,
         failed_attempts, COALESCE(attempt_window_expires_at > clock_timestamp(), false) AS attempt_window_active
       FROM owner_mfa WHERE user_id = $1 AND tenant_id = $2`, [owner.id, owner.tenantId],
    );
    return factor;
  }

  private lockedOut(factor: Factor) {
    return factor.attempt_window_active && factor.failed_attempts >= 5;
  }

  private async recordFailure(client: PoolClient, owner: Owner, factor: Factor) {
    const attempts = factor.attempt_window_active ? factor.failed_attempts + 1 : 1;
    await client.query(
      `UPDATE owner_mfa SET failed_attempts = $3,
         attempt_window_expires_at = CASE WHEN $4 AND $3 < 5 THEN attempt_window_expires_at
           ELSE clock_timestamp() + interval '5 minutes' END
       WHERE user_id = $1 AND tenant_id = $2`, [owner.id, owner.tenantId, attempts, factor.attempt_window_active],
    );
    return attempts >= 5 ? throttle() : invalidCode();
  }

  private assertOwner(actor: AuthenticatedUser) {
    if (actor.role !== 'owner') throw new ForbiddenException('Owner access required');
  }
}
