import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/worker_workflow.dart';
import '../../../api/worker_order.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receiving_store.dart';
import '../../delivery_notes/delivery_note_controller.dart';
import '../receiving_repository.dart';
import '../../photos/receipt_photo_controller.dart';
import 'receipt/receipt_order_editor.dart';
import 'receiving_order_card.dart';
import 'receiving_filter_drawer.dart';

class ReceivingQueueScreen extends StatefulWidget {
  const ReceivingQueueScreen({
    super.key,
    required this.repository,
    required this.warehouseName,
    this.photos,
    this.onOpenOffice,
    this.notes,
    this.onDeliveryChoice,
  });

  final ReceivingRepository repository;
  final String warehouseName;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenOffice;
  final DeliveryNoteController? notes;
  final VoidCallback? onDeliveryChoice;

  @override
  State<ReceivingQueueScreen> createState() => _ReceivingQueueScreenState();
}

class _ReceivingQueueScreenState extends State<ReceivingQueueScreen> {
  CachedReceiving _data = const CachedReceiving([], {});
  bool _refreshing = true;
  bool _refreshFailed = false;
  bool _storageFailed = false;
  final _searchController = TextEditingController();
  String _filter = 'all';
  WorkerOrder? _selected;

  bool get _active => widget.repository.active;

  @override
  void initState() {
    super.initState();
    widget.repository.sync.addListener(_syncChanged);
    unawaited(_refresh());
  }

  void _syncChanged() {
    if (!widget.repository.sync.busy) unawaited(_read());
  }

