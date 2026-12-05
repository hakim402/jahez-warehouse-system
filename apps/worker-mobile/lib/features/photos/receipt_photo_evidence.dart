import 'package:flutter/material.dart';

import '../../api/receipt_evidence.dart';
import '../../api/worker_order.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import 'photo_capture.dart';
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
    this.compact = false,
  });

  final ReceiptPhotoController controller;
  final WorkerOrder order;
  final List<ReceiptPhotoKind> kinds;
  final String? orderLineId;
  final String? operationId;
  final bool damageNeeded;
  final bool compact;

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
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.compact)
                _compactActions(context, strings)
              else ...[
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
              ],
              if (_busy) const LinearProgressIndicator(),
              if (snapshot.hasError) Text(strings.photoUnavailable),
              if (widget.damageNeeded &&
                  snapshot.hasData &&
                  !photos.any(
                    (photo) => photo.kind == ReceiptPhotoKind.damage.name,
                  ))
                Text(strings.damagePhotoMissing),
              if (photos.isNotEmpty) const SizedBox(height: 8),
              if (photos.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final photo in photos) _preview(context, photo),
                  ],
                ),
            ],
          );
          return widget.compact
              ? content
              : Card(
                  color: JahezColors.lavender,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: content,
                  ),
                );
        },
      ),
    );
  }

  Widget _compactActions(BuildContext context, WorkerStrings strings) {
    if (widget.kinds.contains(ReceiptPhotoKind.receipt)) {
      return TextButton.icon(
        onPressed: _busy ? null : () => _capture(ReceiptPhotoKind.receipt),
        style: TextButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          backgroundColor: JahezColors.lavender,
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: const Icon(Icons.photo_camera_outlined),
        label: Text(strings.addReceiptPhoto),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          strings.receivingPhotos,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: JahezColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (index, kind) in widget.kinds.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 12, endIndent: 12),
                ListTile(
                  title: Text(photoKindLabel(strings, kind.name)),
                  trailing: const Icon(Icons.add, color: JahezColors.deep),
                  onTap: _busy ? null : () => _capture(kind),
                  enabled: !_busy,
                  minTileHeight: 48,
                ),
              ],
            ],
          ),
        ),
      ],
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
    final source = await choosePhotoSource(context);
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
