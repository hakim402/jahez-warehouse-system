import { Body, Controller, Get, HttpCode, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { ReceiptReviewsService } from './receipt-reviews.service';

@Controller('warehouses/:warehouseId/receipt-reviews')
@UseGuards(AuthGuard)
export class ReceiptReviewsController {
  constructor(private readonly reviews: ReceiptReviewsService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest, @Param('warehouseId') warehouseId: string, @Query('after') after?: string) {
    return this.reviews.list(request.user!, warehouseId, after);
  }

  @Get(':reviewId')
  detail(@Req() request: AuthenticatedRequest, @Param('warehouseId') warehouseId: string, @Param('reviewId') id: string) {
    return this.reviews.detail(request.user!, warehouseId, id);
  }

  @Post()
  @HttpCode(200)
  open(@Req() request: AuthenticatedRequest, @Param('warehouseId') warehouseId: string, @Body() body: unknown) {
    return this.reviews.open(request.user!, warehouseId, body);
  }

  @Post(':reviewId/:action')
  @HttpCode(200)
  change(
    @Req() request: AuthenticatedRequest, @Param('warehouseId') warehouseId: string,
    @Param('reviewId') id: string, @Param('action') action: string, @Body() body: unknown,
  ) {
    return this.reviews.change(request.user!, warehouseId, id, action, body);
  }
}
