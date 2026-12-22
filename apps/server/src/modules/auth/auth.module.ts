import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { JobsModule } from '../jobs/jobs.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { AccountEmailProvider } from './account-email.provider';
import { OfficeEmailService } from './office-email.service';
import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';
import { OfficePasswordController } from './office-password.controller';
import { OfficePasswordService } from './office-password.service';
import { OfficeProfileController } from './office-profile.controller';
import { OfficeProfileService } from './office-profile.service';

@Module({
  imports: [PlatformModule, TenancyModule, JobsModule],
  controllers: [AuthController, OfficeProfileController, OfficePasswordController],
  providers: [AuthService, OfficeProfileService, OfficeEmailService, OfficePasswordService, AccountEmailProvider],
  exports: [AuthService],
})
export class AuthModule {}