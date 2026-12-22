import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { JobsModule } from '../jobs/jobs.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { DocumentEmailController, DocumentEmailWebhookController } from './document-email.controller';
import { DocumentEmailProvider } from './document-email.provider';
import { DocumentEmailService } from './document-email.service';

@Module({
  imports: [PlatformModule, JobsModule, TenancyModule],
  controllers: [DocumentEmailController, DocumentEmailWebhookController],
  providers: [DocumentEmailProvider, DocumentEmailService],
  exports: [DocumentEmailService],
})
export class DocumentEmailModule {}
