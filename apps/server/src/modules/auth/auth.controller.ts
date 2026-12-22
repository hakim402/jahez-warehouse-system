import { Body, Controller, Delete, Get, Header, Headers, HttpCode, HttpStatus, Param, Post, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { AuthService } from './auth.service';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Post('login')
  @Header('Cache-Control', 'private, no-store')
  login(@Headers('user-agent') userAgent: string | undefined, @Body() body: { phone?: unknown; email?: unknown; password?: unknown; tenantId?: unknown; deviceId?: unknown }) {
    return this.auth.login(body ?? {}, userAgent);
  }

  @Post('login/worker-email')
  @Header('Cache-Control', 'private, no-store')
  workerEmailLogin(@Headers('user-agent') userAgent: string | undefined, @Body() body: { phone?: unknown; email?: unknown; password?: unknown; tenantId?: unknown; deviceId?: unknown }) {
    return this.auth.login(body ?? {}, userAgent, true);
  }

  @Post('login/mfa')
  @Header('Cache-Control', 'private, no-store')
  completeMfa(@Headers('user-agent') userAgent: string | undefined, @Body() body: { challengeToken?: unknown; code?: unknown }) {
    return this.auth.completeMfa(body?.challengeToken, body?.code, userAgent);
  }

  @Post('refresh')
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
