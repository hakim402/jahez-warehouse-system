import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { JobsModule } from '../jobs/jobs.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { StaffNotificationsController } from './staff-notifications.controller';
import { StaffNotificationsService } from './staff-notifications.service';
import { StaffPushProviders } from './staff-push.providers';

@Module({
  imports: [PlatformModule, JobsModule, TenancyModule],
  controllers: [StaffNotificationsController],
  providers: [StaffNotificationsService, StaffPushProviders],
  exports: [StaffNotificationsService],
})
export class StaffNotificationsModule {}
