import { Body, Controller, Delete, Get, HttpCode, Param, Patch, Put, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { StaffNotificationsService } from './staff-notifications.service';

@Controller()
@UseGuards(AuthGuard)
export class StaffNotificationsController {
  constructor(private readonly staff: StaffNotificationsService) {}

  @Get('staff/inbox')
  inbox(@Req() request: AuthenticatedRequest, @Query() query: Record<string, unknown>) {
    return this.staff.list(request.user!, query);
  }

  @Get('staff/inbox/:id')
  item(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.staff.item(request.user!, id, false);
  }

  @Patch('staff/inbox/:id/open')
  open(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.staff.item(request.user!, id, true);
  }

  @Get('staff/push')
  push(@Req() request: AuthenticatedRequest) {
    return this.staff.availability(request.user!);
  }

  @Put('staff/push')
  bind(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.staff.bind(request.user!, body ?? {});
  }

  @Delete('staff/push/:provider')
  @HttpCode(204)
  unbind(@Req() request: AuthenticatedRequest, @Param('provider') provider: string) {
    return this.staff.unbind(request.user!, provider);
  }

  @Get('warehouses/:warehouseId/staff-review-settings')
  settings(@Req() request: AuthenticatedRequest, @Param('warehouseId') warehouse: string) {
    return this.staff.settings(request.user!, warehouse);
  }

  @Put('warehouses/:warehouseId/staff-review-settings')
  saveSettings(@Req() request: AuthenticatedRequest, @Param('warehouseId') warehouse: string,
    @Body() body: Record<string, unknown>,
  ) {
    return this.staff.settings(request.user!, warehouse, body ?? {});
  }
}
