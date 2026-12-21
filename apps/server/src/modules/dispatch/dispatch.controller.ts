import { Body, Controller, Get, Header, Param, Post, Query, Req, StreamableFile, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { DispatchService } from './dispatch.service';

@Controller('dispatches')
@UseGuards(AuthGuard)
export class DispatchController {
  constructor(private readonly dispatches: DispatchService) {}

  @Post()
  confirm(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.dispatches.confirmDispatch(request.user!, body ?? {});
  }

  @Get()
  list(@Req() request: AuthenticatedRequest, @Query() query: Record<string, unknown>) {
    return this.dispatches.listDispatches(request.user!, query);
  }

  @Get(':id')
  get(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Query('warehouseId') warehouseId?: string) {
    return this.dispatches.getDispatch(request.user!, id, warehouseId);
  }

  @Get(':id/picking-list')
  @Header('Cache-Control', 'private, no-store')
  async pickingList(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Query('warehouseId') warehouseId: unknown) {
    const { bytes, fileName } = await this.dispatches.pickingList(request.user!, id, warehouseId);
    return new StreamableFile(bytes, {
      type: 'application/pdf',
      disposition: `attachment; filename="${fileName}"`,
    });
  }
}
