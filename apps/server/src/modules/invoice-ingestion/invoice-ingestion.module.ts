import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { ExpensesModule } from '../expenses/expenses.module';
import { JobsModule } from '../jobs/jobs.module';
import { OrdersModule } from '../orders/orders.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { ExtractionService } from './extraction.service';
import { DeliveryNotesController } from './delivery-notes.controller';
import { DeliveryNotesService } from './delivery-notes.service';
import { IngestionJobRunner } from './ingestion-job.runner';
import { IngestionController } from './ingestion.controller';
import { IngestionService } from './ingestion.service';

@Module({
  imports: [PlatformModule, TenancyModule, JobsModule, OrdersModule, ExpensesModule],
  controllers: [IngestionController, DeliveryNotesController],
  providers: [ExtractionService, IngestionService, IngestionJobRunner, DeliveryNotesService],
  exports: [IngestionService, DeliveryNotesService],
})
export class InvoiceIngestionModule {}
