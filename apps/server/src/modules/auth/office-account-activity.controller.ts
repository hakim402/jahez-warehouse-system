import { Controller, Get, Header, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { OfficeAccountActivityService } from './office-account-activity.service';

@Controller('auth/activity')
@UseGuards(AuthGuard)
export class OfficeAccountActivityController {
  constructor(private readonly activity: OfficeAccountActivityService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  list(@Req() request: AuthenticatedRequest, @Query() query: { cursor?: unknown; limit?: unknown }) {
    return this.activity.list(request.user!, query);
  }
}
