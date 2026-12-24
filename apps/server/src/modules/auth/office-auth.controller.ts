import { Body, Controller, ForbiddenException, Header, HttpCode, Post, Req, Res, UnauthorizedException } from '@nestjs/common';
import type { CookieOptions, Request, Response } from 'express';
import { isUuid } from '../tenancy/types';
import { AuthService, type AuthTokens, type LoginInput } from './auth.service';
import { SignInBudget, signInRequest } from './sign-in-budget';

const refreshCookie = '__Host-jahez-office-refresh';
const cookieOptions: CookieOptions = { httpOnly: true, secure: true, sameSite: 'strict', path: '/' };

function requireOfficeOrigin(request: Request) {
  const { origin, host } = request.headers;
  let url: URL | undefined;
  try { if (origin) url = new URL(origin); } catch { /* Malformed origin is denied below. */ }
  const local = url?.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  if (!url || origin !== url.origin || url.host !== host || (!local && url.protocol !== 'https:') ||
    request.headers['x-jahez-office'] !== '1') {
    throw new ForbiddenException('Office sign-in requires a same-origin request');
  }
}

function officeSession(request: Request, sessionId: unknown) {
  const cookies = request.headers.cookie?.split(';').map(cookie => cookie.trim())
    .filter(cookie => cookie.startsWith(refreshCookie + '=')) ?? [];
  const token = cookies.length === 1 ? cookies[0].slice(refreshCookie.length + 1) : '';
  if (!isUuid(sessionId) || !/^[0-9a-f]{64}$/.test(token)) throw new UnauthorizedException('Invalid Office session');
  return { sessionId, token };
}

function setOfficeSession(response: Response, tokens: AuthTokens) {
  const { refreshToken, ...browser } = tokens;
  response.cookie(refreshCookie, refreshToken, cookieOptions);
  return browser;
}

@Controller('auth/office')
export class OfficeAuthController {
  constructor(private readonly auth: AuthService, private readonly budget: SignInBudget) {}

  @Post('login')
  @Header('Cache-Control', 'private, no-store')
  async login(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: LoginInput) {
    requireOfficeOrigin(request);
    const result = await signInRequest(this.budget, request, response,
      () => this.auth.login(body ?? {}, request.headers['user-agent'], false, true));
    return 'status' in result ? result : setOfficeSession(response, result);
  }

  @Post('login/mfa')
  @Header('Cache-Control', 'private, no-store')
  async completeMfa(@Req() request: Request, @Res({ passthrough: true }) response: Response,
    @Body() body: { challengeToken?: unknown; code?: unknown }) {
    requireOfficeOrigin(request);
    const result = await signInRequest(this.budget, request, response,
      () => this.auth.completeMfa(body?.challengeToken, body?.code, request.headers['user-agent'], true));
    return setOfficeSession(response, result);
  }

  @Post('session/refresh')
  @Header('Cache-Control', 'private, no-store')
  async refresh(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: { sessionId?: unknown }) {
    requireOfficeOrigin(request);
    const { sessionId, token } = officeSession(request, body?.sessionId);
    return setOfficeSession(response, await this.auth.refresh(token, request.headers['user-agent'], sessionId));
  }

  @Post('session/logout')
  @HttpCode(204)
  @Header('Cache-Control', 'private, no-store')
  async logout(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: { sessionId?: unknown }) {
    requireOfficeOrigin(request);
    const { sessionId, token } = officeSession(request, body?.sessionId);
    await this.auth.logoutOffice(token, sessionId);
    response.clearCookie(refreshCookie, cookieOptions);
  }
}
