import {
  BadRequestException, ConflictException, ForbiddenException, HttpException, HttpStatus, Injectable, ServiceUnavailableException,
} from '@nestjs/common';
import { createHash, randomBytes } from 'node:crypto';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedUser, isOfficeRole } from '../tenancy/types';
import { AccountEmailProvider } from './account-email.provider';
import { auditOfficeAccount, withLockedOfficeAccount, withLockedWorkerAccount } from './office-account-transaction';
import { verifyPassword } from './password';
import { normalizeSignInEmail } from './sign-in-email';

const digest = (code: string) => createHash('sha256').update(code).digest('hex');

@Injectable()
export class SignInEmailService {
  constructor(private readonly database: DatabaseService, private readonly delivery: AccountEmailProvider) {}

  workerStatus(user: AuthenticatedUser) {
    return withLockedWorkerAccount(this.database, user, async (client, account) => {
      const { rows: [pending] } = await client.query<{ email: string }>(
        'SELECT email FROM office_email_verifications WHERE user_id = $1 AND session_id = $2 AND expires_at > now()',
        [user.id, user.sessionId],
      );
      return { signInEmail: account.verified_sign_in_email, suggestedSignInEmail: account.suggested_sign_in_email,
        pendingEmail: pending?.email ?? null, emailAvailable: this.delivery.available };
    });
  }

  async request(user: AuthenticatedUser, input: { email?: unknown; currentPassword?: unknown }, worker = false) {
    if (!(worker ? user.role === 'worker' : isOfficeRole(user.role))) throw new ForbiddenException();
    const email = normalizeSignInEmail(input.email);
    const password = input.currentPassword;
    if (!email || typeof password !== 'string' || !password || password.length > 128) {
      throw new BadRequestException('Enter a valid email and current password');
    }
    if (!this.delivery.available) throw new ServiceUnavailableException('Account email is unavailable');
    const code = randomBytes(24).toString('base64url');
    const lock = worker ? withLockedWorkerAccount : withLockedOfficeAccount;
    await lock(this.database, user, async (client, account) => {
      if (!verifyPassword(password, account.password_hash)) {
        throw new BadRequestException({ code: 'CURRENT_PASSWORD_INVALID', message: 'Current password is incorrect' });
      }
      if (account.verified_sign_in_email === email) throw new BadRequestException('This email is already verified');
      const saved = await client.query(
        `INSERT INTO office_email_verifications (user_id, tenant_id, session_id, email, code_hash, issued_at, expires_at)
         VALUES ($1, $2, $3, $4, $5, now(), now() + interval '30 minutes')
         ON CONFLICT (user_id) DO UPDATE SET session_id = EXCLUDED.session_id, email = EXCLUDED.email,
           code_hash = EXCLUDED.code_hash, issued_at = EXCLUDED.issued_at, expires_at = EXCLUDED.expires_at
         WHERE office_email_verifications.issued_at <= now() - interval '1 minute'`,
        [user.id, user.tenantId, user.sessionId, email, digest(code)],
      );
      if (!saved.rowCount) throw new HttpException('Wait one minute between requests', HttpStatus.TOO_MANY_REQUESTS);
    });
    await this.delivery.send(email, worker ? 'Verify your Jahez Worker sign-in email' : 'Verify your Jahez Office sign-in email',
      (worker ? 'Enter this verification code in Worker Mobile Settings:' : 'Enter this verification code in My account in Jahez Office:') + '\n\n' + code +
      '\n\nIt expires in 30 minutes. You can ignore this message if you did not request it.');
  }

  async confirm(user: AuthenticatedUser, value: unknown, worker = false) {
    if (!(worker ? user.role === 'worker' : isOfficeRole(user.role))) throw new ForbiddenException();
    const code = typeof value === 'string' ? value.trim() : '';
    if (!/^[a-z0-9_-]{32}$/i.test(code)) throw this.invalidCode();
    const lock = worker ? withLockedWorkerAccount : withLockedOfficeAccount;
    const previous = await lock(this.database, user, async (client, account) => {
      const { rows: [pending] } = await client.query<{ email: string }>(
        `DELETE FROM office_email_verifications WHERE user_id = $1 AND session_id = $2
         AND code_hash = $3 AND expires_at > now() RETURNING email`, [user.id, user.sessionId, digest(code)],
      );
      if (!pending) throw this.invalidCode();
      try {
        await client.query(
          'UPDATE users SET verified_sign_in_email = $1, suggested_sign_in_email = NULL, version = version + 1 WHERE id = $2 AND tenant_id = $3',
          [pending.email, user.id, user.tenantId],
        );
      } catch (error) {
        if ((error as { constraint?: string }).constraint === 'users_tenant_verified_email_idx') {
          throw new ConflictException('Email is unavailable in this company');
        }
        throw error;
      }
      await auditOfficeAccount(client, user, 'profile.email_verified');
      return account.verified_sign_in_email;
    });
    if (previous) {
      const account = worker ? 'Jahez Worker' : 'Jahez Office';
      await this.delivery.send(previous, `Your ${account} sign-in email changed`,
        `The sign-in email for your ${account} account changed. Contact your company administrator if you did not make this change.`)
        .catch(() => undefined);
    }
  }

  private invalidCode() {
    return new BadRequestException({ code: 'EMAIL_CODE_INVALID', message: 'Invalid or expired verification code' });
  }
}
