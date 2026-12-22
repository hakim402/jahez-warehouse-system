import { BadRequestException, Injectable, Logger, OnModuleInit } from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { DatabaseService } from '../../platform/database.service';
import { type JobData, JobsService } from '../jobs/jobs.service';
import { AuthenticatedUser, isUuid } from '../tenancy/types';
import { AccountEmailProvider } from './account-email.provider';
import { auditOfficeAccount, lockOfficeAccount, withLockedOfficeAccount } from './office-account-transaction';
import { hashPassword, validateNewPassword, verifyPassword } from './password';
import { replacePassword } from './password-write';
import { normalizeSignInEmail } from './sign-in-email';

const recoveryQueue = 'account.password_recovery';
const recoveryRequestWindowSeconds = 300;
const tokenLifetimeMinutes = 30;
const digest = (value: string) => createHash('sha256').update(value).digest();

interface RecoveryAccount {
  id: string;
  tenant_id: string;
}

function recoveryUrl() {
  try {
    const origin = new URL(process.env.ACCOUNT_PASSWORD_RESET_ORIGIN?.trim() ?? '');
    if (origin.protocol === 'https:' && !origin.username && !origin.password &&
        origin.pathname === '/' && !origin.search && !origin.hash) return new URL('/reset-password', origin);
  } catch {
    // Missing or invalid operator configuration leaves email recovery disabled.
  }
}

@Injectable()
export class OfficePasswordService implements OnModuleInit {
  private readonly logger = new Logger(OfficePasswordService.name);

  constructor(
    private readonly database: DatabaseService,
    private readonly jobs: JobsService,
    private readonly mail: AccountEmailProvider,
  ) {}

  onModuleInit() {
    this.jobs.register(recoveryQueue, data => this.deliverRecovery(data));
  }

  async change(user: AuthenticatedUser, input: { currentPassword?: unknown; newPassword?: unknown }) {
    const next = validateNewPassword(input.newPassword);
    const current = input.currentPassword;
    if (typeof current !== 'string' || !current || current.length > 128) throw this.incorrectPassword();

    await withLockedOfficeAccount(this.database, user, async (client, account) => {
      if (!verifyPassword(current, account.password_hash)) throw this.incorrectPassword();
      if (current === next) throw new BadRequestException({ code: 'PASSWORD_UNCHANGED', message: 'Choose a different password' });
      await replacePassword(client, user.tenantId, user.id, hashPassword(next));
      await auditOfficeAccount(client, user, 'user.password_changed');
    });
  }

  async requestRecovery(input: { email?: unknown; tenantId?: unknown }) {
    const email = normalizeSignInEmail(input.email);
    if (!email) throw new BadRequestException('Enter a valid email');
    const tenantId = input.tenantId ?? null;
    if (tenantId !== null && !isUuid(tenantId)) throw new BadRequestException('Malformed tenant id');

    if (!this.mail.available || !recoveryUrl()) return;

    // Enqueue the same work for every valid address. The worker alone resolves the account.
    const emailDigest = digest(email).toString('hex');
    await this.jobs.sendThrottled(recoveryQueue, {
      emailDigest, tenantId, requestedAt: Date.now(),
    }, recoveryRequestWindowSeconds, emailDigest + ':' + (tenantId ?? 'all'));
  }

  async reset(input: { token?: unknown; newPassword?: unknown }) {
    const next = validateNewPassword(input.newPassword);
    if (typeof input.token !== 'string' || !/^[a-zA-Z0-9_-]{43}$/.test(input.token)) throw this.invalidLink();
    const tokenDigest = digest(input.token);
    const { rows: [identity] } = await this.database.query<RecoveryAccount>(
      'SELECT * FROM auth_find_password_reset($1)', [tokenDigest],
    );
    if (!identity) throw this.invalidLink();

    const { id, tenant_id: tenantId } = identity;
    await this.database.withTenant(tenantId, id, async (client) => {
      const account = await lockOfficeAccount(client, tenantId, id);
      if (!account?.verified_sign_in_email) throw this.invalidLink();
      const valid = await client.query(
        `SELECT 1 FROM office_password_resets WHERE tenant_id = $1 AND user_id = $2
         AND token_digest = $3 AND expires_at > clock_timestamp()`, [tenantId, id, tokenDigest],
      );
      if (!valid.rowCount) throw this.invalidLink();
      if (verifyPassword(next, account.password_hash)) {
        throw new BadRequestException({ code: 'PASSWORD_UNCHANGED', message: 'Choose a different password' });
      }
      await replacePassword(client, tenantId, id, hashPassword(next));
      await auditOfficeAccount(client, { tenantId, id }, 'user.password_recovered');
    });
  }

  private async deliverRecovery(data: JobData) {
    const link = recoveryUrl();
    const { emailDigest, tenantId, requestedAt } = data;
    if (!link || !this.mail.available ||
        typeof emailDigest !== 'string' || !/^[a-f0-9]{64}$/.test(emailDigest) ||
        (tenantId !== null && !isUuid(tenantId)) ||
        typeof requestedAt !== 'number' || Date.now() - requestedAt >= recoveryRequestWindowSeconds * 1000) return;
    const key = Buffer.from(emailDigest, 'hex');
    const { rows } = await this.database.query<RecoveryAccount>(
      'SELECT * FROM auth_find_recovery_account($1, $2)', [key, tenantId],
    );
    if (rows.length !== 1) return;

    const identity = rows[0];
    const token = randomBytes(32).toString('base64url');
    const mailbox = await this.database.withTenant(identity.tenant_id, identity.id, async (client) => {
      const account = await lockOfficeAccount(client, identity.tenant_id, identity.id);
      const email = account?.verified_sign_in_email;
      if (!email || !digest(email).equals(key)) return;
      const issued = await client.query(
        `INSERT INTO office_password_resets (tenant_id, user_id, token_digest, issued_at, expires_at)
         VALUES ($1, $2, $3, now(), now() + make_interval(mins => $4))
         ON CONFLICT (user_id) DO UPDATE SET token_digest = EXCLUDED.token_digest,
           issued_at = EXCLUDED.issued_at, expires_at = EXCLUDED.expires_at
         WHERE office_password_resets.issued_at <= now() - make_interval(secs => $5)`,
        [identity.tenant_id, identity.id, digest(token), tokenLifetimeMinutes, recoveryRequestWindowSeconds],
      );
      if (issued.rowCount) return email;
    });
    if (!mailbox) return;

    link.hash = new URLSearchParams({ token }).toString();
    try {
      await this.mail.send(mailbox, 'Reset your Jahez Office password',
        `Open this link within ${tokenLifetimeMinutes} minutes to choose a new password:\n\n${link.href}\n\n` +
        'You can ignore this message if you did not request it.');
    } catch {
      // A provider timeout may have accepted the message. Leave the issued link valid until expiry or replacement.
      this.logger.warn('Password recovery email delivery could not be confirmed');
    }
  }

  private incorrectPassword() {
    return new BadRequestException({ code: 'CURRENT_PASSWORD_INVALID', message: 'Current password is incorrect' });
  }

  private invalidLink() {
    return new BadRequestException({ code: 'PASSWORD_RESET_INVALID', message: 'Invalid or expired password reset link' });
  }
}
