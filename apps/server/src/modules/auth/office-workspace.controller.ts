import { Body, Controller, Get, Header, Patch, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { OfficeWorkspaceService } from './office-workspace.service';

@Controller('auth/workspace')
@UseGuards(AuthGuard)
export class OfficeWorkspaceController {
  constructor(private readonly workspace: OfficeWorkspaceService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  get(@Req() request: AuthenticatedRequest) {
    return this.workspace.get(request.user!);
  }

  @Patch()
  @Header('Cache-Control', 'private, no-store')
  patch(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.workspace.update(request.user!, body ?? {});
  }
}
