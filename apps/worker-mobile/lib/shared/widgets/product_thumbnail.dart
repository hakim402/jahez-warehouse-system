import 'package:flutter/material.dart';

import '../../api/product_photo.dart';
import '../../app/session/session_controller.dart';
import '../../l10n/generated/worker_strings.dart';

/// Lives above the navigator so thumbnails on pushed routes use the same
/// signed-in warehouse. Changes to the session invalidate old image requests.
class ProductPhotoScope extends InheritedWidget {
  const ProductPhotoScope({
    super.key,
    required this.session,
    required this.scope,
    required super.child,
  });

  final SessionController session;
  final String? scope;

  static ProductPhotoScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProductPhotoScope>();

  @override
  bool updateShouldNotify(ProductPhotoScope oldWidget) =>
      scope != oldWidget.scope || session != oldWidget.session;
}

class ProductThumbnail extends StatefulWidget {
  const ProductThumbnail({
    super.key,
    required this.reference,
    required this.size,
    required this.fallback,
    this.padding = EdgeInsets.zero,
    this.catalog = false,
  });

  final String? reference;
  final bool catalog;
  final double size;
  final Widget fallback;
  final EdgeInsetsGeometry padding;

  @override
  State<ProductThumbnail> createState() => _ProductThumbnailState();
}

class _ProductThumbnailState extends State<ProductThumbnail> {
  ProductPhotoScope? _scope;
  String? _reference;
  double? _size;
  bool? _catalog;
  Future<ImageProvider<Object>?>? _image;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update(ProductPhotoScope.of(context));
  }

  @override
  void didUpdateWidget(ProductThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update(_scope);
  }

  void _update(ProductPhotoScope? scope) {
    final reference = productPhotoReference(widget.reference);
    if (_reference == reference &&
        _size == widget.size &&
        _catalog == widget.catalog &&
        _scope?.scope == scope?.scope &&
        _scope?.session == scope?.session) {
      return;
    }
    _evict();
    _scope = scope;
    _reference = reference;
    _size = widget.size;
    _catalog = widget.catalog;
    _image = _read(reference, scope, widget.size);
  }

  Future<ImageProvider<Object>?> _read(
    String? reference,
    ProductPhotoScope? scope,
    double size,
  ) async {
    if (reference == null) return null;
    try {
      final digest = catalogPhotoDigest(reference);
      final sessionScope = scope?.scope;
      final ImageProvider<Object> provider;
      if (digest != null) {
        if (scope == null || sessionScope == null) return null;
        final bytes = await scope.session.catalogPhotoContent(
          sessionScope,
          digest,
          catalog: widget.catalog,
        );
        if (scope.session.receivingScope != sessionScope) return null;
        provider = MemoryImage(bytes);
      } else {
        provider = NetworkImage(reference);
      }
      return ResizeImage.resizeIfNeeded((size * 3).round(), null, provider);
    } catch (_) {
      return null;
    }
  }

  void _evict() {
    // Catalog thumbnails are memory-only and must not keep the decoded
    // previous worker's private image in Flutter's image cache.
    _image?.then<void>((provider) {
      if (provider != null) provider.evict();
    });
  }

  @override
  void dispose() {
    _evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reference == null) return widget.fallback;
    return FutureBuilder<ImageProvider<Object>?>(
      key: ValueKey((_reference, _scope?.scope, widget.size)),
      future: _image,
      builder: (context, snapshot) {
        final provider = snapshot.data;
        if (provider == null) return widget.fallback;
        return Image(
          image: provider,
          width: widget.size,
          height: widget.size,
          fit: BoxFit.cover,
          semanticLabel: WorkerStrings.of(context).photoPreview,
          frameBuilder: (context, child, frame, synchronous) =>
              frame == null && !synchronous
              ? widget.fallback
              : Padding(
                  padding: widget.padding,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: child,
                  ),
                ),
          errorBuilder: (context, error, stack) => widget.fallback,
        );
      },
    );
  }
}
