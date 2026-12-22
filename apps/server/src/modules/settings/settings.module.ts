import { OwnerGuard } from './owner.guard';
import { Module } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { AuthModule } from '../auth/auth.module';
import { TenancyModule } from '../tenancy/tenancy.module';
import { SettingsController, UsersController } from './settings.controller';
import { SettingsService } from './settings.service';
import { StaffInvitationAcceptanceController, StaffInvitationsController } from './staff-invitations.controller';
import { StaffInvitationsService } from './staff-invitations.service';
@Module({ imports: [PlatformModule, TenancyModule, AuthModule], controllers: [SettingsController, UsersController, StaffInvitationsController, StaffInvitationAcceptanceController], providers: [SettingsService, OwnerGuard, StaffInvitationsService] })
export class SettingsModule {}
