import { Body, Controller, Get, Header, HttpCode, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { OwnerGuard } from './owner.guard';
import { SettingsInput } from './settings-input';
import { StaffInvitationsService } from './staff-invitations.service';

@Controller('settings/invitations')
@UseGuards(AuthGuard, OwnerGuard)
export class StaffInvitationsController {
  constructor(private readonly invitations: StaffInvitationsService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  list(@Req() request: AuthenticatedRequest, @Query('cursor') cursor: unknown) {
    return this.invitations.list(request.user!, cursor);
  }

  @Post()
  create(@Req() request: AuthenticatedRequest, @Body() body: SettingsInput) {
    return this.invitations.create(request.user!, body ?? {});
  }

  @Post(':id/resend')
  @HttpCode(200)
  resend(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.invitations.resend(request.user!, id);
  }

  @Post(':id/revoke')
  @HttpCode(200)
  revoke(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.invitations.revoke(request.user!, id);
  }
}

@Controller('auth/invitations')
export class StaffInvitationAcceptanceController {
  constructor(private readonly invitations: StaffInvitationsService) {}

  @Post('accept')
  @Header('Cache-Control', 'private, no-store')
  accept(@Body() body: SettingsInput) {
    return this.invitations.accept(body ?? {});
  }
}
