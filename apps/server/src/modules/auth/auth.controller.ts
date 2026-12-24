import { Body, Controller, Delete, Get, Header, Headers, HttpCode, HttpStatus, Param, Post, Req, Res, UseGuards } from '@nestjs/common';
import type { Request, Response } from 'express';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { AuthService, type LoginInput } from './auth.service';
import { SignInBudget, signInRequest } from './sign-in-budget';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService, private readonly budget: SignInBudget) {}

  @Post('login')
  @Header('Cache-Control', 'private, no-store')
  login(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: LoginInput) {
    return signInRequest(this.budget, request, response, () => this.auth.login(body ?? {}, request.headers['user-agent']));
  }

  @Post('login/worker-email')
  @Header('Cache-Control', 'private, no-store')
  workerEmailLogin(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: LoginInput) {
    return signInRequest(this.budget, request, response, () => this.auth.login(body ?? {}, request.headers['user-agent'], true));
  }

  @Post('login/mfa')
  @Header('Cache-Control', 'private, no-store')
  completeMfa(@Req() request: Request, @Res({ passthrough: true }) response: Response, @Body() body: { challengeToken?: unknown; code?: unknown }) {
    return signInRequest(this.budget, request, response, () => this.auth.completeMfa(body?.challengeToken, body?.code, request.headers['user-agent']));
  }

  @Post('refresh')
  @Header('Cache-Control', 'private, no-store')
  refresh(@Headers('user-agent') userAgent: string | undefined, @Body() body: { refreshToken?: unknown }) {
    return this.auth.refresh(body?.refreshToken, userAgent);
  }

  @Post('logout')
  @HttpCode(HttpStatus.OK)
  @UseGuards(AuthGuard)
  async logout(@Req() request: AuthenticatedRequest) {
    await this.auth.logout(request.user!);
    return { status: 'ok' };
  }

  @Get('sessions')
  @Header('Cache-Control', 'private, no-store')
  @UseGuards(AuthGuard)
  listSessions(@Req() request: AuthenticatedRequest) {
    return this.auth.listSessions(request.user!);
  }

  @Post('sessions/revoke-others')
  @HttpCode(HttpStatus.OK)
  @UseGuards(AuthGuard)
  revokeOthers(@Req() request: AuthenticatedRequest) {
    return this.auth.revokeOtherSessions(request.user!);
  }

  @Delete('sessions/:id')
  @UseGuards(AuthGuard)
  async revokeSession(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    await this.auth.revokeSession(request.user!, id);
    return { status: 'ok' };
  }
}
