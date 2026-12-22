import {
  Body, Controller, Delete, Get, Header, HttpCode, HttpStatus, Patch, Put, Req, StreamableFile,
  UploadedFile, UseGuards, UseInterceptors,
} from '@nestjs/common';
import { photoUpload } from '../../platform/photo-upload';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { OfficeProfileService } from './office-profile.service';

@Controller('auth/profile')
@UseGuards(AuthGuard)
export class OfficeProfileController {
  constructor(private readonly profile: OfficeProfileService) {}

  @Get()
  @Header('Cache-Control', 'private, no-store')
  get(@Req() request: AuthenticatedRequest) {
    return this.profile.get(request.user!);
  }

  @Patch()
  @HttpCode(HttpStatus.NO_CONTENT)
  updateName(@Req() request: AuthenticatedRequest, @Body() body: { name?: unknown }) {
    return this.profile.updateName(request.user!, body?.name);
  }

  @Get('photo')
  @Header('Cache-Control', 'private, no-store')
  @Header('X-Content-Type-Options', 'nosniff')
  async getPhoto(@Req() request: AuthenticatedRequest) {
    const photo = await this.profile.getPhoto(request.user!);
    return new StreamableFile(photo.buffer, { type: 'image/' + photo.extension });
  }

  @Put('photo')
  @UseInterceptors(photoUpload(0))
  @HttpCode(HttpStatus.NO_CONTENT)
  setPhoto(@Req() request: AuthenticatedRequest, @UploadedFile() file?: { buffer: Buffer }) {
    return this.profile.setPhoto(request.user!, file?.buffer);
  }

  @Delete('photo')
  @HttpCode(HttpStatus.NO_CONTENT)
  removePhoto(@Req() request: AuthenticatedRequest) {
    return this.profile.removePhoto(request.user!);
  }
}
