import { Body, Controller, Get, Header, Post, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import type { AuthenticatedRequest } from '../tenancy/types';
import { OwnerMfaService } from './owner-mfa.service';

@Controller('auth/mfa')
@UseGuards(AuthGuard)
export class OwnerMfaController {
  constructor(private readonly mfa: OwnerMfaService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  status(@Req() request: AuthenticatedRequest) {
    return this.mfa.status(request.user!);
  }

  @Post('setup')
  @Header('Cache-Control', 'private, no-store')
  begin(@Req() request: AuthenticatedRequest, @Body() body: { currentPassword?: unknown }) {
    return this.mfa.beginSetup(request.user!, body?.currentPassword);
  }

  @Post('confirm')
  @Header('Cache-Control', 'private, no-store')
  confirm(@Req() request: AuthenticatedRequest, @Body() body: { code?: unknown }) {
    return this.mfa.confirmSetup(request.user!, body?.code);
  }
}