  @override
  void dispose() {
    widget.repository.sync.removeListener(_syncChanged);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    try {
      final stored = await widget.repository.read();
      if (mounted && _active) {
        setState(() {
          _data = stored;
          _storageFailed = false;
        });
      }
    } catch (_) {
      if (mounted && _active) setState(() => _storageFailed = true);
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _refreshing = true;
      _refreshFailed = false;
    });
    await _read();
    try {
      if (!mounted || !_active) return;
      await widget.repository.refresh(() => mounted);
      await _read();
    } catch (_) {
      if (mounted && _active) setState(() => _refreshFailed = true);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _open(WorkerOrder order, bool split) async {
    if (split) {
      setState(() => _selected = order);
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) =>
              _editor(order, () => Navigator.of(context).pop()),
        ),
      );
      if (mounted) await _read();
    }
  }

  ReceiptOrderEditor _editor(
    WorkerOrder order,
    VoidCallback onDone, {
    bool embedded = false,
  }) => ReceiptOrderEditor(
    key: ValueKey(order.id),
    order: order,
    data: _data,
    repository: widget.repository,
    photos: widget.photos,
    onOpenOffice: widget.onOpenOffice,
    onDone: onDone,
    embedded: embedded,
    onChanged: () async {
      if (mounted) await _read();
    },
  );

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        actions: [
          IconButton(
            tooltip: strings.retry,
            color: JahezColors.deep,
            icon: const Icon(Icons.refresh),
            onPressed: _refreshing ? null : _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final split = constraints.maxWidth >= 700;
            final selected = _selected;
            if (!split) return _queue(context, false);
            return Row(
              children: [
                Expanded(child: _queue(context, true)),
                const VerticalDivider(width: 1),
                Expanded(
                  child: selected == null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(strings.selectOrder),
                          ),
                        )
                      : _editor(
                          selected,
                          () => setState(() => _selected = null),
                          embedded: true,
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _queue(BuildContext context, bool split) {
    final strings = WorkerStrings.of(context);
    final query = _searchController.text.trim().toLowerCase();
    final byId = {for (final order in _data.orders) order.id: order};
    for (final draft in _data.drafts.values) {
      byId.putIfAbsent(draft.order.id, () => draft.order);
    }
    for (final receipt in _data.receipts.values) {
      byId.putIfAbsent(receipt.order.id, () => receipt.order);
    }
    String state(WorkerOrder order) {
      final receipt = _data.receipts[order.id];
      if (receipt != null) {
        return receipt.acknowledgment == null ||
                receipt.acknowledgment?.stockState == 'held'
            ? 'pending'
            : 'history';
      }
      return _data.drafts.containsKey(order.id) ? 'draft' : 'todo';
    }

    final shown = byId.values.where((order) {
      return (_filter == 'all' || _filter == state(order)) &&
          [
            order.number,
            order.supplier,
            order.supplierChinese,
            order.shippingMark,
          ].whereType<String>().any(
            (value) => value.toLowerCase().contains(query),
          );
    }).toList();

    return WorkerEmptyScrollView(
      emptyState:
          !_refreshing && !_storageFailed && !_refreshFailed && shown.isEmpty
          ? WorkflowEmpty(
              title: byId.isEmpty
                  ? strings.noOrders
                  : query.isNotEmpty
                  ? strings.noMatchingOrders
                  : strings.receiveEmpty,
              message: byId.isEmpty
                  ? strings.workflowReceivingHelp
                  : query.isNotEmpty
                  ? strings.workflowReceivingSearchHelp
                  : strings.receiveEmptyHelp,
              illustration: WorkerEmptyIllustration.receiving,
            )
          : null,
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        const SizedBox(height: 16),
        WorkflowHero(
          title: strings.receivingQueue,
          subtitle: widget.warehouseName,
          illustration: 'assets/brand/activity-received.png',
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('receiving-queue-search'),
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: strings.receivingQueueSearch,
                  fillColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Badge(
              isLabelVisible: _filter != 'all',
              label: const Text('1'),
              child: IconButton(
                key: const ValueKey('receiving-queue-filter'),
                tooltip: strings.receivingFilterRecords,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: JahezColors.deep,
                  minimumSize: const Size(52, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: JahezColors.deep),
                  ),
                ),
                icon: const Icon(Icons.tune_rounded),
                onPressed: () async {
                  FocusScope.of(context).unfocus();
                  final filter = await openReceivingFilters(context, _filter);
                  if (mounted && filter != null) {
                    setState(() => _filter = filter);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Icon(Icons.circle, size: 8, color: JahezColors.deep),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                receivingFilterOptions(
                  strings,
                ).firstWhere((option) => option.value == _filter).label,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              strings.receivingRecordCount(shown.length),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_refreshing) const LinearProgressIndicator(),
        if (_storageFailed || _refreshFailed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              _storageFailed
                  ? strings.draftStorageError
                  : byId.isEmpty
                  ? strings.queueUnavailable
                  : strings.cachedQueue,
            ),
          ),
        for (final order in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ReceivingOrderCard(
              order: order,
              selected: split && _selected?.id == order.id,
              onTap: () => _open(order, split),
              localStatus: switch (_data.receipts[order.id]) {
                final receipt?
                    when receipt.acknowledgment?.stockState == 'held' =>
                  strings.deliveryStatusReview,
                final receipt? when receipt.acknowledgment != null =>
                  strings.receivingQueueCompleted,
                final receipt?
                    when receipt.needsReview || receipt.failureStatus != null =>
                  strings.receivingQueueAttention,
                final _? => strings.receivingQueuePendingSync,
                null when _data.drafts.containsKey(order.id) =>
                  strings.deliveryDraftBadge,
                _ => null,
              },
              statusTone: switch (state(order)) {
                'history' => WorkerTone.success,
                'draft' => WorkerTone.attention,
                'pending'
                    when _data.receipts[order.id]?.acknowledgment?.stockState ==
                            'held' ||
                        _data.receipts[order.id]?.needsReview == true ||
                        _data.receipts[order.id]?.failureStatus != null =>
                  WorkerTone.attention,
                _ => WorkerTone.accent,
              },
              receivedCartons: switch (_data.receipts[order.id]) {
                final receipt? =>
                  receipt.delivery.fold<int>(
                        0,
                        (sum, line) => sum + line.cartons,
                      ) +
                      receipt.unexpected.fold<int>(
                        0,
                        (sum, item) => sum + item.pack.cartons,
                      ),
                _ => null,
              },
            ),
          ),
      ],
    );
  }
}
