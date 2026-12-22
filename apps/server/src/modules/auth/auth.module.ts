import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { AccountEmailProvider } from './account-email.provider';
import { OfficeEmailService } from './office-email.service';
import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';
import { OfficeProfileController } from './office-profile.controller';
import { OfficeProfileService } from './office-profile.service';

@Module({
  imports: [PlatformModule, TenancyModule],
  controllers: [AuthController, OfficeProfileController],
  providers: [AuthService, OfficeProfileService, OfficeEmailService, AccountEmailProvider],
  exports: [AuthService],
})
export class AuthModule {}