import 'dart:async';

import 'package:flutter/material.dart';

import '../../../api/worker_order.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receiving_store.dart';
import '../../delivery_notes/delivery_note_controller.dart';
import '../../delivery_notes/delivery_note_screen.dart';
import '../../home/delivery_note_card.dart';
import '../receiving_repository.dart';
import '../../photos/receipt_photo_controller.dart';
import 'receipt/receipt_order_editor.dart';
import 'receipt/receipt_status_panel.dart';
import 'receiving_header.dart';
import 'receiving_order_card.dart';

class ReceivingQueueScreen extends StatefulWidget {
  const ReceivingQueueScreen({
    super.key,
    required this.repository,
    required this.warehouseName,
    this.photos,
    this.notes,
  });

  final ReceivingRepository repository;
  final String warehouseName;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;

  @override
  State<ReceivingQueueScreen> createState() => _ReceivingQueueScreenState();
}

class _ReceivingQueueScreenState extends State<ReceivingQueueScreen> {
  CachedReceiving _data = const CachedReceiving([], {});
  bool _refreshing = true;
  bool _refreshFailed = false;
  bool _storageFailed = false;
  String _search = '';
  ReceivingOrderStatus? _filter;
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
      appBar: ReceivingAppBar(
        step: 1,
        centerTitle: true,
        action: IconButton(
          tooltip: strings.retry,
          color: JahezColors.deep,
          icon: const Icon(Icons.refresh),
          onPressed: _refreshing ? null : _refresh,
        ),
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
    final query = _search.trim().toLowerCase();
    final byId = {for (final order in _data.orders) order.id: order};
    for (final draft in _data.drafts.values) {
      byId.putIfAbsent(draft.order.id, () => draft.order);
    }
    for (final receipt in _data.receipts.values) {
      byId.putIfAbsent(receipt.order.id, () => receipt.order);
    }
    final shown = byId.values.where((order) {
      return (_filter == null || _filter == order.status) &&
          [
            order.number,
            order.supplier,
            order.supplierChinese,
            order.shippingMark,
          ].whereType<String>().any(
            (value) => value.toLowerCase().contains(query),
          );
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      strings.receivingQueue,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on,
                        color: JahezColors.deep,
                        size: 18,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          widget.warehouseName,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(color: JahezColors.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Image.asset(
              'assets/brand/queue-carton.png',
              width: 90,
              excludeFromSemantics: true,
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          textInputAction: TextInputAction.search,
          onChanged: (value) => setState(() => _search = value),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: strings.searchReceiving,
            fillColor: JahezColors.lavender,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final options = <Widget>[
              for (final (status, label) in [
                (null, strings.allOrders),
                (ReceivingOrderStatus.ready, strings.readyOrder),
                (ReceivingOrderStatus.partlyReceived, strings.partlyReceived),
              ])
                ChoiceChip(
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                  labelPadding: EdgeInsets.zero,
                  labelStyle: TextStyle(
                    color: _filter == status ? Colors.white : JahezColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  selected: _filter == status,
                  selectedColor: JahezColors.deep,
                  backgroundColor: JahezColors.lavender,
                  side: BorderSide.none,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _filter = status),
                ),
            ];
            if (constraints.maxWidth < 290 ||
                MediaQuery.textScalerOf(context).scale(14) > 20) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: options,
              );
            }
            return Row(
              spacing: 8,
              children: [
                for (var i = 0; i < options.length; i++)
                  Expanded(flex: i == 2 ? 4 : 3, child: options[i]),
              ],
            );
          },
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
        if (!_refreshing && !_storageFailed && !_refreshFailed && shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              byId.isEmpty ? strings.noOrders : strings.noMatchingOrders,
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
                final receipt? => receiptStatus(strings, receipt),
                null when _data.drafts.containsKey(order.id) =>
                  strings.savedDraft,
                _ => null,
              },
            ),
          ),
        if (widget.notes case final notes?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: DeliveryNoteCard(
              onTap: () {
                if (!_active) return;
                Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => DeliveryNoteScreen(
                      controller: notes,
                      receiving: widget.repository,
                      photos: widget.photos,
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
