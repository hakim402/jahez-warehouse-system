import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/receipt_evidence.dart';
import '../../api/worker_order.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import 'receipt_photo_controller.dart';

class ReceiptPhotoEvidence extends StatefulWidget {
  const ReceiptPhotoEvidence({
    super.key,
    required this.controller,
    required this.order,
    required this.kinds,
    this.orderLineId,
    this.operationId,
    this.damageNeeded = false,
  });

  final ReceiptPhotoController controller;
  final WorkerOrder order;
  final List<ReceiptPhotoKind> kinds;
  final String? orderLineId;
  final String? operationId;
  final bool damageNeeded;

  @override
  State<ReceiptPhotoEvidence> createState() => _ReceiptPhotoEvidenceState();
}

class _ReceiptPhotoEvidenceState extends State<ReceiptPhotoEvidence> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.list(
          operationId: widget.operationId,
          orderId: widget.operationId == null ? widget.order.id : null,
        ),
        builder: (context, snapshot) {
          final photos =
              snapshot.data
                  ?.where(
                    (photo) =>
                        photo.orderLineId == widget.orderLineId &&
                        widget.kinds.any((kind) => kind.name == photo.kind),
                  )
                  .toList() ??
              const <ReceiptPhoto>[];
          return Card(
            color: JahezColors.lavender,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.kinds.contains(ReceiptPhotoKind.receipt))
                    Text(
                      strings.receiptPhotos,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  for (final kind in widget.kinds)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _capture(kind),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(_addLabel(strings, kind)),
                    ),
                  if (_busy) const LinearProgressIndicator(),
                  if (snapshot.hasError) Text(strings.photoUnavailable),
                  if (widget.damageNeeded &&
                      snapshot.hasData &&
                      !photos.any(
                        (photo) => photo.kind == ReceiptPhotoKind.damage.name,
                      ))
                    Text(strings.damagePhotoMissing),
                  if (photos.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final photo in photos) _preview(context, photo),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _preview(BuildContext context, ReceiptPhoto photo) {
    final strings = WorkerStrings.of(context);
    return SizedBox(
      width: 105,
      child: Column(
        children: [
          if (photo.fileId != null)
            const SizedBox(height: 62, child: Icon(Icons.check_circle_outline))
          else
            FutureBuilder(
              future: widget.controller.bytes(photo.id),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                return bytes == null
                    ? const SizedBox(
                        height: 62,
                        child: Icon(Icons.image_outlined),
                      )
                    : GestureDetector(
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (context) => Dialog(
                            child: InteractiveViewer(
                              child: Image.memory(
                                bytes,
                                semanticLabel: strings.photoPreview,
                              ),
                            ),
                          ),
                        ),
                        child: Image.memory(
                          bytes,
                          height: 62,
                          width: 105,
                          fit: BoxFit.cover,
                          cacheWidth: 210,
                          semanticLabel: strings.photoPreview,
                        ),
                      );
              },
            ),
          Text(
            photoKindLabel(strings, photo.kind),
            textAlign: TextAlign.center,
          ),
          if (widget.operationId == null)
            IconButton(
              tooltip: strings.removePhoto,
              onPressed: _busy ? null : () => _remove(photo.id),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    );
  }

  Future<void> _remove(String id) async {
    try {
      await widget.controller.removeDraft(id);
    } catch (_) {
      _showError();
    }
  }

  Future<void> _capture(ReceiptPhotoKind kind) async {
    final strings = WorkerStrings.of(context);
    final source = await showModalBottomSheet<ImageSource>(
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
    if (source == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.controller.capture(
        source: source,
        order: widget.order,
        kind: kind,
        orderLineId: widget.orderLineId,
        operationId: widget.operationId,
      );
    } catch (_) {
      _showError();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(WorkerStrings.of(context).photoUnavailable)),
    );
  }
}

String _addLabel(WorkerStrings strings, ReceiptPhotoKind kind) =>
    switch (kind) {
      ReceiptPhotoKind.receipt => strings.addReceiptPhoto,
      ReceiptPhotoKind.line => strings.addLinePhoto,
      ReceiptPhotoKind.piece => strings.addPiecePhoto,
      ReceiptPhotoKind.damage => strings.addDamagePhoto,
    };

String photoKindLabel(WorkerStrings strings, String kind) =>
    switch (ReceiptPhotoKind.values.byName(kind)) {
      ReceiptPhotoKind.receipt => strings.receiptPhotos,
      ReceiptPhotoKind.line => strings.linePhotos,
      ReceiptPhotoKind.piece => strings.piecePhoto,
      ReceiptPhotoKind.damage => strings.damagePhoto,
    };
