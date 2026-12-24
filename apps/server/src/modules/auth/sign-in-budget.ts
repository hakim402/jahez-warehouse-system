import { HttpException, Inject, Injectable, Logger } from '@nestjs/common';
import { createHmac } from 'node:crypto';
import { isIP } from 'node:net';
import type { Request, Response } from 'express';
import { DatabaseService } from '../../platform/database.service';
import { SERVER_CONFIG, type ServerConfig } from '../../platform/server-config';

const limits = {
  network: { attempts: 180, seconds: 60 },
  identifier: { attempts: 12, seconds: 300 },
  account: { attempts: 8, seconds: 300 },
} as const;

type Budget = keyof typeof limits;
type Reservation = { key: Buffer; expiresAt: string };

@Injectable()
export class SignInBudget {
  private readonly logger = new Logger(SignInBudget.name);
  private nextCleanup = 0;

  constructor(private readonly database: DatabaseService, @Inject(SERVER_CONFIG) private readonly config: ServerConfig) {}

  clientAddress(request: Request) {
    const header = request.headers['x-forwarded-for'];
    if (this.config.authProxyHops && typeof header === 'string') {
      const trusted = header.split(',').at(-this.config.authProxyHops)?.trim();
      if (trusted && isIP(trusted)) return trusted;
    }
    return request.socket.remoteAddress ?? 'unknown';
  }

  async reserve(budget: Budget, scope: string): Promise<Reservation> {
    const { attempts, seconds } = limits[budget];
    const key = createHmac('sha256', this.config.jwtSecret).update(JSON.stringify(['sign-in', budget, scope])).digest();
    const { rows: [reservation] } = await this.database.query<{ expiresAt: string }>(
      `INSERT INTO sign_in_budgets AS budget (budget_key, attempts, expires_at)
       VALUES ($1, 1, now() + $2 * interval '1 second')
       ON CONFLICT (budget_key) DO UPDATE SET
         attempts = CASE WHEN budget.expires_at <= now() THEN 1 ELSE budget.attempts + 1 END,
         expires_at = CASE WHEN budget.expires_at <= now() THEN EXCLUDED.expires_at ELSE budget.expires_at END
       WHERE budget.expires_at <= now() OR budget.attempts < $3
       RETURNING expires_at::text AS "expiresAt"`, [key, seconds, attempts],
    );
    if (budget === 'network' && Date.now() >= this.nextCleanup) {
      this.nextCleanup = Date.now() + 15_000;
      void this.database.query(`DELETE FROM sign_in_budgets WHERE budget_key IN (
        SELECT budget_key FROM sign_in_budgets WHERE expires_at <= now()
        ORDER BY expires_at LIMIT 4096 FOR UPDATE SKIP LOCKED
      ) AND expires_at <= now()`).catch(() => this.logger.warn('Sign-in budget cleanup failed'));
    }
    if (reservation) return { key, ...reservation };
    const { rows: [current] } = await this.database.query<{ seconds: number }>(
      `SELECT greatest(1, ceil(extract(epoch FROM expires_at - now())))::int AS seconds
       FROM sign_in_budgets WHERE budget_key = $1`, [key],
    );
    throw new HttpException({ code: 'SIGN_IN_RATE_LIMITED', message: 'Too many sign-in attempts', retryAfter: current?.seconds ?? 1 }, 429);
  }

  async credit(reservation: Reservation) {
    await this.database.query(`UPDATE sign_in_budgets SET attempts = greatest(0, attempts - 1)
      WHERE budget_key = $1 AND expires_at = $2::timestamptz`, [reservation.key, reservation.expiresAt]);
  }
}

export async function signInRequest<T>(budget: SignInBudget, request: Request, response: Response, authenticate: () => Promise<T>) {
  try {
    await budget.reserve('network', budget.clientAddress(request));
    return await authenticate();
  } catch (error) {
    if (error instanceof HttpException && error.getStatus() === 429) {
      const details = error.getResponse();
      const retry = typeof details === 'object' && 'retryAfter' in details ? details.retryAfter : 300;
      if (typeof retry === 'number') response.setHeader('Retry-After', retry.toString());
    }
    throw error;
  }
}
