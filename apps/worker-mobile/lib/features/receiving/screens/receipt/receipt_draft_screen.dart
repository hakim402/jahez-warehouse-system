import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'check_goods_widgets.dart';
import 'receipt_measurements_screen.dart';
import 'receipt_packing_screen.dart';
import 'receipt_item_photo.dart';
import 'receipt_problem_screen.dart';
import 'receipt_summary.dart';
import 'receipt_status_panel.dart';
import 'unexpected_product_screen.dart';
import '../receiving_header.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';

class ReceiptDraftScreen extends StatefulWidget {
  const ReceiptDraftScreen({
    super.key,
    required this.order,
    required this.draft,
    required this.confirmed,
    required this.onSave,
    required this.onSaveDetails,
    required this.onConfirm,
    required this.onDone,
    this.onSaveNote,
    this.onSaveUnexpected,
    this.catalog,
    this.sync,
    this.photos,
    this.onOpenOffice,
    this.embedded = true,
  });

  final WorkerOrder order;
  final ReceiptDraft? draft;
  final LocalReceipt? confirmed;
  final Future<ReceiptDraft?> Function(WorkerOrderLine, ReceiptLineDetails)
  onSaveDetails;
  final Future<LocalReceipt?> Function() onConfirm;
  final Future<ReceiptDraft?> Function(WorkerOrderLine, int) onSave;
  final Future<ReceiptDraft?> Function(String)? onSaveNote;
  final Future<ReceiptDraft?> Function(List<UnexpectedReceiptItem>)?
  onSaveUnexpected;
  final Future<List<Map<String, Object?>>> Function(String)? catalog;
  final VoidCallback onDone;
  final ReceiptSyncController? sync;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenOffice;
  final bool embedded;

  @override
  State<ReceiptDraftScreen> createState() => _ReceiptDraftScreenState();
}

