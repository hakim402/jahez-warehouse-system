import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { InventoryModule } from '../inventory/inventory.module';
import { RealtimeModule } from '../realtime/realtime.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { FindingsController } from './findings.controller';
import { FindingsService } from './findings.service';
import { ReceiptReleaseService } from './receipt-release.service';
import { ReceiptReviewsController } from './receipt-reviews.controller';
import { ReceiptReviewsService } from './receipt-reviews.service';
import { ReceivingController } from './receiving.controller';
import { ReceivingService } from './receiving.service';

@Module({
  imports: [PlatformModule, TenancyModule, InventoryModule, RealtimeModule],
  controllers: [ReceivingController, FindingsController, ReceiptReviewsController],
  providers: [ReceivingService, FindingsService, ReceiptReviewsService, ReceiptReleaseService],
  exports: [ReceivingService],
})
export class ReceivingModule {}
