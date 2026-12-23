import { Body, Controller, Delete, Get, HttpCode, Param, Patch, Post, Put, Query, Req, UseGuards } from '@nestjs/common';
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

  @Get('staff/inbox/sent')
  sent(@Req() request: AuthenticatedRequest, @Query() query: Record<string, unknown>) {
    return this.staff.sent(request.user!, query);
  }

  @Get('staff/message-recipients')
  recipients(@Req() request: AuthenticatedRequest, @Query('warehouseId') warehouseId: string) {
    return this.staff.recipients(request.user!, warehouseId);
  }

  @Post('staff/messages')
  send(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.staff.sendMessage(request.user!, body ?? {});
  }

  @Patch('staff/inbox/read-all')
  @HttpCode(204)
  readAll(@Req() request: AuthenticatedRequest) {
    return this.staff.readAll(request.user!);
  }

  @Patch('staff/inbox/read-attention')
  @HttpCode(204)
  readAttention(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.staff.readAttention(request.user!, body ?? {});
  }

  @Get('staff/inbox/:id')
  item(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Query('includeMessages') include?: string) {
    return this.staff.item(request.user!, id, false, include === '1');
  }

  @Patch('staff/inbox/:id/open')
  open(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Query('includeMessages') include?: string) {
    return this.staff.item(request.user!, id, true, include === '1');
  }

  @Delete('staff/inbox/:id')
  @HttpCode(204)
  dismiss(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.staff.dismiss(request.user!, id);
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
