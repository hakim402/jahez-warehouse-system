import 'dart:typed_data';

import 'package:flutter/material.dart';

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
  });

  final WorkerOrderLine line;
  final String orderId;
  final ReceiptPhotoController? photos;

  @override
  State<ReceiptItemPhoto> createState() => _ReceiptItemPhotoState();
}

class _ReceiptItemPhotoState extends State<ReceiptItemPhoto> {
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
        oldWidget.orderId != widget.orderId ||
        oldWidget.line.id != widget.line.id) {
      _local = _readLocal();
    }
  }

  void _refresh() => setState(() => _local = _readLocal());

  Future<Uint8List?> _readLocal() async {
    final controller = widget.photos;
    if (controller == null) return null;
    final lineId = widget.line.id;
    final photos = await controller.list(orderId: widget.orderId);
    final item = photos.reversed
        .where(
          (photo) =>
              photo.orderLineId == lineId &&
              photo.kind == ReceiptPhotoKind.line.name &&
              photo.fileId == null,
        )
        .firstOrNull;
    return item == null ? null : controller.bytes(item.id);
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
      key: ValueKey((widget.orderId, widget.line.id)),
      future: _local,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return bytes == null
            ? const SizedBox.shrink()
            : _thumbnail(MemoryImage(bytes), label);
      },
    );
    final url = widget.line.photoUrl;
    return url == null
        ? local
        : _thumbnail(NetworkImage(url), label, fallback: local);
  }

  Widget _thumbnail(
    ImageProvider<Object> image,
    String label, {
    Widget? fallback,
  }) => Image(
    image: ResizeImage.resizeIfNeeded(112, null, image),
    width: 56,
    height: 56,
    fit: BoxFit.cover,
    semanticLabel: label,
    frameBuilder: (context, child, frame, synchronous) =>
        frame == null && !synchronous
        ? fallback ?? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: child,
            ),
          ),
    errorBuilder: (context, error, stack) =>
        fallback ?? const SizedBox.shrink(),
  );
}
