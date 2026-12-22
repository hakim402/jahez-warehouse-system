import { type CanActivate, type ExecutionContext, ForbiddenException } from '@nestjs/common';
import { AuthenticatedRequest, isOfficeRole } from '../tenancy/types';
export { photoUpload as catalogPhotoUpload } from '../../platform/photo-upload';

export class OfficeCatalogGuard implements CanActivate {
  canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    if (!isOfficeRole(request.user?.role)) throw new ForbiddenException('Catalog access denied');
    return true;
  }
}
