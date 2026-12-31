import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../offline/customer_delivery.dart';
import '../../../offline/worker_database.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../../shared/widgets/sync_upload_section.dart';
import '../../../shared/widgets/worker_photo_preview.dart';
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

class ReceiptSyncScreen extends StatefulWidget {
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

  @override
  State<ReceiptSyncScreen> createState() => _ReceiptSyncScreenState();
}

typedef _UploadCounts = ({int waiting, int attention, int total});

enum _SyncFilter { recent, photos, notes, receipts, waiting, attention }

class _ReceiptSyncScreenState extends State<ReceiptSyncScreen> {
  _SyncFilter _filter = _SyncFilter.recent;
  bool _showAll = false;
  ReceiptSyncController get sync => widget.sync;
  ReceivingRepository get receiving => widget.receiving;
  ReceiptPhotoController? get photos => widget.photos;
  DeliveryNoteController? get notes => widget.notes;
  OfficeRequests? get requests => widget.requests;
  VoidCallback? get onOpenOffice => widget.onOpenOffice;

  Future<
    (
      List<LocalReceipt>,
      DateTime?,
      _UploadCounts?,
      _UploadCounts?,
      List<CustomerDelivery>,
    )
  >
  _read() async {
    final (receipts, checkedAt, photoCount, noteCount, drafts) = await (
      sync.history(),
      sync.lastChecked(),
      photos == null
          ? Future<_UploadCounts?>.value((waiting: 0, attention: 0, total: 0))
          : photos!
                .list()
                .then<_UploadCounts?>(
                  (items) => (
                    waiting: items.where((item) => item.fileId == null).length,
                    attention: items
                        .where(
                          (item) =>
                              item.fileId == null &&
                              (!item.retryable || item.failureStatus != null),
                        )
                        .length,
                    total: items.length,
                  ),
                )
                .catchError((Object _) => null),
      notes == null
          ? Future<_UploadCounts?>.value((waiting: 0, attention: 0, total: 0))
          : notes!
                .list()
                .then<_UploadCounts?>(
                  (items) => (
                    waiting: items.where((item) => item.fileId == null).length,
                    attention: items
                        .where(
                          (item) =>
                              item.fileId == null &&
                              (!item.retryable || item.failureStatus != null),
                        )
                        .length,
                    total: items.length,
                  ),
                )
                .catchError((Object _) => null),
      _filter == _SyncFilter.photos
          ? _photoDrafts()
          : Future.value(<CustomerDelivery>[]),
    ).wait;
    return (receipts, checkedAt, photoCount, noteCount, drafts);
  }

