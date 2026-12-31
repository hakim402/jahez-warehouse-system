import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../photos/photo_capture.dart';
import '../photos/receipt_photo_controller.dart';
import '../receiving/receiving_repository.dart';
import '../receiving/screens/receipt/receipt_order_editor.dart';
import 'delivery_note_controller.dart';
import '../../shared/widgets/worker_workflow.dart';
import 'delivery_note_review.dart';
import 'delivery_note_uploads.dart';

class DeliveryNoteScreen extends StatefulWidget {
  const DeliveryNoteScreen({
    super.key,
    required this.controller,
    required this.receiving,
    this.photos,
    this.initialNoteId,
    this.backLabel,
  });

  final DeliveryNoteController controller;
  final ReceivingRepository receiving;
  final ReceiptPhotoController? photos;
  final String? initialNoteId;
  final String? backLabel;

  @override
  State<DeliveryNoteScreen> createState() => _DeliveryNoteScreenState();
}

class _DeliveryNoteScreenState extends State<DeliveryNoteScreen> {
  Uint8List? _jpeg;
  DateTime? _capturedAt;
  late String? _noteId = widget.initialNoteId;
  bool _busy = false;
  bool _photoFailed = false;
  bool _saveFailed = false;

  Future<void> _capture() async {
    final source = await choosePhotoSource(context);
    if (source == null || !mounted) return;
    setState(() {
      _busy = true;
      _photoFailed = false;
      _saveFailed = false;
    });
    try {
      final jpeg = await widget.controller.capture(source);
      if (!mounted || jpeg == null) return;
      setState(() {
        _jpeg = jpeg;
        _capturedAt = DateTime.now().toUtc();
      });
    } catch (_) {
      if (mounted) setState(() => _photoFailed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final jpeg = _jpeg;
    final capturedAt = _capturedAt;
    if (_busy || jpeg == null || capturedAt == null) return;
    setState(() {
      _busy = true;
      _saveFailed = false;
    });
    try {
      final id = await widget.controller.save(jpeg, capturedAt);
      if (!mounted || id == null) return;
      setState(() {
        _noteId = id;
        _jpeg = null;
      });
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _openOrder(String id) async {
    final repository = widget.receiving;
    final order = await repository.readyOrder(id);
    if (order == null || order.id != id || !mounted || !repository.active) {
      return false;
    }
    final data = await repository.read();
    if (!mounted || !repository.active) return false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => ReceiptOrderEditor(
          repository: repository,
          order: order,
          data: data,
          photos: widget.photos,
          onDone: () => Navigator.pop(context),
        ),
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final noteId = _noteId;
    final backLabel =
        widget.backLabel ??
        (widget.initialNoteId == null ? strings.backToReceiving : strings.done);
    return Scaffold(
      backgroundColor: noteId == null ? Colors.white : workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: noteId == null
            ? Colors.white
            : workerWorkflowBackground,
        foregroundColor: JahezColors.deep,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: noteId != null
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: DeliveryNoteUploads(
                      controller: widget.controller,
                      noteId: noteId,
                      backLabel: backLabel,
                      review: (note) => DeliveryNoteReview(
                        key: ValueKey(note.id),
                        noteReference: note.id.split('-').first,
                        capturedAt: note.capturedAt,
                        loadPhoto: () => widget.controller.preview(note),
                        warehouseName: widget.receiving.warehouseName,
                        backLabel: backLabel,
                        loadStatus: ({required extract}) =>
                            widget.controller.status(note, extract: extract),
                        onRetake: () => setState(() => _noteId = null),
                        onOpenOrder: _openOrder,
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _captureContent(strings)),
                      _saveActions(strings),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _captureContent(WorkerStrings strings) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strings.deliveryNote, style: text.headlineMedium),
                    const SizedBox(height: 4),
                    Text(
                      strings.noMatchingOrderForNote,
                      style: text.bodyLarge?.copyWith(color: JahezColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xfffff1e9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.description_outlined,
                  color: JahezColors.ink,
                  size: 26,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(strings.deliveryNotePhoto, style: text.titleMedium),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: JahezColors.lavender,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  strings.deliveryNotePhotoRequired,
                  style: text.labelMedium?.copyWith(color: JahezColors.deep),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _photoCard(strings, (constraints.maxHeight * .27).clamp(110, 190)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.light_mode_outlined, color: JahezColors.deep),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  strings.deliveryNoteLightingHint,
                  style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _photoCard(WorkerStrings strings, double illustrationHeight) {
    final text = Theme.of(context).textTheme;
    final photo = _jpeg;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: JahezColors.lavender,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (photo == null)
                Image.asset(
                  'assets/brand/delivery-note-photo.png',
                  height: illustrationHeight,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                )
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      photo,
                      height: 210,
                      fit: BoxFit.contain,
                      semanticLabel: strings.photoPreview,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (photo == null) ...[
                      Text(
                        strings.deliveryNoteAddClearPhoto,
                        textAlign: TextAlign.center,
                        style: text.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        strings.deliveryNoteFrameHint,
                        textAlign: TextAlign.center,
                        style: text.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    FilledButton.icon(
                      onPressed: _busy ? null : _capture,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: Text(
                        photo == null
                            ? strings.addDeliveryNotePhoto
                            : strings.retakePhoto,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _saveActions(WorkerStrings strings) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: JahezColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: JahezColors.lavender,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_upload_outlined,
                  size: 28,
                  color: JahezColors.deep,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.deliveryNoteSavesLocally,
                        style: text.bodyMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        strings.deliveryNoteUploadsConnected,
                        style: text.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          if (_photoFailed || _saveFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _photoFailed
                      ? strings.photoUnavailable
                      : strings.deliveryNoteStorageError,
                  style: text.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            ),
          FilledButton.icon(
            onPressed: _busy || _jpeg == null ? null : _save,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 56),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.save_outlined),
            label: Text(strings.saveDeliveryNote, textAlign: TextAlign.center),
          ),
          if (_jpeg == null) ...[
            const SizedBox(height: 8),
            Text(
              strings.deliveryNoteAddPhotoToContinue,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: JahezColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}
