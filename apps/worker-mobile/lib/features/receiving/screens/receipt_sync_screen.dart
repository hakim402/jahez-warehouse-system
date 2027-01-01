import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../shared/pending_work_counts.dart';
import '../../../shared/widgets/worker_basis_selector.dart';
import '../customer_delivery/customer_delivery_screen.dart';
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

enum _SyncFilter { waiting, attention }

class _ReceiptSyncScreenState extends State<ReceiptSyncScreen> {
  _SyncFilter _filter = _SyncFilter.waiting;
  String _type = 'all';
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
      _photoDrafts(),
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

  Future<void> _history() async {
    try {
      final drafts = await receiving.customerDrafts();
      if (!mounted || !receiving.active) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CustomerDeliveryHome(
            repository: receiving,
            photos: photos,
            drafts: drafts,
            onOffice: onOpenOffice,
            requests: requests,
          ),
        ),
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(WorkerStrings.of(context).draftStorageError)),
        );
      }
    }
  }

  Future<void> _orderHistory() async {
    try {
      final rows = (await sync.history())
          .where((row) => !row.customerDelivery && row.acknowledgment != null)
          .toList();
      if (!mounted || !receiving.active) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(
            backgroundColor: workerWorkflowBackground,
            appBar: AppBar(
              title: Text(WorkerStrings.of(context).workerOrderReceipts),
            ),
            body: WorkerEmptyScrollView(
              padding: workerWorkflowPadding,
              emptyState: rows.isEmpty
                  ? WorkflowEmpty(
                      title: WorkerStrings.of(context).syncNoReceipts,
                      message: WorkerStrings.of(context).syncNoReceiptsHelp,
                      illustration: WorkerEmptyIllustration.receiving,
                    )
                  : null,
              children: [
                for (final row in rows)
                  _ReceiptRow(receipt: row, onTap: () => _open(context, row)),
              ],
            ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(WorkerStrings.of(context).draftStorageError)),
        );
      }
    }
  }

  Future<void> _showHistory() async {
    final s = WorkerStrings.of(context);
    final destination = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.receiveHistory,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              WorkflowPanel(
                padding: EdgeInsets.zero,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      leading: const WorkflowIcon(
                        Icons.local_shipping_outlined,
                      ),
                      title: Text(s.deliveryHomeTitle),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheetContext, 'deliveries'),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      leading: const WorkflowIcon(Icons.receipt_long_outlined),
                      title: Text(s.workerOrderReceipts),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheetContext, 'orders'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (destination == 'deliveries') await _history();
    if (destination == 'orders') await _orderHistory();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final settings = requests;
    final types = <String, String>{
      'all': s.workerAllTypes,
      'receipts': s.syncFilterReceipts,
      'replies': s.workerReplies,
      'photos': s.photosTitle,
      'notes': s.syncTabNote,
    };
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        title: Text(s.syncAndUploads),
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
                    final pending = receipts
                        .where((r) => r.acknowledgment == null)
                        .toList();
                    final pendingReplies = settings?.active == true
                        ? replies.data ?? const <OfficeReplyRow>[]
                        : const <OfficeReplyRow>[];
                    final work = PendingWorkCounts(
                      receipts: snapshot.hasData ? pending.length : null,
                      replies: settings == null
                          ? 0
                          : replies.hasData && !replies.hasError
                          ? pendingReplies.length
                          : null,
                      photos: photoCounts?.waiting,
                      notes: noteCounts?.waiting,
                    );
                    final attention = _filter == _SyncFilter.attention;
                    final visibleReceipts = pending
                        .where(
                          (r) =>
                              !attention ||
                              r.needsReview ||
                              r.failureStatus != null,
                        )
                        .toList();
                    final visibleReplies = pendingReplies
                        .where((r) => !attention || r.needsRebase)
                        .toList();
                    bool show(String type) => _type == 'all' || _type == type;
                    final ready =
                        snapshot.hasData &&
                        !snapshot.hasError &&
                        (settings == null ||
                            replies.hasData && !replies.hasError);
                    final empty =
                        ready &&
                        snapshot.connectionState == ConnectionState.done &&
                        (!show('receipts') || visibleReceipts.isEmpty) &&
                        (!show('replies') || visibleReplies.isEmpty) &&
                        (!show('photos') ||
                            (attention
                                    ? photoCounts?.attention
                                    : photoCounts?.waiting) ==
                                0) &&
                        (!show('notes') ||
                            (attention
                                    ? noteCounts?.attention
                                    : noteCounts?.waiting) ==
                                0);
                    final allSent =
                        ready &&
                        snapshot.connectionState == ConnectionState.done &&
                        work.total == 0 &&
                        sync.lastCheckSucceeded == true &&
                        !sync.busy;
                    String count(int? n) => n == null
                        ? '—'
                        : MaterialLocalizations.of(context).formatDecimal(n);
                    final failed = snapshot.hasError || replies.hasError;
                    return Column(
                      children: [
                        Expanded(
                          child: WorkerEmptyScrollView(
                            emptyState: empty
                                ? WorkflowEmpty(
                                    title: attention
                                        ? s.syncNothingAttention
                                        : s.workflowSyncEmpty,
                                    message: '',
                                    illustration: WorkerEmptyIllustration.sync,
                                    completed: true,
                                  )
                                : null,
                            padding: workerWorkflowPadding,
                            children: [
                              if (sync.busy) const LinearProgressIndicator(),
                              WorkflowPanel(
                                color: JahezColors.lavender,
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                allSent
                                                    ? s.syncCompactAllSynced
                                                    : s.workerPendingWork,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .headlineSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                checkedAt == null
                                                    ? s.syncUnchecked
                                                    : s.syncLastChecked(
                                                        MaterialLocalizations.of(
                                                          context,
                                                        ).formatTimeOfDay(
                                                          TimeOfDay.fromDateTime(
                                                            checkedAt.toLocal(),
                                                          ),
                                                        ),
                                                      ),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: JahezColors.muted,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Image.asset(
                                          'assets/brand/sync-cloud.png',
                                          width: 72,
                                          height: 72,
                                          excludeFromSemantics: true,
                                        ),
                                      ],
                                    ),
                                    if (sync.lastCheckSucceeded == false) ...[
                                      const SizedBox(height: 8),
                                      Text(s.workflowSyncOfflineHelp),
                                    ],
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      child: Divider(height: 1),
                                    ),
                                    Row(
                                      children: [
                                        for (final item in [
                                          (s.syncFilterReceipts, work.receipts),
                                          (s.workerReplies, work.replies),
                                          (
                                            s.workerAttachments,
                                            work.attachments,
                                          ),
                                        ])
                                          Expanded(
                                            child: Column(
                                              children: [
                                                Text(
                                                  count(item.$2),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.titleLarge,
                                                ),
                                                Text(
                                                  item.$1,
                                                  textAlign: TextAlign.center,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color:
                                                            JahezColors.muted,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: JahezColors.lavender,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Row(
                                          children: [
                                            for (final item in [
                                              (
                                                _SyncFilter.waiting,
                                                s.workerWaiting,
                                              ),
                                              (
                                                _SyncFilter.attention,
                                                s.syncCompactAttention,
                                              ),
                                            ])
                                              Expanded(
                                                child: Semantics(
                                                  selected: _filter == item.$1,
                                                  child: TextButton(
                                                    key: ValueKey(
                                                      'sync-filter-${item.$1.name}',
                                                    ),
                                                    style: TextButton.styleFrom(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 6,
                                                          ),
                                                      minimumSize: const Size(
                                                        0,
                                                        40,
                                                      ),
                                                      backgroundColor:
                                                          _filter == item.$1
                                                          ? Colors.white
                                                          : Colors.transparent,
                                                      foregroundColor:
                                                          _filter == item.$1
                                                          ? JahezColors.deep
                                                          : JahezColors.muted,
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              9,
                                                            ),
                                                      ),
                                                    ),
                                                    onPressed: () => setState(
                                                      () => _filter = item.$1,
                                                    ),
                                                    child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        item.$2,
                                                        maxLines: 1,
                                                        softWrap: false,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip:
                                        '${s.workerTaskType}: ${types[_type]}',
                                    color: JahezColors.deep,
                                    icon: Badge(
                                      isLabelVisible: _type != 'all',
                                      child: const Icon(Icons.tune),
                                    ),
                                    onPressed: () async {
                                      final value =
                                          await WorkerBasisSelector.choose(
                                            context,
                                            label: s.workerTaskType,
                                            value: _type,
                                            options: types,
                                          );
                                      if (value != null && mounted) {
                                        setState(() => _type = value);
                                      }
                                    },
                                  ),
                                  IconButton(
                                    tooltip: s.receiveHistory,
                                    color: JahezColors.deep,
                                    onPressed: _showHistory,
                                    icon: const Icon(Icons.history),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              if (failed)
                                WorkflowNotice(
                                  title: s.draftStorageError,
                                  message: s.workerSyncReadFailed,
                                  icon: Icons.error_outline,
                                  tone: WorkerTone.attention,
                                ),
                              if (!ready && !failed)
                                const LinearProgressIndicator(),
                              if (show('receipts') &&
                                  visibleReceipts.isNotEmpty)
                                SyncUploadSection(
                                  title: s.syncFilterReceipts,
                                  children: [
                                    for (final receipt in visibleReceipts)
                                      _ReceiptRow(
                                        key: ValueKey(receipt.operationId),
                                        receipt: receipt,
                                        onTap: () => _open(context, receipt),
                                      ),
                                  ],
                                ),
                              if (show('replies') && visibleReplies.isNotEmpty)
                                SyncUploadSection(
                                  title: s.workerReplies,
                                  children: [
                                    for (final reply in visibleReplies)
                                      SyncUploadRow(
                                        icon: Icons.reply,
                                        title: s.workflowReplyQueued,
                                        subtitle: s.officeRevision(
                                          reply.revision,
                                        ),
                                        onTap: onOpenOffice,
                                        trailing: WorkflowBadge(
                                          s.syncReceiptPending,
                                          tone: WorkerTone.attention,
                                        ),
                                      ),
                                  ],
                                ),
                              if (show('photos') && photos != null)
                                _PhotoUploads(
                                  controller: photos!,
                                  grouped: true,
                                  receipts: receipts,
                                  drafts: drafts,
                                  onOpen: (r) => _open(context, r),
                                  pendingOnly: true,
                                  attentionOnly: attention,
                                ),
                              if (show('notes') && notes != null)
                                DeliveryNoteUploads(
                                  controller: notes!,
                                  pendingOnly: true,
                                  attentionOnly: attention,
                                  showEmptyMessage: false,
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
                          child: FilledButton.icon(
                            onPressed: sync.busy
                                ? null
                                : () {
                                    if (failed) setState(() {});
                                    sync.sync(refreshQueue: true);
                                  },
                            icon: const Icon(Icons.sync),
                            label: Text(
                              sync.lastCheckSucceeded == false
                                  ? s.syncTryConnection
                                  : allSent
                                  ? s.syncCheckAgain
                                  : s.syncNow,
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
