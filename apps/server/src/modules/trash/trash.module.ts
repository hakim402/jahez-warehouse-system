import { Controller, Delete, Get, HttpCode, Module, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { PlatformModule } from '../../platform/platform.module';
import { RealtimeModule } from '../realtime/realtime.module';
import { JobsModule } from '../jobs/jobs.module';
import { OwnerGuard } from '../settings/owner.guard';
import { AuthGuard } from '../tenancy/auth.guard';
import { TenancyModule } from '../tenancy/tenancy.module';
import { AuthenticatedRequest } from '../tenancy/types';
import { TrashService } from './trash.service';

@Controller('trash')
@UseGuards(AuthGuard, OwnerGuard)
class TrashController {
  constructor(private readonly trash: TrashService) {}

  @Get()
  list(@Req() request: AuthenticatedRequest, @Query() query: { page?: string; kind?: string; search?: string }) {
    return this.trash.list(request.user!, query);
  }

  @Post(':id/restore')
  restore(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.trash.restore(request.user!, id);
  }

  @Delete(':id')
  @HttpCode(204)
  remove(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.trash.remove(request.user!, id);
  }
}

@Module({
  imports: [PlatformModule, TenancyModule, JobsModule, RealtimeModule],
  controllers: [TrashController],
  providers: [TrashService, OwnerGuard],
})
export class TrashModule {}
