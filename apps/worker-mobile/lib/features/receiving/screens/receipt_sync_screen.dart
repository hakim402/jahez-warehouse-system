import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../offline/worker_database.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../../shared/widgets/sync_upload_section.dart';
import '../../delivery_notes/delivery_note_controller.dart';
import '../../delivery_notes/delivery_note_screen.dart';
import '../../delivery_notes/delivery_note_uploads.dart';
import '../../photos/receipt_photo_controller.dart';
import '../../office_requests/office_requests.dart';
import '../../photos/receipt_photo_evidence.dart';
import '../receiving_repository.dart';
import 'receipt/receipt_status_panel.dart';
import '../customer_delivery/customer_delivery_status.dart';
import 'receiving_header.dart';

class ReceiptSyncScreen extends StatelessWidget {
  const ReceiptSyncScreen({
    super.key,
    required this.sync,
    required this.receiving,
    this.photos,
    this.notes,
    this.requests,
    this.warehouseName,
    this.onOpenOffice,
  });

  final ReceiptSyncController sync;
  final ReceivingRepository receiving;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;
  final OfficeRequests? requests;
  final String? warehouseName;
  final VoidCallback? onOpenOffice;

  Future<bool> _hasUploads(Future<List<Object?>>? pending) async {
    try {
      return (await pending)?.isNotEmpty ?? false;
    } catch (_) {
      // Keep upload errors in their own section and avoid a false empty state.
      return true;
    }
  }

