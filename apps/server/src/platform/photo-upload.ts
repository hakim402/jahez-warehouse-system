import { FileInterceptor } from '@nestjs/platform-express';
import { memoryStorage } from 'multer';
import { maxPhotoBytes } from './photo';

export function photoUpload(fields: number) {
  return FileInterceptor('photo', {
    storage: memoryStorage(), limits: { fileSize: maxPhotoBytes + 1, files: 1, fields },
  });
}
