import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { JobsModule } from '../jobs/jobs.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { WhatsAppOfficeController, WhatsAppWebhookController } from './whatsapp.controller';
import { WhatsAppDeliveryService } from './whatsapp-delivery.service';
import { WhatsAppProvider } from './whatsapp-provider';

@Module({
  imports: [PlatformModule, JobsModule, TenancyModule],
  controllers: [WhatsAppOfficeController, WhatsAppWebhookController],
  providers: [WhatsAppDeliveryService, WhatsAppProvider],
  exports: [WhatsAppDeliveryService],
})
export class WhatsAppModule {}
