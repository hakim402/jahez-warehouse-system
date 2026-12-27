import { Body, Controller, Get, HttpCode, HttpStatus, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { ReceivingService } from './receiving.service';

@Controller('receipts')
@UseGuards(AuthGuard)
export class ReceivingController {
  constructor(private readonly receiving: ReceivingService) {}

  @Post('confirm')
  @HttpCode(HttpStatus.OK)
  confirm(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>) {
    return this.receiving.confirmReceipt(request.user!, body ?? {});
  }

  @Get('customers')
  customers(@Req() request: AuthenticatedRequest, @Query('warehouseId') warehouse: string, @Query('q') query?: string) {
    return this.receiving.customers(request.user!, warehouse, query);
  }

  @Get('catalog')
  catalog(@Req() request: AuthenticatedRequest, @Query('warehouseId') warehouse: string, @Query('q') query?: string) {
    return this.receiving.catalogProducts(request.user!, warehouse, query);
  }

  @Get(':id')
  get(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.receiving.getReceipt(request.user!, id);
  }

  @Get(':id/evidence')
  evidence(
    @Req() request: AuthenticatedRequest,
    @Param('id') id: string,
    @Query('after') after?: string,
  ) {
    return this.receiving.getReceiptEvidence(request.user!, id, after);
  }
}