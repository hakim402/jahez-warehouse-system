import { Body, Controller, Delete, HttpCode, Get, Param, Patch, Post, Query, Req, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest } from '../tenancy/types';
import { catalogPhotoUpload, OfficeCatalogGuard } from './catalog-http';
import { CatalogService } from './catalog.service';

const PartyPhotoInterceptor = catalogPhotoUpload(11);

@Controller('parties')
@UseGuards(AuthGuard, OfficeCatalogGuard)
export class PartiesController {
  constructor(private readonly catalog: CatalogService) {}

  @Post()
  @UseInterceptors(PartyPhotoInterceptor)
  create(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>,
    @UploadedFile() photo?: Express.Multer.File) {
    return this.catalog.createParty(request.user!, body ?? {}, photo);
  }

  @Get()
  list(@Req() request: AuthenticatedRequest, @Query('type') type?: string) {
    return this.catalog.listParties(request.user!, type);
  }

  @Get(':id')
  get(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.catalog.getParty(request.user!, id);
  }

  @Delete(':id')
  @HttpCode(204)
  remove(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.catalog.deleteRecord(request.user!, id, 'party');
  }

  @Patch(':id')
  @UseInterceptors(PartyPhotoInterceptor)
  update(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Body() body: Record<string, unknown>,
    @UploadedFile() photo?: Express.Multer.File) {
    return this.catalog.updateParty(request.user!, id, body ?? {}, photo);
  }
}
