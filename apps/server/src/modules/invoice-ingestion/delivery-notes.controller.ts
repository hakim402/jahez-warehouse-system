import { Controller, Get, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { DeliveryNotesService } from './delivery-notes.service';

@Controller('delivery-notes')
@UseGuards(AuthGuard)
export class DeliveryNotesController {
  constructor(private readonly notes: DeliveryNotesService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest, @Query('warehouseId') warehouseId: string) {
    return this.notes.list(request.user!, warehouseId);
  }

  @Get(':fileId')
  get(@Req() request: AuthenticatedRequest, @Param('fileId') fileId: string) {
    return this.notes.get(request.user!, fileId);
  }

  @Post(':fileId/extract')
  extract(@Req() request: AuthenticatedRequest, @Param('fileId') fileId: string) {
    return this.notes.extract(request.user!, fileId, true);
  }

  @Post(':fileId/retake')
  retake(@Req() request: AuthenticatedRequest, @Param('fileId') fileId: string) {
    return this.notes.requestRetake(request.user!, fileId);
  }
}