  Future<(List<LocalReceipt>, DateTime?, bool)> _read() async {
    final (receipts, checkedAt, hasPhotos, hasNotes) = await (
      sync.history(),
      sync.lastChecked(),
      _hasUploads(photos?.list()),
      _hasUploads(notes?.list()),
    ).wait;
    return (receipts, checkedAt, hasPhotos || hasNotes);
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final settings = requests;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        foregroundColor: JahezColors.deep,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: StreamBuilder<List<OfficeReplyRow>>(
              stream: settings?.drafts.watchPending(settings.owner),
              builder: (context, replies) => ListenableBuilder(
                listenable: Listenable.merge([sync, photos, notes]),
                builder: (context, _) => FutureBuilder(
                  future: _read(),
                  builder: (context, snapshot) {
                    final (receipts, checkedAt, hasUploads) =
                        snapshot.data ?? (<LocalReceipt>[], null, false);
                    final pending = receipts
                        .where((item) => item.acknowledgment == null)
                        .toList();
                    final synced = receipts.where(
                      (item) => item.acknowledgment != null,
                    );
                    final pendingReplies = settings?.active == true
                        ? replies.data ?? const <OfficeReplyRow>[]
                        : const <OfficeReplyRow>[];
                    final ready =
                        snapshot.hasData &&
                        (settings == null || replies.hasData);
                    final failed = snapshot.hasError || replies.hasError;
                    final empty =
                        ready &&
                        !failed &&
                        receipts.isEmpty &&
                        !hasUploads &&
                        pendingReplies.isEmpty;
                    return Column(
                      children: [
                        Expanded(
                          child: WorkerEmptyScrollView(
                            emptyState: empty
                                ? WorkflowEmpty(
                                    title: strings.workflowSyncEmpty,
                                    message: strings.workflowSyncHelp,
                                    illustration: WorkerEmptyIllustration.sync,
                                    completed: true,
                                  )
                                : null,
                            padding: workerWorkflowPadding,
                            children: [
                              WorkflowHeading(
                                strings.syncAndUploads,
                                subtitle: warehouseName,
                              ),
                              if (checkedAt != null)
                                Text(
                                  strings.syncLastChecked(
                                    MaterialLocalizations.of(
                                      context,
                                    ).formatTimeOfDay(
                                      TimeOfDay.fromDateTime(
                                        checkedAt.toLocal(),
                                      ),
                                    ),
                                  ),
                                ),
                              if (sync.busy || !ready && !failed)
                                const LinearProgressIndicator(),
                              if (failed) Text(strings.draftStorageError),
                              if (sync.lastCheckSucceeded == false &&
                                  !empty) ...[
                                const SizedBox(height: 8),
                                WorkflowNotice(
                                  title: strings.homeSyncUnavailable,
                                  message: strings.workflowSyncOfflineHelp,
                                  tone: WorkerTone.attention,
                                  icon: Icons.cloud_off_outlined,
                                ),
                              ],

                              if (pending.isNotEmpty ||
                                  pendingReplies.isNotEmpty)
                                SyncUploadSection(
                                  title: strings.workflowPendingOnDevice,
                                  children: [
                                    for (final receipt in pending)
                                      _ReceiptRow(
                                        key: ValueKey(receipt.operationId),
                                        receipt: receipt,
                                        onTap: () => _open(context, receipt),
                                      ),
                                    for (final reply in pendingReplies)
                                      SyncUploadRow(
                                        icon: Icons.reply,
                                        title: strings.workflowReplyQueued,
                                        subtitle: strings.officeRevision(
                                          reply.revision,
                                        ),
                                        trailing: WorkflowBadge(
                                          strings.syncReceiptPending,
                                          tone: WorkerTone.attention,
                                        ),
                                      ),
                                  ],
                                ),
                              if (synced.isNotEmpty)
                                SyncUploadSection(
                                  title: strings.workflowRecentlySynced,
                                  children: [
                                    for (final receipt in synced)
                                      _ReceiptRow(
                                        key: ValueKey(receipt.operationId),
                                        receipt: receipt,
                                        onTap: () => _open(context, receipt),
                                      ),
                                  ],
                                ),
                              if (photos case final controller?)
                                _PhotoUploads(controller: controller),
                              if (notes case final controller?)
                                DeliveryNoteUploads(
                                  controller: controller,
                                  onOpen: (id) =>
                                      Navigator.of(context).push<void>(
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
                          ),
                        ),
                        WorkflowFooter(
                          child: empty
                              ? OutlinedButton.icon(
                                  onPressed: sync.busy
                                      ? null
                                      : () => sync.sync(refreshQueue: true),
                                  icon: const Icon(Icons.refresh),
                                  label: Text(strings.activityRefresh),
                                )
                              : FilledButton.icon(
                                  onPressed: sync.busy
                                      ? null
                                      : () => sync.sync(refreshQueue: true),
                                  icon: const Icon(Icons.sync),
                                  label: Text(strings.syncNow),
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
      ),
    );
  }

  void _open(BuildContext context, LocalReceipt receipt) {
    if (receipt.customerDelivery) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CustomerDeliveryStatus(
            initial: receipt,
            sync: sync,
            photos: photos,
            onOffice: onOpenOffice,
            requests: requests,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: const ReceivingAppBar(step: 3, centerTitle: true),
          body: SafeArea(
            child: ReceiptStatusPanel(
              initialReceipt: receipt,
              sync: sync,
              photos: photos,
              onOpenOffice: onOpenOffice,
              onDone: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceiptRow extends StatelessWidget {
  const _ReceiptRow({super.key, required this.receipt, required this.onTap});

  final LocalReceipt receipt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final synced = receipt.acknowledgment != null;
    final supplier = receipt.order.supplierFor(
      Localizations.localeOf(context).languageCode,
    );
    final status = synced
        ? strings.syncReceiptSynced
        : receipt.needsReview
        ? strings.syncReceiptReview
        : receipt.failureStatus != null
        ? strings.syncReceiptFailed
        : strings.syncReceiptPending;
    return SyncUploadRow(
      icon: Icons.receipt_long_outlined,
      title: receipt.acknowledgment?.number ?? supplier,
      subtitle: synced
          ? supplier
          : receipt.order.shippingMark ?? receipt.reference,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Semantics(
              label: receiptStatus(strings, receipt),
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: synced
                      ? const Color(0xffdff5e4)
                      : const Color(0xffffeddf),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  status,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: synced
                        ? const Color(0xff17692e)
                        : const Color(0xffa64700),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: JahezColors.deep, size: 22),
        ],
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
          if (snapshot.hasError) {
            return SyncUploadSection(
              title: strings.photosTitle,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(strings.draftStorageError),
                ),
              ],
            );
          }
          if (photos == null || photos.isEmpty) return const SizedBox.shrink();
          final canRetry = photos.any(
            (photo) =>
                photo.fileId == null &&
                photo.retryable &&
                photo.failureStatus != null,
          );
          return SyncUploadSection(
            title: strings.photosTitle,
            action: canRetry
                ? OutlinedButton.icon(
                    onPressed: controller.uploadingId == null
                        ? controller.kick
                        : null,
                    icon: const Icon(Icons.refresh),
                    label: Text(strings.syncRetryPhotos),
                  )
                : null,
            children: [
              for (final photo in photos)
                Builder(
                  builder: (context) {
                    final uploaded = photo.fileId != null;
                    final uploading =
                        !uploaded && controller.uploadingId == photo.id;
                    final failed =
                        !uploaded &&
                        !uploading &&
                        (!photo.retryable || photo.failureStatus != null);
                    final status = uploaded
                        ? strings.photoUploaded
                        : uploading
                        ? strings.photoUploading
                        : !photo.retryable
                        ? strings.photoNeedsReview
                        : photo.failureStatus != null
                        ? strings.syncUploadFailed
                        : photo.entityId != null
                        ? strings.photoWaitingUpload
                        : strings.photoWaitingReceipt;
                    return SyncUploadRow(
                      icon: Icons.image_outlined,
                      title: photoKindLabel(strings, photo.kind),
                      subtitle: status,
                      warning: failed,
                      trailing: Icon(
                        uploaded
                            ? Icons.check_circle_outline
                            : uploading
                            ? Icons.cloud_upload_outlined
                            : failed
                            ? Icons.error_outline
                            : Icons.schedule_outlined,
                        color: uploaded
                            ? const Color(0xff17692e)
                            : failed
                            ? const Color(0xffa64700)
                            : JahezColors.muted,
                        size: 22,
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}
