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
import '../../offline/worker_database.dart';
import 'delivery_note_progress.dart';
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
    final backLabel = widget.backLabel ?? strings.done;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        centerTitle: true,
        title: Text(strings.deliveryNote),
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
                      pending: (note) => _pending(note, backLabel),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      children: [
        WorkflowHero(
          title: strings.noteCaptureTitle,
          subtitle: strings.noteCaptureHelp,
          illustration: 'assets/brand/home-delivery-note.png',
          illustrationSize: const Size(58, 58),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              strings.deliveryNotePhoto,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            WorkflowBadge(
              _jpeg == null
                  ? strings.deliveryNotePhotoRequired
                  : strings.noteReadyToSave,
              tone: _jpeg == null ? WorkerTone.accent : WorkerTone.success,
            ),
          ],
        ),
        const SizedBox(height: 10),
        _photoCard(strings),
        const SizedBox(height: 12),
        WorkflowPanel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lightbulb_outline, color: JahezColors.deep),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.noteBeforeSaving,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    _qualityHint(strings.noteCorners),
                    const SizedBox(height: 4),
                    _qualityHint(strings.noteSharp),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _qualityHint(String label) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(Icons.check, size: 18, color: WorkerTone.success.foreground),
      const SizedBox(width: 8),
      Expanded(child: Text(label)),
    ],
  );

  Widget _photoCard(WorkerStrings strings) {
    final photo = _jpeg;
    final buttonLabel = photo == null
        ? strings.addDeliveryNotePhoto
        : strings.retakePhoto;
    return WorkflowPanel(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: photo == null
                ? Image.asset(
                    'assets/brand/delivery-note-photo.png',
                    height: 150,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  )
                : Image.memory(
                    photo,
                    height: 190,
                    fit: BoxFit.contain,
                    semanticLabel: strings.photoPreview,
                  ),
          ),
          const SizedBox(height: 10),
          if (photo == null)
            FilledButton.icon(
              onPressed: _busy ? null : _capture,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(buttonLabel, textAlign: TextAlign.center),
            )
          else
            OutlinedButton.icon(
              onPressed: _busy ? null : _capture,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(buttonLabel, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }

  Widget _pending(DeliveryNote note, String backLabel) {
    final strings = WorkerStrings.of(context);
    final uploading = widget.controller.uploadingId == note.id;
    final failed = !note.retryable || note.failureStatus != null;
    final status = uploading
        ? strings.photoUploading
        : !note.retryable
        ? strings.deliveryNoteRejected
        : failed
        ? strings.photoFailed
        : strings.photoWaitingUpload;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            children: [
              WorkflowHero(
                title: uploading
                    ? strings.photoUploading
                    : failed
                    ? status
                    : strings.deliveryStatusSaved,
                subtitle: strings.noteKeepWorking,
                illustration: 'assets/brand/home-delivery-note.png',
                illustrationSize: const Size(58, 58),
              ),
              const SizedBox(height: 10),
              Text(
                [
                  strings.deliveryNoteReference(note.id.split('-').first),
                  ?widget.receiving.warehouseName,
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              DeliveryNoteAttachment(
                status: status,
                uploaded: false,
                capturedAt: note.capturedAt,
                loadPhoto: () => widget.controller.preview(note),
              ),
              const SizedBox(height: 12),
              DeliveryNoteProgress(
                uploaded: false,
                uploading: uploading,
                uploadIssue: failed && !uploading ? status : null,
                action: !uploading && note.retryable
                    ? OutlinedButton.icon(
                        onPressed: widget.controller.retry,
                        icon: const Icon(Icons.refresh),
                        label: Text(strings.retryPhoto),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
              WorkflowPanel(
                color: JahezColors.lavender,
                child: Text(strings.deliveryNoteUploadsConnected),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(backLabel),
        ),
      ],
    );
  }

  Widget _saveActions(WorkerStrings strings) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      decoration: const BoxDecoration(
        color: Colors.white,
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
