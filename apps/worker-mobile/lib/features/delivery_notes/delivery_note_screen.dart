import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../photos/photo_capture.dart';
import '../photos/receipt_photo_controller.dart';
import '../receiving/receiving_repository.dart';
import '../receiving/screens/receipt/receipt_order_editor.dart';
import 'delivery_note_controller.dart';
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
    if (order == null || !mounted || !repository.active) return false;
    final data = await repository.read();
    if (!mounted || !repository.active) return false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(WorkerStrings.of(context).receiving)),
          body: SafeArea(
            child: ReceiptOrderEditor(
              repository: repository,
              order: order,
              data: data,
              photos: widget.photos,
              onDone: () => Navigator.pop(context),
            ),
          ),
        ),
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final photo = _jpeg;
    final noteId = _noteId;
    final backLabel =
        widget.backLabel ??
        (widget.initialNoteId == null ? strings.backToReceiving : strings.done);
    return Scaffold(
      appBar: AppBar(title: Text(strings.deliveryNote)),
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
                        backLabel: backLabel,
                        loadStatus: ({required extract}) =>
                            widget.controller.status(note, extract: extract),
                        onRetake: () => setState(() => _noteId = null),
                        onOpenOrder: _openOrder,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(strings.noMatchingOrderForNote),
                      const SizedBox(height: 12),
                      Card(
                        color: JahezColors.lavender,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.description_outlined),
                                title: Text(strings.deliveryNotePhoto),
                              ),
                              if (photo != null) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.memory(
                                    photo,
                                    height: 210,
                                    fit: BoxFit.contain,
                                    semanticLabel: strings.photoPreview,
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _capture,
                                icon: const Icon(Icons.photo_camera_outlined),
                                label: Text(
                                  photo == null
                                      ? strings.addDeliveryNotePhoto
                                      : strings.retakePhoto,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (_photoFailed) Text(strings.photoUnavailable),
                      if (_saveFailed) Text(strings.deliveryNoteStorageError),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.cloud_upload_outlined),
                        title: Text(strings.deliveryNoteOfflineHelp),
                      ),
                      FilledButton(
                        onPressed: _busy || photo == null ? null : _save,
                        child: Text(strings.saveDeliveryNote),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
