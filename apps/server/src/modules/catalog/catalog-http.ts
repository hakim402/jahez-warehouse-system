import { type CanActivate, type ExecutionContext, ForbiddenException } from '@nestjs/common';
import { FileInterceptor } from '@nestjs/platform-express';
import { memoryStorage } from 'multer';
import { AuthenticatedRequest, isOfficeRole } from '../tenancy/types';
import { maxCatalogPhotoBytes } from './product-photo';

export class OfficeCatalogGuard implements CanActivate {
  canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (!isOfficeRole(request.user?.role)) throw new ForbiddenException('Catalog access denied');
    return true;
  }
}

export function catalogPhotoUpload(fields: number) {
  return FileInterceptor('photo', {
    storage: memoryStorage(), limits: { fileSize: maxCatalogPhotoBytes + 1, files: 1, fields },
  });
}
