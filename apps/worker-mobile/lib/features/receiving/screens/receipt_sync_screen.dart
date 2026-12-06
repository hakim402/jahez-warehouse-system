import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../offline/receiving_receipt.dart';
import '../../delivery_notes/delivery_note_controller.dart';
import '../../delivery_notes/delivery_note_screen.dart';
import '../../delivery_notes/delivery_note_uploads.dart';
import '../receiving_repository.dart';
import 'receipt/receipt_status_panel.dart';
import 'receiving_header.dart';
import '../../photos/receipt_photo_controller.dart';
import '../../photos/receipt_photo_evidence.dart';

class ReceiptSyncScreen extends StatelessWidget {
  const ReceiptSyncScreen({
    super.key,
    required this.sync,
    required this.receiving,
    this.photos,
    this.notes,
  });

  final ReceiptSyncController sync;
  final ReceivingRepository receiving;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;

  Future<(List<LocalReceipt>, DateTime?)> _read() async =>
      (await sync.history(), await sync.lastChecked());

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.syncAndUploads)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListenableBuilder(
              listenable: sync,
              builder: (context, _) => FutureBuilder(
                future: _read(),
                builder: (context, snapshot) {
                  final (receipts, checkedAt) =
                      snapshot.data ?? (<LocalReceipt>[], null);
                  final theme = Theme.of(context);
                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (checkedAt != null)
                        Text(
                          strings.receiptLastSync(
                            MaterialLocalizations.of(context).formatTimeOfDay(
                              TimeOfDay.fromDateTime(checkedAt.toLocal()),
                            ),
                          ),
                        ),
                      if (sync.busy) const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                      Card(
                        color: JahezColors.lavender,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.receipt_long_outlined),
                              title: Text(
                                strings.receiptsTitle,
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            if (snapshot.hasError)
                              ListTile(title: Text(strings.draftStorageError))
                            else if (receipts.isEmpty && snapshot.hasData)
                              ListTile(title: Text(strings.noReceiptSyncItems)),
                            for (final receipt in receipts)
                              ListTile(
                                leading: Icon(
                                  receipt.acknowledgment == null
                                      ? Icons.inventory_2_outlined
                                      : Icons.check_circle_outline,
                                ),
                                title: Text(
                                  receipt.acknowledgment?.number ??
                                      receipt.order.supplierFor(
                                        Localizations.localeOf(
                                          context,
                                        ).languageCode,
                                      ),
                                ),
                                subtitle: Text(receiptStatus(strings, receipt)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _open(context, receipt),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: sync.busy
                            ? null
                            : () => sync.sync(refreshQueue: true),
                        child: Text(strings.syncNow),
                      ),
                      if (photos case final controller?)
                        _PhotoUploads(controller: controller),
                      if (notes case final controller?)
                        DeliveryNoteUploads(
                          controller: controller,
                          onOpen: (id) => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => DeliveryNoteScreen(
                                controller: controller,
                                receiving: receiving,
                                initialNoteId: id,
                                photos: photos,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, LocalReceipt receipt) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: const ReceivingAppBar(step: 3, centerTitle: true),
          body: SafeArea(
            child: ReceiptStatusPanel(
              initialReceipt: receipt,
              sync: sync,
              photos: photos,
              onDone: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoUploads extends StatelessWidget {
  const _PhotoUploads({required this.controller});

  final ReceiptPhotoController controller;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.list(),
        builder: (context, snapshot) {
          final photos = snapshot.data;
          if (photos == null || photos.isEmpty) return const SizedBox.shrink();
          return Card(
            color: JahezColors.lavender,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.photo_library_outlined),
                  title: Text(
                    strings.photosTitle,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                for (final photo in photos)
                  ListTile(
                    title: Text(photoKindLabel(strings, photo.kind)),
                    subtitle: Text(
                      photo.fileId != null
                          ? strings.photoUploaded
                          : controller.uploadingId == photo.id
                          ? strings.photoUploading
                          : !photo.retryable
                          ? strings.photoNeedsReview
                          : photo.failureStatus != null
                          ? strings.photoFailed
                          : photo.entityId != null
                          ? strings.photoWaitingUpload
                          : strings.photoWaitingReceipt,
                    ),
                  ),
                if (photos.any(
                  (photo) =>
                      photo.fileId == null &&
                      photo.retryable &&
                      photo.failureStatus != null,
                ))
                  TextButton(
                    onPressed: controller.kick,
                    child: Text(strings.retryPhoto),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
