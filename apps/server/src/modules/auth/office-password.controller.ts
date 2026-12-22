import { Body, Controller, HttpCode, HttpStatus, Post, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { OfficePasswordService } from './office-password.service';

@Controller('auth/password')
export class OfficePasswordController {
  constructor(private readonly passwords: OfficePasswordService) {}

  @Post('change')
  @HttpCode(HttpStatus.NO_CONTENT)
  @UseGuards(AuthGuard)
  change(@Req() request: AuthenticatedRequest, @Body() body: { currentPassword?: unknown; newPassword?: unknown }) {
    return this.passwords.change(request.user!, body ?? {});
  }

  @Post('recovery')
  @HttpCode(HttpStatus.ACCEPTED)
  async requestRecovery(@Body() body: { email?: unknown; tenantId?: unknown }) {
    await this.passwords.requestRecovery(body ?? {});
    return { status: 'accepted' };
  }

  @Post('reset')
  @HttpCode(HttpStatus.NO_CONTENT)
  reset(@Body() body: { token?: unknown; newPassword?: unknown }) {
    return this.passwords.reset(body ?? {});
  }
}
