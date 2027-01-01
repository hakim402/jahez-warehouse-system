import 'receiving_editor_drawer.dart';
import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'check_goods_widgets.dart';
import 'receipt_measurements_screen.dart';
import 'receipt_packing_screen.dart';
import 'receipt_item_photo.dart';
import 'receipt_problem_screen.dart';
import 'receipt_summary.dart';
import 'receipt_note_sheet.dart';
import 'receipt_status_panel.dart';
import 'unexpected_product_screen.dart';
import 'unexpected_goods_widgets.dart';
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
  bool _returnToReview = false;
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
    if (mounted) {
      setState(() {
        if (saved != null) {
          _draft = saved;
        } else {
          _failed = true;
        }
      });
    }
  });

  Future<void> _saveDetails(WorkerOrderLine line, ReceiptLineDetails details) =>
      _persist(() async {
        final saved = await widget.onSaveDetails(line, details);
        if (mounted) {
          setState(() {
            if (saved != null) {
              _draft = saved;
            } else {
              _failed = true;
            }
          });
        }
      });

  Future<void> _confirm() => _persist(() async {
    final saved = await widget.onConfirm();
    if (mounted && saved != null) setState(() => _confirmed = saved);
  });

  Future<void> _packing(ReceiptDeliveryLine delivery, String orderLabel) async {
    final packs = await openReceivingEditor<List<ReceiptPack>>(
      context,
      ReceiptPackingScreen(
        drawer: true,
        delivery: delivery,
        orderLabel: orderLabel,
        itemPhoto: ReceiptItemPhoto(
          line: delivery.orderLine,
          orderId: widget.order.id,
          photos: widget.photos,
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
      final updated = await openReceivingEditor<ReceiptMeasurements>(
        context,
        ReceiptMeasurementsScreen(
          drawer: true,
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
      next = await openReceivingEditor<ReceiptLineDetails>(
        context,
        ReceiptProblemScreen(
          drawer: true,
          delivery: ReceiptDeliveryLine(line, pack.cartons, initial),
          order: widget.order,
          photos: widget.photos,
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
      if (mounted) {
        setState(() {
          if (saved != null) {
            _draft = saved;
          } else {
            _failed = true;
          }
        });
      }
    });
  }

  Future<void> _showUnexpectedGoods() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => ValueListenableBuilder(
      valueListenable: _sheetRevision,
      builder: (context, _, child) => UnexpectedGoodsSheet(
        items: _draft?.unexpected ?? [],
        order: widget.order,
        busy: _saving,
        photos: widget.photos,
        onAdd: _unexpected,
        onEdit: _unexpected,
        onRemove: (item) => _persist(() async {
          final saved = await widget.onSaveUnexpected!(
            (_draft?.unexpected ?? []).where((v) => v.id != item.id).toList(),
          );
          if (mounted) {
            setState(() {
              if (saved != null) {
                _draft = saved;
              } else {
                _failed = true;
              }
            });
          }
        }),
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

  Future<void> _note() async {
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (context) =>
          ReceiptNoteSheet(initialValue: _draft?.workerNote ?? ''),
    );
    if (mounted && note != null) {
      await _persist(() async {
        final saved = await widget.onSaveNote!(note);
        if (mounted) {
          setState(() {
            if (saved != null) {
              _draft = saved;
            } else {
              _failed = true;
            }
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = _content(context);
    if (widget.embedded) return content;
    final syncedView =
        _confirmed?.acknowledgment != null &&
        _confirmed?.acknowledgment?.stockState != 'held';
    return Scaffold(
      backgroundColor: _confirmed != null && !syncedView
          ? Colors.white
          : workerWorkflowBackground,
      appBar: ReceivingAppBar(
        backgroundColor: _confirmed != null && !syncedView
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
    final canEditDetails = !_saving;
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
          WorkflowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('${strings.receivingDueLabel}: ${line.remainingCartons}'),
                Text(
                  _draft?.cartons.containsKey(line.id) == true
                      ? strings.receiveChecked
                      : strings.receiveUnchecked,
                  style: theme.textTheme.titleSmall,
                ),
                if (_draft?.cartons.containsKey(line.id) == true)
                  Text('${strings.arrivedCartons}: $cartons'),
                TextButton.icon(
                  onPressed: _saving
                      ? null
                      : () => _packing(delivery, orderLabel),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(strings.packingDetails),
                ),
                TextButton(
                  onPressed: _saving ? null : () => _save(line, 0),
                  child: Text(strings.receiveAbsent),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _checkPanel([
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
              title: strings.receiveDetails,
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
              : () async {
                  await _save(line, cartons);
                  if (!mounted || _failed) return;
                  if (!(_returnToReview || !hasNext)) {
                    _showItem(_index + 1);
                    return;
                  }
                  setState(() {
                    _reviewing = true;
                    _returnToReview = false;
                  });
                },
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _returnToReview || !hasNext
                      ? (_draft?.cartons.containsKey(line.id) == true
                            ? strings.reviewReceipt
                            : '${strings.receiveAccept} · ${strings.reviewReceipt}')
                      : (_draft?.cartons.containsKey(line.id) == true
                            ? strings.nextItem
                            : '${strings.receiveAccept} · ${strings.nextItem}'),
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
        : lines.any(
            (line) =>
                !(_draft?.cartons.containsKey(line.orderLine.id) ?? false),
          )
        ? strings.receiveCheckAll
        : lines.any((line) => !line.isValid)
        ? strings.invalidReceipt
        : null;
    final unexpected = _draft?.unexpected ?? [];
    return _withActions(
      compact: true,
      body: ListView(
        key: const ValueKey('receiptReview'),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        children: [
          if (widget.embedded) ...[
            const Align(
              alignment: Alignment.center,
              child: ReceivingStep(step: 3),
            ),
            const SizedBox(height: 8),
          ],
          WorkflowHero(
            title: strings.reviewReceipt,
            subtitle: orderLabel,
            illustration: 'assets/brand/receiving-review.png',
            illustrationSize: const Size(70, 62),
          ),
          const SizedBox(height: 12),
          if (unexpected.isNotEmpty) ...[
            Text(
              strings.orderedGoods,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
          ],
          ReceiptSummary(
            lines: lines,
            reviewStyle: true,
            onEdit: (line) => setState(() {
              _index = lines.indexOf(line);
              _reviewing = false;
              _returnToReview = true;
            }),
            itemPhoto: (line) => ReceiptItemPhoto(
              line: line.orderLine,
              orderId: widget.order.id,
              photos: widget.photos,
              size: 48,
            ),
            afterTotals: switch (widget.photos) {
              final photos? => _reviewPhotos(context, photos, lines),
              null => null,
            },
          ),
          if (unexpected.isNotEmpty) ...[
            const SizedBox(height: 10),
            WorkflowPanel(
              child: Text(
                '${strings.physicalDeliveryTotal}: ${strings.dispatchCartons(lines.fold<int>(0, (sum, line) => sum + line.cartons) + unexpected.fold<int>(0, (sum, item) => sum + item.pack.cartons))} · ${lines.any((line) => line.cartons > 0 && line.packs.any((pack) => pack.units == null)) ? strings.officeMissing : strings.piecesCount(lines.fold<int>(0, (sum, line) => sum + line.packs.fold<int>(0, (sum, pack) => sum + (pack.units ?? 0))) + unexpected.fold<int>(0, (sum, item) => sum + (item.pack.units ?? 0)))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
          if (widget.onSaveNote != null) ...[
            const SizedBox(height: 10),
            WorkflowPanel(
              padding: EdgeInsets.zero,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                leading: const WorkflowIcon(Icons.edit_note_outlined),
                title: Text(
                  strings.deliveryNoteText,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontSize: 14),
                ),
                subtitle: Text(
                  _draft?.workerNote.isNotEmpty == true
                      ? _draft!.workerNote
                      : strings.reviewNoteHint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: JahezColors.muted,
                  ),
                ),
                trailing: const Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: JahezColors.deep,
                ),
                onTap: _saving ? null : _note,
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (_saving) const LinearProgressIndicator(),
        if (_failed || error != null)
          Text(_failed ? strings.receiptSaveFailed : error!),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _saving || error != null ? null : _confirm,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  strings.confirmReceipt,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.check_rounded, size: 20),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: _saving
              ? null
              : () => setState(() {
                  _failed = false;
                  _returnToReview = false;
                  _index = 0;
                  _reviewing = false;
                }),
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: Text(strings.editItems),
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
          reviewRows: true,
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
                    ? Column(
                        children: [
                          Text(strings.damagePhotoMissing),
                          for (final line in damaged.where(
                            (line) => !covered.contains(line.orderLine.id),
                          ))
                            TextButton.icon(
                              icon: const Icon(Icons.add_a_photo_outlined),
                              label: Text(
                                '${strings.receiveDamagePhoto} · ${line.orderLine.nameFor(Localizations.localeOf(context).languageCode) ?? strings.stockProduct}',
                              ),
                              onPressed: _saving
                                  ? null
                                  : () => showModalBottomSheet<void>(
                                      context: context,
                                      isScrollControlled: true,
                                      useSafeArea: true,
                                      showDragHandle: true,
                                      builder: (context) => SafeArea(
                                        child: SingleChildScrollView(
                                          padding: const EdgeInsets.all(20),
                                          child: ReceiptPhotoEvidence(
                                            controller: photos,
                                            order: widget.order,
                                            orderLineId: line.orderLine.id,
                                            kinds: const [
                                              ReceiptPhotoKind.damage,
                                            ],
                                            damageReport: true,
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                        ],
                      )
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
