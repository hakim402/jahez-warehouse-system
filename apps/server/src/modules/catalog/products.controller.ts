import { Body, type CanActivate, Controller, Delete, HttpCode, type ExecutionContext, ForbiddenException, Get, Param, Patch, Post, Req, Res, UploadedFile, UseGuards, UseInterceptors } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import type { Response } from 'express';
import { memoryStorage } from 'multer';
import { maxCatalogPhotoBytes } from './product-photo';
import { AuthGuard } from '../tenancy/auth.guard';
import { AuthenticatedRequest, isOfficeRole } from '../tenancy/types';
import { CatalogService } from './catalog.service';

const ProductPhotoInterceptor = FileInterceptor('photo', {
  storage: memoryStorage(), limits: { fileSize: maxCatalogPhotoBytes + 1, files: 1, fields: 6 },
});

class OfficeProductsGuard implements CanActivate {
  canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (!isOfficeRole(request.user?.role)) throw new ForbiddenException('Catalog access denied');
    return true;
  }
}

@Controller('products')
@UseGuards(AuthGuard, OfficeProductsGuard)
export class ProductsController {
  constructor(private readonly catalog: CatalogService) {}

  @Post()
  @UseInterceptors(ProductPhotoInterceptor)
  create(@Req() request: AuthenticatedRequest, @Body() body: Record<string, unknown>,
    @UploadedFile() photo?: Express.Multer.File) {
    return this.catalog.createProduct(request.user!, body ?? {}, photo);
  }

  @Get()
  list(@Req() request: AuthenticatedRequest) {
    return this.catalog.listProducts(request.user!);
  }

  @Get(':id')
  get(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.catalog.getProduct(request.user!, id);
  }

  @Get('photos/:digest')
  async photo(@Req() request: AuthenticatedRequest, @Param('digest') digest: string, @Res() response: Response) {
    const photo = await this.catalog.getProductPhoto(request.user!, digest);
    response.set({
      'Content-Type': 'image/' + photo.extension,
      'Cache-Control': 'private, no-store',
      'X-Content-Type-Options': 'nosniff',
    }).send(photo.buffer);
  }

  @Delete(':id')
  @HttpCode(204)
  remove(@Req() request: AuthenticatedRequest, @Param('id') id: string) {
    return this.catalog.deleteRecord(request.user!, id, 'product');
  }

  @Patch(':id')
  @UseInterceptors(ProductPhotoInterceptor)
  update(@Req() request: AuthenticatedRequest, @Param('id') id: string, @Body() body: Record<string, unknown>,
    @UploadedFile() photo?: Express.Multer.File) {
    return this.catalog.updateProduct(request.user!, id, body ?? {}, photo);
  }

}
