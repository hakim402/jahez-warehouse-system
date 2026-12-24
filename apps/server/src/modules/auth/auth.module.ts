import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { JobsModule } from '../jobs/jobs.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { AccountEmailProvider } from './account-email.provider';
import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';
import { OfficePasswordController } from './office-password.controller';
import { OfficePasswordService } from './office-password.service';
import { OfficeProfileController } from './office-profile.controller';
import { OfficeAccountActivityController } from './office-account-activity.controller';
import { OfficeAccountActivityService } from './office-account-activity.service';
import { OfficeProfileService } from './office-profile.service';
import { OfficeWorkspaceController } from './office-workspace.controller';
import { OfficeWorkspaceService } from './office-workspace.service';
import { OwnerMfaController } from './owner-mfa.controller';
import { OwnerMfaService } from './owner-mfa.service';
import { SignInBudget } from './sign-in-budget';
import { OfficeAuthController } from './office-auth.controller';

@Module({
  imports: [PlatformModule, TenancyModule, JobsModule],
  controllers: [AuthController, OfficeProfileController, OfficePasswordController, OfficeAccountActivityController,
    OfficeWorkspaceController, OwnerMfaController, OfficeAuthController],
  providers: [AuthService, OfficeProfileService, OfficePasswordService, AccountEmailProvider,
    OfficeAccountActivityService, OfficeWorkspaceService, OwnerMfaService, SignInBudget],
  exports: [AuthService, AccountEmailProvider],
})
export class AuthModule {}
