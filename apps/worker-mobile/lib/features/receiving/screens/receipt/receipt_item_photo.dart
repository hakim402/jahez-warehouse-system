import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../shared/widgets/product_thumbnail.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../photos/receipt_photo_controller.dart';

class ReceiptItemPhoto extends StatefulWidget {
  const ReceiptItemPhoto({
    super.key,
    required this.line,
    required this.orderId,
    this.photos,
    this.operationId,
    this.size = 56,
    this.padding = const EdgeInsetsDirectional.only(end: 10),
    this.fallback,
  });

  final WorkerOrderLine line;
  final String orderId;
  final String? operationId;
  final ReceiptPhotoController? photos;
  final double size;
  final EdgeInsetsGeometry padding;
  final Widget? fallback;

  @override
  State<ReceiptItemPhoto> createState() => _ReceiptItemPhotoState();
}

class _ReceiptItemPhotoState extends State<ReceiptItemPhoto> {
  String? _fileId;
  Future<Uint8List?>? _uploadedPreview;
  late Future<Uint8List?> _local = _readLocal();

  @override
  void initState() {
    super.initState();
    widget.photos?.addListener(_refresh);
  }

  @override
  void didUpdateWidget(ReceiptItemPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photos != widget.photos) {
      oldWidget.photos?.removeListener(_refresh);
      widget.photos?.addListener(_refresh);
    }
    if (oldWidget.photos != widget.photos ||
        oldWidget.operationId != widget.operationId ||
        oldWidget.orderId != widget.orderId ||
        oldWidget.line.id != widget.line.id) {
      _fileId = null;
      _uploadedPreview = null;
      _local = _readLocal();
    }
  }

  void _refresh() {
    final local = _readLocal();
    setState(() {
      _local = local;
    });
  }

  Future<Uint8List?> _readLocal() async {
    final controller = widget.photos;
    if (controller == null) return null;
    final lineId = widget.line.id;
    final operationId = widget.operationId;
    final photos = await controller.list(
      orderId: operationId == null ? widget.orderId : null,
      operationId: operationId,
    );
    final item = photos.reversed
        .where(
          (photo) =>
              photo.orderLineId == lineId &&
              photo.kind == ReceiptPhotoKind.line.name,
        )
        .firstOrNull;
    if (item == null) return null;
    final fileId = item.fileId;
    if (fileId == null) return controller.bytes(item.id);
    if (_fileId != fileId) {
      _fileId = fileId;
      _uploadedPreview = null;
    }
    final preview = _uploadedPreview ??= controller.preview(item);
    try {
      return await preview;
    } catch (_) {
      if (identical(_uploadedPreview, preview)) _uploadedPreview = null;
      rethrow;
    }
  }

  @override
  void dispose() {
    widget.photos?.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = WorkerStrings.of(context).photoPreview;
    final local = FutureBuilder(
      key: ValueKey((widget.orderId, widget.operationId, widget.line.id)),
      future: _local,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return bytes == null
            ? widget.fallback ?? const SizedBox.shrink()
            : _thumbnail(MemoryImage(bytes), label);
      },
    );
    final url = widget.line.photoUrl;
    return ProductThumbnail(
      reference: url,
      size: widget.size,
      padding: widget.padding,
      fallback: local,
    );
  }

  Widget _thumbnail(
    ImageProvider<Object> image,
    String label, {
    Widget? fallback,
  }) => Image(
    image: ResizeImage.resizeIfNeeded((widget.size * 2).round(), null, image),
    width: widget.size,
    height: widget.size,
    fit: BoxFit.cover,
    semanticLabel: label,
    frameBuilder: (context, child, frame, synchronous) =>
        frame == null && !synchronous
        ? fallback ?? const SizedBox.shrink()
        : Padding(
            padding: widget.padding,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: child,
            ),
          ),
    errorBuilder: (context, error, stack) =>
        fallback ?? const SizedBox.shrink(),
  );
}

/// Keeps product cards aligned when a real catalog/evidence image is unavailable.
class ReceivingProductPhotoFallback extends StatelessWidget {
  const ReceivingProductPhotoFallback({super.key, required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 10),
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFF3EFFC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        Icons.inventory_2_outlined,
        size: size * .4,
        color: const Color(0xFF8069B9),
      ),
    ),
  );
}
