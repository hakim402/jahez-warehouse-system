const catalogPhotoPrefix = '/api/v1/products/photos/';
final _catalogDigest = RegExp(r'^[0-9a-f]{64}$');

String? catalogPhotoDigest(String? reference) {
  if (reference == null || !reference.startsWith(catalogPhotoPrefix)) {
    return null;
  }
  final digest = reference.substring(catalogPhotoPrefix.length);
  return _catalogDigest.hasMatch(digest) ? digest : null;
}

/// Uploaded photos use a private catalog reference. Existing HTTPS links
/// are supported as ordinary images without forwarding the worker session.
String? productPhotoReference(Object? value) {
  if (value is! String) return null;
  final reference = value.trim();
  if (catalogPhotoDigest(reference) != null) return reference;
  final uri = Uri.tryParse(reference);
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri.toString()
      : null;
}
