import { Body, Controller, Get, Header, HttpCode, HttpStatus, Post, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { SignInEmailService } from './sign-in-email.service';

@Controller('auth/worker-email')
@UseGuards(AuthGuard)
export class WorkerEmailController {
  constructor(private readonly email: SignInEmailService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  status(@Req() request: AuthenticatedRequest) {
    return this.email.workerStatus(request.user!);
  }

  @Post('request')
  @HttpCode(HttpStatus.NO_CONTENT)
  requestCode(@Req() request: AuthenticatedRequest, @Body() body: { email?: unknown; currentPassword?: unknown }) {
    return this.email.request(request.user!, body ?? {}, true);
  }

  @Post('confirm')
  @HttpCode(HttpStatus.NO_CONTENT)
  confirm(@Req() request: AuthenticatedRequest, @Body() body: { code?: unknown }) {
    return this.email.confirm(request.user!, body?.code, true);
  }
}
