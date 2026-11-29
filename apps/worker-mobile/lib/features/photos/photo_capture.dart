import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';

import '../../l10n/generated/worker_strings.dart';

Future<ImageSource?> choosePhotoSource(BuildContext context) {
  final strings = WorkerStrings.of(context);
  return showModalBottomSheet<ImageSource>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: Text(strings.camera),
            onTap: () => Navigator.pop(context, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(strings.photoLibrary),
            onTap: () => Navigator.pop(context, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
}

Future<Uint8List?> captureWorkerPhoto(
  ImagePicker picker,
  ImageSource source,
  bool Function() active,
) async {
  final file = await picker.pickImage(
    source: source,
    maxWidth: 1800,
    maxHeight: 1800,
    requestFullMetadata: false,
  );
  if (file == null || !active()) return null;
  final jpeg = await compute(_makeWorkerJpeg, await file.readAsBytes());
  return active() ? jpeg : null;
}

Uint8List _makeWorkerJpeg(Uint8List input) {
  final decoded = image.decodeImage(input);
  if (decoded == null) throw const FormatException('Unsupported image');
  final oriented = image.bakeOrientation(decoded);
  final resized = oriented.width > 1800 || oriented.height > 1800
      ? image.copyResize(
          oriented,
          width: oriented.width >= oriented.height ? 1800 : null,
          height: oriented.height > oriented.width ? 1800 : null,
        )
      : oriented;
  resized.exif = image.ExifData();
  resized.iccProfile = null;
  resized.textData = null;
  return image.encodeJpg(resized, quality: 82);
}
