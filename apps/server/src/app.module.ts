import { SettingsModule } from './modules/settings/settings.module';
import { Module } from '@nestjs/common';
import { HealthController } from './health.controller';
import { AuthModule } from './modules/auth/auth.module';
import { CatalogModule } from './modules/catalog/catalog.module';
import { DispatchModule } from './modules/dispatch/dispatch.module';
import { ExpensesModule } from './modules/expenses/expenses.module';
import { ExportsModule } from './modules/exports/exports.module';
import { FilesModule } from './modules/files/files.module';
import { InventoryModule } from './modules/inventory/inventory.module';
import { InvoiceIngestionModule } from './modules/invoice-ingestion/invoice-ingestion.module';
import { JobsModule } from './modules/jobs/jobs.module';
import { OrdersModule } from './modules/orders/orders.module';
import { RealtimeModule } from './modules/realtime/realtime.module';
import { ReceivingModule } from './modules/receiving/receiving.module';
import { SyncModule } from './modules/sync/sync.module';
import { TrashModule } from './modules/trash/trash.module';
import { TenancyModule } from './modules/tenancy/tenancy.module';
import { PlatformModule } from './platform/platform.module';

@Module({
  imports: [SettingsModule, PlatformModule, TenancyModule, AuthModule, CatalogModule, DispatchModule, ExpensesModule, ExportsModule, FilesModule, InventoryModule, InvoiceIngestionModule, JobsModule, OrdersModule, ReceivingModule, SyncModule, RealtimeModule, TrashModule],
  controllers: [HealthController],
})
export class AppModule {}