class _ReceiptDraftScreenState extends State<ReceiptDraftScreen> {
  late ReceiptDraft? _draft = widget.draft;
  late LocalReceipt? _confirmed = widget.confirmed;
  var _reviewing = false;
  var _index = 0;
  var _saving = false;
  var _failed = false;
  final _sheetRevision = ValueNotifier(0);
  final _checkScroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _sheetRevision.dispose();
    _checkScroll.dispose();
    super.dispose();
  }

  void _showItem(int index) {
    if (_checkScroll.hasClients) _checkScroll.jumpTo(0);
    setState(() => _index = index);
  }

  Future<void> _persist(Future<void> Function() operation) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    _sheetRevision.value++;
    try {
      await operation();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _sheetRevision.value++;
      }
    }
  }

  Future<void> _save(WorkerOrderLine line, int cartons) => _persist(() async {
    final saved = await widget.onSave(line, cartons);
    if (mounted && saved != null) setState(() => _draft = saved);
  });

  Future<void> _saveDetails(WorkerOrderLine line, ReceiptLineDetails details) =>
      _persist(() async {
        final saved = await widget.onSaveDetails(line, details);
        if (mounted && saved != null) setState(() => _draft = saved);
      });

  Future<void> _confirm() => _persist(() async {
    final saved = await widget.onConfirm();
    if (mounted && saved != null) setState(() => _confirmed = saved);
  });

  Future<void> _packing(ReceiptDeliveryLine delivery, String orderLabel) async {
    final packs = await Navigator.of(context).push<List<ReceiptPack>>(
      MaterialPageRoute(
        builder: (_) => ReceiptPackingScreen(
          delivery: delivery,
          orderLabel: orderLabel,
          itemPhoto: ReceiptItemPhoto(
            line: delivery.orderLine,
            orderId: widget.order.id,
            photos: widget.photos,
          ),
        ),
      ),
    );
    if (mounted && packs != null) {
      await _saveDetails(delivery.orderLine, ReceiptLineDetails(packs: packs));
    }
  }

  Future<int?> _choosePack(ReceiptDeliveryLine delivery) async {
    if (delivery.packs.length == 1) return 0;
    final s = WorkerStrings.of(context);
    return showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(s.receivedPacking),
        children: [
          for (final (i, p) in delivery.packs.indexed)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, i),
              child: Text(
                '${s.packSize(i + 1)} · ${p.pieces == null ? s.dispatchCartons(p.cartons) : s.packCount(p.cartons, p.pieces!)}',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _editActual(
    ReceiptDeliveryLine delivery, {
    required bool measure,
  }) async {
    final i = await _choosePack(delivery);
    if (!mounted || i == null) return;
    final pack = delivery.packs[i],
        line = delivery.orderLine,
        actual = pack.actual;
    final initial = ReceiptLineDetails(
      measurements: actual.measurements,
      damaged: actual.damaged,
      modelNo: actual.modelNo,
      observation: actual.observation,
    );
    ReceiptObservation? next;
    if (measure) {
      final updated = await Navigator.of(context).push<ReceiptMeasurements>(
        MaterialPageRoute(
          builder: (context) => ReceiptMeasurementsScreen(
            itemName:
                line.nameFor(Localizations.localeOf(context).languageCode) ??
                WorkerStrings.of(context).checkGoods,
            orderLine: line,
            cartons: pack.cartons,
            initial: actual.measurements,
            itemPhoto: ReceiptItemPhoto(
              line: line,
              orderId: widget.order.id,
              photos: widget.photos,
            ),
          ),
        ),
      );
      if (updated != null) {
        next = ReceiptLineDetails(
          measurements: updated,
          damaged: actual.damaged,
          modelNo: actual.modelNo,
          observation: actual.observation,
        );
      }
    } else {
      next = await Navigator.of(context).push<ReceiptLineDetails>(
        MaterialPageRoute(
          builder: (_) => ReceiptProblemScreen(
            delivery: ReceiptDeliveryLine(line, pack.cartons, initial),
            order: widget.order,
            photos: widget.photos,
          ),
        ),
      );
    }
    if (!mounted || next == null) return;
    final details = delivery.details.packs.isEmpty
        ? ReceiptLineDetails(
            measurements: next.measurements,
            damaged: next.damaged,
            modelNo: next.modelNo,
            observation: next.observation,
          )
        : ReceiptLineDetails(
            packs: [...delivery.packs]
              ..[i] = ReceiptPack(
                pack.cartons,
                pack.pieces,
                next,
                countedUnits: pack.countedUnits,
              ),
          );
    await _saveDetails(line, details);
  }

  Future<void> _unexpected([UnexpectedReceiptItem? item]) async {
    final updated = await Navigator.of(context).push<UnexpectedReceiptItem>(
      MaterialPageRoute(
        builder: (_) => UnexpectedProductScreen(
          order: widget.order,
          initial: item,
          catalog: widget.catalog,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    await _persist(() async {
      final items = [...?_draft?.unexpected];
      final i = items.indexWhere((v) => v.id == updated.id);
      if (i < 0) {
        items.add(updated);
      } else {
        items[i] = updated;
      }
      final saved = await widget.onSaveUnexpected!(items);
      if (mounted && saved != null) setState(() => _draft = saved);
    });
  }

  Future<void> _showUnexpectedGoods() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      WorkerStrings.of(sheetContext).unexpectedProducts,
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                child: ValueListenableBuilder(
                  valueListenable: _sheetRevision,
                  builder: (context, _, child) =>
                      _unexpectedGoods(showHeading: false),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _checkPanel(List<Widget> rows) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: JahezColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) const Divider(height: 1, indent: 12, endIndent: 12),
          row,
        ],
      ],
    ),
  );

  Widget _unexpectedGoods({bool showHeading = true}) {
    final s = WorkerStrings.of(context);
    final items = _draft?.unexpected ?? [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeading)
              Text(
                s.unexpectedProducts,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            Text(s.unexpectedSeparateHelp),
            for (final item in items) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.name),
                subtitle: Text(
                  '${item.kind == 'wrong' ? s.wrongProduct : s.additionalProduct} · ${s.dispatchCartons(item.pack.cartons)} · ${s.piecesCount(item.pack.units ?? 0)}',
                ),
                onTap: _saving ? null : () => _unexpected(item),
                trailing: IconButton(
                  tooltip: s.removeUnexpectedProduct,
                  onPressed: _saving
                      ? null
                      : () => _persist(() async {
                          final saved = await widget.onSaveUnexpected!(
                            items.where((v) => v.id != item.id).toList(),
                          );
                          if (mounted && saved != null) {
                            setState(() => _draft = saved);
                          }
                        }),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
              if (widget.photos case final photos?)
                ReceiptPhotoEvidence(
                  key: ValueKey(item.id),
                  controller: photos,
                  order: widget.order,
                  orderLineId: item.id,
                  kinds: const [ReceiptPhotoKind.piece, ReceiptPhotoKind.line],
                  compact: true,
                ),
            ],
            OutlinedButton.icon(
              onPressed: _saving ? null : _unexpected,
              icon: const Icon(Icons.add),
              label: Text(s.addUnexpectedProduct),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _note() async {
    final s = WorkerStrings.of(context);
    var value = _draft?.workerNote ?? '';
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.deliveryNoteText),
        content: TextFormField(
          initialValue: value,
          onChanged: (v) => value = v,
          maxLength: 2000,
          maxLines: 3,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, value.trim()),
            child: Text(s.save),
          ),
        ],
      ),
    );
    if (mounted && note != null) {
      await _persist(() async {
        final saved = await widget.onSaveNote!(note);
        if (mounted && saved != null) setState(() => _draft = saved);
      });
    }
  }

  Future<void> _edit(WorkerOrderLine line, int cartons) async {
    final updated = await showDialog<int>(
      context: context,
      builder: (_) => CartonQuantityDialog(
        initial: cartons,
        maximum: line.maximumReceiptCartons,
      ),
    );
    if (mounted && updated != null) await _save(line, updated);
  }

  @override
  Widget build(BuildContext context) {
    final content = _content(context);
    if (widget.embedded) return content;
    return Scaffold(
      backgroundColor: _reviewing || _confirmed != null
          ? Colors.white
          : workerWorkflowBackground,
      appBar: ReceivingAppBar(
        backgroundColor: _reviewing || _confirmed != null
            ? Colors.white
            : workerWorkflowBackground,
        step: _reviewing || _confirmed != null ? 3 : 2,
        centerTitle: true,
      ),
      body: SafeArea(child: content),
    );
  }

  Widget _content(BuildContext context) {
    final draft = _draft ?? ReceiptDraft('', widget.order, const {});
    final confirmed = _confirmed;
    final order = confirmed?.order ?? draft.order;
    final strings = WorkerStrings.of(context);
    final lines = confirmed?.delivery ?? draft.delivery;
    final delivery = lines[_index];
    final line = delivery.orderLine;
    final cartons = delivery.cartons;
    final hasNext = _index + 1 < lines.length;
    final locale = Localizations.localeOf(context).languageCode;
    final theme = Theme.of(context);
    final orderLabel = [
      order.supplierFor(locale),
      ?order.shippingMark,
    ].join(' · ');
    if (confirmed != null) {
      final panel = ReceiptStatusPanel(
        initialReceipt: confirmed,
        onDone: widget.onDone,
        sync: widget.sync,
        photos: widget.photos,
        onOpenOffice: widget.onOpenOffice,
      );
      if (!widget.embedded) return panel;
      return Column(
        children: [
          const ReceivingStep(step: 3),
          const SizedBox(height: 8),
          Expanded(child: panel),
        ],
      );
    }
    if (_reviewing) return _review(context, lines, orderLabel);
    final itemProgress = strings.itemProgress(_index + 1, lines.length);
    final canEditDetails = !_saving && cartons > 0;
    return _withActions(
      compact: true,
      body: ListView(
        key: ValueKey(_index),
        controller: _checkScroll,
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
        children: [
          if (widget.embedded) ...[
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: ReceivingStep(step: 2),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          WorkflowHero(
            title: strings.checkGoods,
            subtitle: orderLabel,
            illustration: 'assets/brand/activity-received.png',
            illustrationSize: const Size(65, 58),
          ),
          const SizedBox(height: 12),
          CheckGoodsProductCard(
            line: line,
            orderId: order.id,
            photos: widget.photos,
            progress: itemProgress,
          ),
          const SizedBox(height: 12),
          CheckGoodsCounter(
            cartons: cartons,
            due: line.remainingCartons,
            onDecrease: _saving || cartons <= 0
                ? null
                : () => delivery.packs.length > 1
                      ? _packing(delivery, orderLabel)
                      : _save(line, cartons - 1),
            onEdit: _saving
                ? null
                : () => delivery.packs.length > 1
                      ? _packing(delivery, orderLabel)
                      : _edit(line, cartons),
            onIncrease: _saving || cartons >= line.maximumReceiptCartons
                ? null
                : () => delivery.packs.length > 1
                      ? _packing(delivery, orderLabel)
                      : _save(line, cartons + 1),
          ),
          const SizedBox(height: 12),
          _checkPanel([
            CheckGoodsDetailRow(
              title: strings.packingDetails,
              icon: Icons.inventory_2_outlined,
              subtitle: delivery.details.packs.isEmpty
                  ? strings.officeMissing
                  : delivery.packs.length > 1
                  ? strings.packSizes(delivery.packs.length)
                  : delivery.packs.first.pieces != null
                  ? strings.packCount(cartons, delivery.packs.first.pieces!)
                  : strings.piecesCount(delivery.packs.first.units!),
              onTap: _saving ? null : () => _packing(delivery, orderLabel),
            ),
            CheckGoodsDetailRow(
              title: strings.sizeAndWeight,
              icon: Icons.straighten_outlined,
              subtitle:
                  delivery.packs.any(
                    (pack) => pack.actual.measurements.toJson().isNotEmpty,
                  )
                  ? strings.checkMeasurementsRecorded
                  : strings.officeMissing,
              onTap: canEditDetails
                  ? () => _editActual(delivery, measure: true)
                  : null,
            ),
          ]),
          if (widget.photos case final photos? when cartons > 0) ...[
            const SizedBox(height: 12),
            ReceiptPhotoEvidence(
              key: ValueKey(line.id),
              controller: photos,
              order: order,
              orderLineId: line.id,
              kinds: const [ReceiptPhotoKind.line, ReceiptPhotoKind.piece],
              compact: true,
              tileActions: true,
            ),
          ],
          const SizedBox(height: 12),
          _checkPanel([
            CheckGoodsDetailRow(
              title: strings.reportProblem,
              icon: Icons.warning_amber_rounded,
              warning: true,
              subtitle:
                  delivery.packs.any((pack) => pack.actual.damaged) &&
                      cartons > 0
                  ? strings.damagedGoods
                  : null,
              onTap: canEditDetails
                  ? () => _editActual(delivery, measure: false)
                  : null,
            ),
            if (widget.onSaveUnexpected != null)
              CheckGoodsDetailRow(
                title: strings.unexpectedProducts,
                icon: Icons.add_box_outlined,
                warning: true,
                add: true,
                subtitle: (_draft?.unexpected.isNotEmpty ?? false)
                    ? strings.dispatchProductsCount(_draft!.unexpected.length)
                    : strings.checkAddSeparateProduct,
                onTap: _saving ? null : _showUnexpectedGoods,
              ),
          ]),
        ],
      ),
      actions: [
        if (_draft != null && !_failed && !_saving)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              strings.savedDraft,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: JahezColors.muted,
              ),
            ),
          ),
        if (_saving) const LinearProgressIndicator(),
        if (_failed) Text(strings.draftStorageError),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: JahezColors.deep,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _saving || _failed
              ? null
              : hasNext
              ? () => _showItem(_index + 1)
              : () => setState(() => _reviewing = true),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  hasNext
                      ? strings.nextItem
                      : widget.photos == null
                      ? strings.reviewReceipt
                      : strings.photosAndConfirm,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_rounded, size: 20),
            ],
          ),
        ),
        if (_index > 0)
          TextButton(
            onPressed: _saving ? null : () => _showItem(_index - 1),
            child: Text(MaterialLocalizations.of(context).backButtonTooltip),
          ),
      ],
    );
  }

  Widget _review(
    BuildContext context,
    List<ReceiptDeliveryLine> lines,
    String orderLabel,
  ) {
    final strings = WorkerStrings.of(context);
    final error =
        lines.every((line) => line.cartons == 0) &&
            (_draft?.unexpected.isEmpty ?? true)
        ? strings.noCartonsToConfirm
        : lines.any((line) => !line.isValid)
        ? strings.invalidReceipt
        : null;
    return _withActions(
      body: ListView(
        key: const ValueKey('receiptReview'),
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
        children: [
          if (widget.embedded) ...[
            const Align(
              alignment: Alignment.center,
              child: ReceivingStep(step: 3),
            ),
            const SizedBox(height: 8),
          ],
          ReceivingHeading(
            title: widget.photos == null
                ? strings.reviewReceipt
                : strings.photosAndConfirm,
            detail: orderLabel,
          ),
          if (widget.onSaveNote != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_note),
              title: Text(strings.deliveryNoteText),
              subtitle: _draft?.workerNote.isNotEmpty == true
                  ? Text(_draft!.workerNote)
                  : null,
              onTap: _saving ? null : _note,
            ),
          const SizedBox(height: 20),
          if (widget.onSaveUnexpected != null) _unexpectedGoods(),
          if (_draft?.unexpected.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '${strings.physicalDeliveryTotal}: ${strings.dispatchCartons(lines.fold<int>(0, (sum, line) => sum + line.cartons) + _draft!.unexpected.fold<int>(0, (sum, item) => sum + item.pack.cartons))} · ${lines.any((line) => line.cartons > 0 && line.packs.any((pack) => pack.units == null)) ? strings.officeMissing : strings.piecesCount(lines.fold<int>(0, (sum, line) => sum + line.packs.fold<int>(0, (sum, pack) => sum + (pack.units ?? 0))) + _draft!.unexpected.fold<int>(0, (sum, item) => sum + (item.pack.units ?? 0)))}',
              ),
            ),
          if (_draft?.unexpected.isNotEmpty ?? false)
            Text(strings.orderedGoods),
          ReceiptSummary(
            lines: lines,
            itemPhoto: (line) => ReceiptItemPhoto(
              line: line.orderLine,
              orderId: widget.order.id,
              photos: widget.photos,
            ),
            afterTotals: switch (widget.photos) {
              final photos? => _reviewPhotos(context, photos, lines),
              null => null,
            },
          ),
        ],
      ),
      actions: [
        if (_saving) const LinearProgressIndicator(),
        if (_failed || error != null)
          Text(_failed ? strings.receiptSaveFailed : error!),
        FilledButton(
          onPressed: _saving || error != null ? null : _confirm,
          child: Text(strings.confirmReceipt),
        ),
        TextButton(
          onPressed: _saving
              ? null
              : () => setState(() {
                  _failed = false;
                  _index = 0;
                  _reviewing = false;
                }),
          child: Text(strings.editItems),
        ),
      ],
    );
  }

  Widget _reviewPhotos(
    BuildContext context,
    ReceiptPhotoController photos,
    List<ReceiptDeliveryLine> lines,
  ) {
    final strings = WorkerStrings.of(context);
    final damaged = lines.where(
      (line) => line.cartons > 0 && line.packs.any((p) => p.actual.damaged),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ReceiptPhotoEvidence(
          controller: photos,
          order: widget.order,
          kinds: const [
            ReceiptPhotoKind.receipt,
            ReceiptPhotoKind.supplierReceipt,
            ReceiptPhotoKind.supplierInvoice,
          ],
          compact: true,
        ),
        if (damaged.isNotEmpty)
          ListenableBuilder(
            listenable: photos,
            builder: (context, _) => FutureBuilder(
              future: photos.list(orderId: widget.order.id),
              builder: (context, snapshot) {
                final evidence = snapshot.data;
                if (evidence == null) return const SizedBox.shrink();
                final covered = evidence
                    .where(
                      (photo) => photo.kind == ReceiptPhotoKind.damage.name,
                    )
                    .map((photo) => photo.orderLineId)
                    .toSet();
                return damaged.any(
                      (line) => !covered.contains(line.orderLine.id),
                    )
                    ? Text(strings.damagePhotoMissing)
                    : const SizedBox.shrink();
              },
            ),
          ),
      ],
    );
  }

  Widget _withActions({
    required Widget body,
    required List<Widget> actions,
    bool compact = false,
  }) => Column(
    children: [
      Expanded(child: body),
      DecoratedBox(
        decoration: BoxDecoration(
          color: compact ? Colors.white : null,
          border: compact
              ? const Border(top: BorderSide(color: JahezColors.border))
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: actions,
          ),
        ),
      ),
    ],
  );
}
