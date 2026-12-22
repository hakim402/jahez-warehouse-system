import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { WhatsAppModule } from '../customer-whatsapp/whatsapp.module';
import { DocumentEmailModule } from '../document-email/document-email.module';
import { ExportsModule } from '../exports/exports.module';
import { InventoryModule } from '../inventory/inventory.module';
import { RealtimeModule } from '../realtime/realtime.module';
import { StaffNotificationsModule } from '../staff-notifications/staff-notifications.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { FindingsController } from './findings.controller';
import { FindingsService } from './findings.service';
import { ReceiptReleaseService } from './receipt-release.service';
import { ReceiptReviewDashboard } from './receipt-review-dashboard';
import { ReceiptReviewDashboardController, ReceiptReviewsController } from './receipt-reviews.controller';
import { ReceiptReviewsService } from './receipt-reviews.service';
import { ReceivingController } from './receiving.controller';
import { ReceivingService } from './receiving.service';

@Module({
  imports: [PlatformModule, TenancyModule, InventoryModule, RealtimeModule, StaffNotificationsModule, ExportsModule, WhatsAppModule, DocumentEmailModule],
  controllers: [ReceivingController, FindingsController, ReceiptReviewsController, ReceiptReviewDashboardController],
  providers: [ReceivingService, FindingsService, ReceiptReviewsService, ReceiptReleaseService, ReceiptReviewDashboard],
  exports: [ReceivingService],
})
export class ReceivingModule {}