  Future<List<CustomerDelivery>> _photoDrafts() async {
    try {
      final drafts = await receiving.customerDrafts();
      return receiving.active ? drafts : [];
    } catch (_) {
      // Missing optional context must not hide the worker's saved photos.
      return [];
    }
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
        title: Text(strings.syncAndUploads),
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
                    final (
                      receipts,
                      checkedAt,
                      photoCounts,
                      noteCounts,
                      drafts,
                    ) = snapshot.data ??
                        (
                          <LocalReceipt>[],
                          null,
                          null,
                          null,
                          <CustomerDelivery>[],
                        );
                    final photoCount = photoCounts?.waiting;
                    final noteCount = noteCounts?.waiting;
                    final pending = receipts
                        .where((item) => item.acknowledgment == null)
                        .toList();
                    final synced = receipts.where(
                      (item) => item.acknowledgment != null,
                    );
                    final visibleReceipts =
                        (_filter == _SyncFilter.recent
                                ? synced
                                : _filter == _SyncFilter.receipts
                                ? receipts
                                : pending.where(
                                    (item) =>
                                        item.needsReview ||
                                        item.failureStatus != null,
                                  ))
                            .toList();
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
                        photoCount == 0 &&
                        noteCount == 0 &&
                        pendingReplies.isEmpty;
                    final selectedEmpty =
                        ready &&
                        !failed &&
                        snapshot.connectionState == ConnectionState.done &&
                        switch (_filter) {
                          _SyncFilter.recent ||
                          _SyncFilter.receipts => visibleReceipts.isEmpty,
                          _SyncFilter.photos => photoCounts?.total == 0,
                          _SyncFilter.notes => noteCounts?.total == 0,
                          _SyncFilter.waiting =>
                            pending.isEmpty &&
                                pendingReplies.isEmpty &&
                                photoCount == 0 &&
                                noteCount == 0,
                          _SyncFilter.attention =>
                            visibleReceipts.isEmpty &&
                                photoCounts?.attention == 0 &&
                                noteCounts?.attention == 0,
                        };
                    final (emptyTitle, emptyHelp) = switch (_filter) {
                      _SyncFilter.attention => (
                        strings.syncNothingAttention,
                        strings.syncNothingAttentionHelp,
                      ),
                      _SyncFilter.waiting => (
                        strings.workflowSyncEmpty,
                        strings.syncNothingWaitingHelp,
                      ),
                      _SyncFilter.photos => (
                        strings.syncNoPhotos,
                        strings.syncNoPhotosHelp,
                      ),
                      _SyncFilter.notes => (
                        strings.syncNoNotes,
                        strings.syncNoNotesHelp,
                      ),
                      _SyncFilter.recent || _SyncFilter.receipts => (
                        strings.syncNoReceipts,
                        strings.syncNoReceiptsHelp,
                      ),
                    };
                    final allSent =
                        ready &&
                        !failed &&
                        !sync.busy &&
                        sync.lastCheckSucceeded == true &&
                        pending.isEmpty &&
                        pendingReplies.isEmpty &&
                        photoCount == 0 &&
                        noteCount == 0;
                    return Column(
                      children: [
                        Expanded(
                          child: WorkerEmptyScrollView(
                            emptyState: selectedEmpty
                                ? WorkflowEmpty(
                                    title: emptyTitle,
                                    message: emptyHelp,
                                    illustration: WorkerEmptyIllustration.sync,
                                    completed:
                                        _filter == _SyncFilter.attention ||
                                        _filter == _SyncFilter.waiting,
                                  )
                                : null,
                            padding: workerWorkflowPadding,
                            children: [
                              WorkflowHero(
                                title:
                                    _filter == _SyncFilter.photos &&
                                        photoCounts != null
                                    ? photoCounts.waiting > 0
                                          ? strings.syncPhotosToSend(
                                              photoCounts.waiting,
                                            )
                                          : strings.syncPhotosCurrent
                                    : allSent
                                    ? strings.syncAllCurrent
                                    : strings.syncAndUploads,
                                subtitle:
                                    _filter == _SyncFilter.photos &&
                                        photoCounts != null
                                    ? photos?.uploadingId != null
                                          ? strings.photoUploading
                                          : photoCounts.waiting > 0
                                          ? strings.syncPhotoQueueSummary(
                                              photoCounts.attention,
                                              photoCounts.waiting -
                                                  photoCounts.attention,
                                            )
                                          : strings.syncPhotosSentHelp
                                    : allSent
                                    ? strings.syncAllSentHelp
                                    : sync.lastCheckSucceeded == false
                                    ? strings.workflowSyncOfflineHelp
                                    : strings.workflowSyncHelp,
                                illustration: 'assets/brand/sync-cloud.png',
                                illustrationSize: _filter == _SyncFilter.photos
                                    ? const Size(60, 54)
                                    : const Size(76, 64),
                              ),
                              const SizedBox(height: 12),
                              WorkflowPanel(
                                child: Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.circle,
                                          size: 10,
                                          color: sync.lastCheckSucceeded == true
                                              ? WorkerTone.success.foreground
                                              : WorkerTone.attention.foreground,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            sync.lastCheckSucceeded == true
                                                ? strings.syncConnected
                                                : sync.lastCheckSucceeded ==
                                                      false
                                                ? strings.homeSyncUnavailable
                                                : strings.syncUnchecked,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      checkedAt == null
                                          ? strings.syncUnchecked
                                          : strings.syncLastChecked(
                                              MaterialLocalizations.of(
                                                context,
                                              ).formatTimeOfDay(
                                                TimeOfDay.fromDateTime(
                                                  checkedAt.toLocal(),
                                                ),
                                              ),
                                            ),
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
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

                              if (_filter != _SyncFilter.photos)
                                const SizedBox(height: 12),
                              if (_filter != _SyncFilter.photos)
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Text(
                                      '${strings.homeReceiptsPending}: ${pending.length + pendingReplies.length}',
                                    ),
                                    Text(
                                      '${strings.photosTitle}: ${photoCount ?? '—'}',
                                    ),
                                  ],
                                ),
                              const SizedBox(height: 12),
                              WorkflowPanel(
                                padding: const EdgeInsets.all(4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          spacing: 8,
                                          children: [
                                            for (final option in [
                                              (
                                                _SyncFilter.recent,
                                                strings.syncTabRecently,
                                              ),
                                              (
                                                _SyncFilter.photos,
                                                strings.photosTitle,
                                              ),
                                              (
                                                _SyncFilter.notes,
                                                strings.syncTabNote,
                                              ),
                                            ])
                                              ChoiceChip(
                                                label: Text(option.$2),
                                                selected: _filter == option.$1,
                                                showCheckmark: false,
                                                selectedColor: JahezColors.deep,
                                                labelStyle: TextStyle(
                                                  color: _filter == option.$1
                                                      ? Colors.white
                                                      : JahezColors.deep,
                                                ),
                                                onSelected: (_) => setState(
                                                  () => _filter = option.$1,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    PopupMenuButton<_SyncFilter>(
                                      tooltip: strings.syncFilterMore,
                                      onSelected: (value) =>
                                          setState(() => _filter = value),
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: _SyncFilter.receipts,
                                          child: Text(
                                            strings.syncFilterReceipts,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: _SyncFilter.waiting,
                                          child: Text(
                                            strings.workflowPendingOnDevice,
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: _SyncFilter.attention,
                                          child: Text(
                                            strings.syncFilterAttention,
                                          ),
                                        ),
                                      ],
                                      initialValue: _filter,
                                      icon: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color:
                                              [
                                                _SyncFilter.receipts,
                                                _SyncFilter.waiting,
                                                _SyncFilter.attention,
                                              ].contains(_filter)
                                              ? JahezColors.deep
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.more_horiz,
                                          color:
                                              [
                                                _SyncFilter.receipts,
                                                _SyncFilter.waiting,
                                                _SyncFilter.attention,
                                              ].contains(_filter)
                                              ? Colors.white
                                              : JahezColors.deep,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_filter == _SyncFilter.waiting &&
                                  !selectedEmpty)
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
                              if (!selectedEmpty &&
                                  (_filter == _SyncFilter.recent ||
                                      _filter == _SyncFilter.receipts ||
                                      _filter == _SyncFilter.attention))
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const SizedBox(height: 20),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _filter == _SyncFilter.recent
                                                ? strings.workflowRecentlySynced
                                                : _filter ==
                                                      _SyncFilter.receipts
                                                ? strings.syncFilterReceipts
                                                : strings.syncFilterAttention,
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleLarge,
                                          ),
                                        ),
                                        Text(
                                          strings.syncReceiptCount(
                                            visibleReceipts.length,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    for (final receipt
                                        in (_filter == _SyncFilter.recent &&
                                                !_showAll
                                            ? visibleReceipts.take(3)
                                            : visibleReceipts))
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: WorkflowPanel(
                                          padding: EdgeInsets.zero,
                                          child: _ReceiptRow(
                                            key: ValueKey(receipt.operationId),
                                            receipt: receipt,
                                            onTap: () =>
                                                _open(context, receipt),
                                          ),
                                        ),
                                      ),
                                    if (_filter == _SyncFilter.recent &&
                                        visibleReceipts.length > 3 &&
                                        !_showAll)
                                      TextButton(
                                        onPressed: () =>
                                            setState(() => _showAll = true),
                                        child: Text(
                                          strings.syncViewAll(
                                            visibleReceipts.length,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              if (!selectedEmpty &&
                                  (_filter == _SyncFilter.photos ||
                                      _filter == _SyncFilter.waiting ||
                                      _filter == _SyncFilter.attention) &&
                                  photos != null)
                                _PhotoUploads(
                                  controller: photos!,
                                  grouped: _filter == _SyncFilter.photos,
                                  receipts: receipts,
                                  drafts: drafts,
                                  onOpen: (receipt) => _open(context, receipt),
                                  pendingOnly: _filter == _SyncFilter.waiting,
                                  attentionOnly:
                                      _filter == _SyncFilter.attention,
                                ),
                              if (!selectedEmpty &&
                                  (_filter == _SyncFilter.notes ||
                                      _filter == _SyncFilter.waiting ||
                                      _filter == _SyncFilter.attention) &&
                                  notes != null)
                                DeliveryNoteUploads(
                                  controller: notes!,
                                  showEmptyMessage:
                                      _filter == _SyncFilter.notes,
                                  pendingOnly: _filter == _SyncFilter.waiting,
                                  attentionOnly:
                                      _filter == _SyncFilter.attention,
                                  onOpen: (id) =>
                                      Navigator.of(context).push<void>(
                                        MaterialPageRoute(
                                          builder: (_) => DeliveryNoteScreen(
                                            controller: notes!,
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
                                  label: Text(
                                    sync.lastCheckSucceeded == false
                                        ? strings.syncTryConnection
                                        : _filter == _SyncFilter.photos
                                        ? strings.syncNow
                                        : strings.syncCheckAgain,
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
      title: supplier,
      subtitle: [
        receipt.acknowledgment?.number ?? receipt.reference,
        '${strings.dispatchCartons((receipt.payload['lines'] as List? ?? []).fold<int>(0, (sum, line) => sum + ((line as Map)['cartons'] as num? ?? 0).toInt()))} · ${strings.deliveryProductItems((receipt.payload['lines'] as List? ?? []).length)}',
      ].join('\n'),
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (synced)
            Semantics(
              label: status,
              child: const Icon(
                Icons.check_circle,
                color: Color(0xff17692e),
                size: 20,
              ),
            )
          else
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
  const _PhotoUploads({
    required this.controller,
    this.grouped = false,
    this.receipts = const [],
    this.drafts = const [],
    this.onOpen,
    this.pendingOnly = false,
    this.attentionOnly = false,
  });
  final bool pendingOnly, attentionOnly;
  final bool grouped;
  final List<LocalReceipt> receipts;
  final List<CustomerDelivery> drafts;
  final ValueChanged<LocalReceipt>? onOpen;

  final ReceiptPhotoController controller;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.list(),
        builder: (context, snapshot) {
          final photos = snapshot.data
              ?.where(
                (photo) =>
                    (!pendingOnly || photo.fileId == null) &&
                    (!attentionOnly ||
                        photo.fileId == null &&
                            (!photo.retryable || photo.failureStatus != null)),
              )
              .toList();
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
          if (photos == null) return const SizedBox.shrink();
          if (photos.isEmpty) {
            return pendingOnly || attentionOnly
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(strings.syncFilterEmpty),
                  );
          }
          if (grouped) return _groups(context, photos);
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
                      leading: WorkerPhotoPreview(
                        key: ValueKey((photo.id, photo.fileId)),
                        loadPhoto: () => controller.preview(photo),
                        compact: true,
                      ),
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

  LocalReceipt? _receipt(ReceiptPhoto photo) => receipts
      .where(
        (receipt) =>
            receipt.operationId == photo.operationId ||
            photo.reviewReceiptId != null &&
                receipt.acknowledgment?.id == photo.reviewReceiptId,
      )
      .firstOrNull;

  CustomerDelivery? _draft(ReceiptPhoto photo) =>
      drafts.where((draft) => draft.id == photo.operationId).firstOrNull;

  Widget _groups(BuildContext context, List<ReceiptPhoto> photos) {
    final strings = WorkerStrings.of(context);
    final groups = <String, List<ReceiptPhoto>>{};
    for (final photo in photos) {
      final key =
          _receipt(photo)?.operationId ??
          (photo.reviewReceiptId == null
              ? photo.operationId
              : 'review:${photo.reviewReceiptId}');
      groups.putIfAbsent(key, () => []).add(photo);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Text(
            strings.syncPhotoGroupCount(photos.length, groups.length),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        for (final entries in groups.values) ...[
          Builder(
            builder: (context) {
              final photo = entries.first;
              final receipt = _receipt(photo);
              final draft = _draft(photo);
              final name =
                  receipt?.order.supplierFor(
                    Localizations.localeOf(context).languageCode,
                  ) ??
                  draft?.customer;
              final mark =
                  receipt?.payload['shippingMark'] as String? ??
                  receipt?.order.shippingMark ??
                  draft?.data['shippingMark'] as String?;
              final reference =
                  receipt?.reference ??
                  (photo.reviewReceiptId != null
                      ? strings.syncPhotoReviewEvidence
                      : 'LOCAL-${photo.operationId.split('-').first.toUpperCase()}');
              return WorkflowPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: receipt == null
                          ? null
                          : () => onOpen?.call(receipt),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name?.trim().isNotEmpty == true
                                        ? name!
                                        : strings.deliveryStatusPhotos,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    [
                                      reference,
                                      if (mark?.trim().isNotEmpty == true)
                                        mark!,
                                    ].join(' · '),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            if (receipt != null)
                              const Icon(
                                Icons.chevron_right,
                                color: JahezColors.deep,
                              ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 24),
                    for (var index = 0; index < entries.length; index++) ...[
                      if (index > 0) const Divider(height: 24),
                      _photoRow(context, entries[index], receipt, draft),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
        Text(
          strings.deliveryStatusTapPhoto,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  String _product(
    WorkerStrings strings,
    ReceiptPhoto photo,
    LocalReceipt? receipt,
    CustomerDelivery? draft,
  ) {
    if (photo.orderLineId == null) return strings.deliveryWholeDelivery;
    final lines =
        draft?.lines ??
        (receipt?.payload['lines'] as List? ?? []).cast<Map<String, Object?>>();
    var index = lines.indexWhere(
      (line) =>
          line['receiptLineId'] == photo.orderLineId ||
          line['orderLineId'] == photo.orderLineId,
    );
    if (index < 0 && receipt != null) {
      index = receipt.order.lines.indexWhere(
        (line) => line.id == photo.orderLineId,
      );
    }
    return index < 0
        ? strings.deliveryWholeDelivery
        : strings.simpleProduct(index + 1);
  }

  Widget _photoRow(
    BuildContext context,
    ReceiptPhoto photo,
    LocalReceipt? receipt,
    CustomerDelivery? draft,
  ) {
    final strings = WorkerStrings.of(context);
    final uploaded = photo.fileId != null;
    final uploading = !uploaded && controller.uploadingId == photo.id;
    final failed =
        !uploaded &&
        !uploading &&
        (!photo.retryable || photo.failureStatus != null);
    final canRetry = failed && photo.retryable;
    final status = uploaded
        ? strings.photoUploaded
        : uploading
        ? strings.photoUploading
        : !photo.retryable
        ? strings.photoNeedsReview
        : strings.syncPhotoWaiting;
    final badge = canRetry
        ? TextButton.icon(
            key: ValueKey('retry-${photo.id}'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xffb42318),
              backgroundColor: const Color(0xffffe8e7),
            ),
            onPressed: controller.uploadingId == null
                ? () => controller.retryPhoto(photo.id)
                : null,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(strings.retry),
          )
        : WorkflowBadge(
            status,
            tone: uploaded ? WorkerTone.success : WorkerTone.attention,
          );
    final stacked =
        MediaQuery.textScalerOf(context).scale(14) > 19 ||
        MediaQuery.sizeOf(context).width < 360;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 54,
          height: 54,
          child: WorkerPhotoPreview(
            key: ValueKey((photo.id, photo.fileId)),
            compact: true,
            loadPhoto: () => controller.preview(photo),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                photoKindLabel(strings, photo.kind),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                _product(strings, photo, receipt, draft),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (canRetry ||
                  !uploaded &&
                      !uploading &&
                      photo.entityId == null &&
                      photo.retryable)
                Text(
                  canRetry ? strings.photoFailed : strings.photoWaitingReceipt,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: canRetry
                        ? const Color(0xffb42318)
                        : JahezColors.muted,
                  ),
                ),
              if (stacked) ...[const SizedBox(height: 6), badge],
            ],
          ),
        ),
        if (!stacked) ...[const SizedBox(width: 8), badge],
      ],
    );
  }
}
