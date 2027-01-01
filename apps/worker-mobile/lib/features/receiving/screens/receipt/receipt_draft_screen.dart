import 'receiving_product_drawer.dart';
import 'receiving_editor_drawer.dart';
import '../../../../shared/widgets/product_thumbnail.dart';
import 'receiving_photos_drawer.dart';
import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'receipt_item_photo.dart';
import 'receipt_office_quantity.dart';
import 'receipt_summary.dart';
import 'receipt_note_sheet.dart';
import 'receipt_status_panel.dart';
import 'unexpected_product_screen.dart';
import 'unexpected_goods_widgets.dart';
import '../receiving_header.dart';
import '../../../photos/receipt_photo_controller.dart';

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

  Future<void> _editProduct(ReceiptDeliveryLine line) async {
    await openReceivingEditor<void>(
      context,
      constrainHeight: false,
      allowAccidentalDismissal: false,
      ReceivingProductDrawer(
        order: widget.order,
        delivery: line,
        checked: _draft?.cartons.containsKey(line.orderLine.id) ?? false,
        photos: widget.photos,
        onSave: (details) async {
          await _saveDetails(line.orderLine, details);
          return mounted && !_failed;
        },
      ),
    );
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

  String _packingSummary(WorkerStrings s, ReceiptDeliveryLine line) {
    if (!(_draft?.cartons.containsKey(line.orderLine.id) ?? false)) {
      return s.receiveUnchecked;
    }
    if (line.cartons == 0) return s.receiveAbsent;
    if (line.packs.length > 1) {
      return '${s.dispatchCartons(line.cartons)} · ${s.packSizes(line.packs.length)}';
    }
    final pack = line.packs.single;
    if (pack.pieces != null) {
      return s.receivingPackingCompact(pack.cartons, pack.pieces!);
    }
    return [
      s.dispatchCartons(line.cartons),
      if (pack.units != null) s.piecesCount(pack.units!),
    ].join(' · ');
  }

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
    if (widget.embedded) return _guardReviewBack(content);
    final syncedView =
        _confirmed?.acknowledgment != null &&
        _confirmed?.acknowledgment?.stockState != 'held';
    return _guardReviewBack(
      Scaffold(
        backgroundColor: _confirmed != null && !syncedView
            ? Colors.white
            : workerWorkflowBackground,
        appBar: _confirmed == null
            ? AppBar(
                title: Text(
                  _reviewing
                      ? WorkerStrings.of(context).reviewReceipt
                      : WorkerStrings.of(context).receiving,
                ),
                leading: _reviewing
                    ? BackButton(onPressed: _saving ? null : _backToProducts)
                    : null,
                backgroundColor: workerWorkflowBackground,
              )
            : ReceivingAppBar(
                backgroundColor: _confirmed != null && !syncedView
                    ? Colors.white
                    : workerWorkflowBackground,
                step: _reviewing || _confirmed != null ? 3 : 2,
                centerTitle: true,
              ),
        body: SafeArea(child: content),
      ),
    );
  }

  void _backToProducts() => setState(() {
    _failed = false;
    _reviewing = false;
  });

  Widget _guardReviewBack(Widget child) => PopScope(
    canPop: !_saving && (!_reviewing || _confirmed != null),
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && !_saving && _reviewing) _backToProducts();
    },
    child: child,
  );

  Widget _content(BuildContext context) {
    final draft = _draft ?? ReceiptDraft('', widget.order, const {});
    final confirmed = _confirmed;
    final order = confirmed?.order ?? draft.order;
    final s = WorkerStrings.of(context);
    final lines = confirmed?.delivery ?? draft.delivery;
    final locale = Localizations.localeOf(context).languageCode;
    final orderLabel = [
      order.supplierFor(locale),
      ?order.shippingMark,
    ].join(' · ');
    if (confirmed != null) {
      return ReceiptStatusPanel(
        initialReceipt: confirmed,
        onDone: widget.onDone,
        sync: widget.sync,
        photos: widget.photos,
        onOpenOffice: widget.onOpenOffice,
      );
    }
    if (_reviewing) return _review(context, lines, orderLabel);
    final checked = lines
        .where((line) => draft.cartons.containsKey(line.orderLine.id))
        .length;
    final remaining = lines.length - checked;
    final text = Theme.of(context).textTheme;
    return _withActions(
      compact: true,
      body: ListView(
        controller: _checkScroll,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
        children: [
          WorkflowHero(
            title: order.supplierFor(locale),
            subtitle: order.shippingMark ?? order.number,
            illustration: 'assets/brand/activity-received.png',
            illustrationSize: const Size(68, 58),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(s.receivingProducts, style: text.titleLarge),
              ),
              Flexible(
                child: Text(
                  s.receivingCheckedProgress(checked, lines.length),
                  style: text.bodySmall,
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final line in lines) ...[
            WorkflowPanel(
              padding: EdgeInsets.zero,
              child: InkWell(
                onTap: _saving ? null : () => _editProduct(line),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      ReceiptItemPhoto(
                        line: line.orderLine,
                        orderId: order.id,
                        photos: widget.photos,
                        size: 76,
                        fallback: const ReceivingProductPhotoFallback(size: 76),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.orderLine.nameFor(locale) ?? s.stockProduct,
                              style: text.titleMedium,
                            ),
                            if (line.orderLine.modelNumber != null)
                              Text(
                                s.receivingModel(line.orderLine.modelNumber!),
                                style: text.bodySmall?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                            const SizedBox(height: 4),
                            ReceiptOfficeQuantity(line: line.orderLine),
                            if (draft.cartons.containsKey(line.orderLine.id) &&
                                line.cartons > 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                _packingSummary(s, line),
                                style: text.bodySmall,
                              ),
                            ],
                            const SizedBox(height: 8),
                            WorkflowBadge(
                              !draft.cartons.containsKey(line.orderLine.id)
                                  ? s.receivingNotChecked
                                  : line.cartons > 0
                                  ? s.receivingArrived
                                  : s.receivingNotArrived,
                              tone:
                                  !draft.cartons.containsKey(line.orderLine.id)
                                  ? WorkerTone.attention
                                  : line.cartons > 0
                                  ? WorkerTone.success
                                  : WorkerTone.neutral,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: JahezColors.muted),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (widget.onSaveUnexpected != null)
            OutlinedButton.icon(
              onPressed: _saving ? null : _showUnexpectedGoods,
              icon: const Icon(Icons.add),
              label: Text(s.unexpectedProducts),
            ),
          if (draft.unexpected.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final item in draft.unexpected)
              ListTile(
                title: Text(item.name),
                subtitle: Text(s.dispatchCartons(item.pack.cartons)),
                trailing: const Icon(Icons.chevron_right),
                onTap: _saving ? null : () => _unexpected(item),
              ),
          ],
        ],
      ),
      actions: [
        if (_saving) const LinearProgressIndicator(),
        if (_failed) Text(s.draftStorageError),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _saving || remaining > 0
                ? null
                : () => setState(() => _reviewing = true),
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 52),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            child: Text(s.reviewReceipt, textAlign: TextAlign.center),
          ),
        ),
        if (remaining > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              s.receivingRemaining(remaining),
              style: text.bodySmall?.copyWith(color: JahezColors.muted),
            ),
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
        : lines.any((line) => !line.isValid) ||
              (_draft?.unexpected.any((item) => !item.valid) ?? false) ||
              lines
                          .where((line) => line.cartons > 0)
                          .fold<int>(
                            0,
                            (sum, line) => sum + line.packs.length,
                          ) +
                      (_draft?.unexpected.length ?? 0) >
                  250
        ? strings.invalidReceipt
        : null;
    final unexpected = _draft?.unexpected ?? [];
    return _withActions(
      compact: true,
      body: ListView(
        key: const ValueKey('receiptReview'),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        children: [
          if (widget.embedded)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: BackButton(onPressed: _saving ? null : _backToProducts),
            ),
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
            workerReview: true,
            beforeItems:
                lines.any((line) => line.missing > 0 || line.extra > 0) ||
                    unexpected.isNotEmpty
                ? WorkflowPanel(
                    color: const Color(0xFFFFF1DF),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.info_outline,
                          size: 20,
                          color: Color(0xFF89521D),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            strings.receivingReviewDifferences,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  )
                : null,
            onEdit: _saving ? null : _editProduct,
            itemPhoto: (line) => ReceiptItemPhoto(
              line: line.orderLine,
              orderId: widget.order.id,
              photos: widget.photos,
              size: 56,
              fallback: const ReceivingProductPhotoFallback(size: 56),
            ),
          ),
          if (unexpected.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              strings.unexpectedProducts,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final item in unexpected) ...[
              _unexpectedReview(item),
              const SizedBox(height: 10),
            ],
            WorkflowPanel(
              child: Text(
                '${strings.physicalDeliveryTotal}: ${strings.dispatchCartons(lines.fold<int>(0, (sum, line) => sum + line.cartons) + unexpected.fold<int>(0, (sum, item) => sum + item.pack.cartons))} · ${lines.any((line) => line.cartons > 0 && line.packs.any((pack) => pack.units == null)) ? strings.officeMissing : strings.piecesCount(lines.fold<int>(0, (sum, line) => sum + line.packs.fold<int>(0, (sum, pack) => sum + (pack.units ?? 0))) + unexpected.fold<int>(0, (sum, item) => sum + (item.pack.units ?? 0)))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
          if (widget.photos case final photos?) ...[
            const SizedBox(height: 10),
            _reviewPhotos(context, photos, lines),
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
          child: Text(strings.confirmReceipt, textAlign: TextAlign.center),
        ),
      ],
    );
  }

  Widget _unexpectedReview(UnexpectedReceiptItem item) {
    final s = WorkerStrings.of(context);
    return WorkflowPanel(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: PageStorageKey('review-unexpected-${item.id}'),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: ProductThumbnail(
          reference: item.product['photoUrl'] as String?,
          size: 48,
          fallback: const WorkflowIcon(Icons.inventory_2_outlined),
        ),
        title: Text(item.name, style: Theme.of(context).textTheme.titleSmall),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.kind == 'wrong' ? s.wrongProduct : s.additionalProduct,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            WorkflowBadge(
              s.receivingReceivedCartons(item.pack.cartons),
              tone: WorkerTone.attention,
            ),
          ],
        ),
        trailing: widget.onSaveUnexpected == null
            ? null
            : IconButton(
                tooltip: s.receiveEditItem,
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: _saving ? null : () => _unexpected(item),
              ),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: receiptPackDetails(context, item.pack),
          ),
        ],
      ),
    );
  }

  Widget _reviewPhotos(
    BuildContext context,
    ReceiptPhotoController photos,
    List<ReceiptDeliveryLine> lines,
  ) {
    final s = WorkerStrings.of(context);
    final unexpected = _draft?.unexpected ?? const <UnexpectedReceiptItem>[];
    void open() => openReceivingPhotos(
      context,
      order: widget.order,
      controller: photos,
      products: [
        for (final line in lines)
          (
            id: line.orderLine.id,
            name:
                line.orderLine.nameFor(
                  Localizations.localeOf(context).languageCode,
                ) ??
                s.stockProduct,
            damaged:
                line.cartons > 0 && line.packs.any((p) => p.actual.damaged),
          ),
      ],
      unexpected: unexpected,
    );
    return ListenableBuilder(
      listenable: photos,
      builder: (context, _) => FutureBuilder(
        future: photos.list(orderId: widget.order.id),
        builder: (context, snapshot) {
          final evidence = snapshot.data;
          final covered =
              evidence
                  ?.where((photo) => photo.kind == ReceiptPhotoKind.damage.name)
                  .map((photo) => photo.orderLineId)
                  .toSet() ??
              <String?>{};
          final needsDamage =
              evidence != null &&
              (lines.any(
                    (line) =>
                        line.cartons > 0 &&
                        line.packs.any((p) => p.actual.damaged) &&
                        !covered.contains(line.orderLine.id),
                  ) ||
                  unexpected.any(
                    (item) =>
                        item.pack.actual.damaged && !covered.contains(item.id),
                  ));
          return WorkflowPanel(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey('review-photos-card'),
              leading: const WorkflowIcon(Icons.photo_library_outlined),
              title: Text(
                s.receiptPhotos,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              subtitle: snapshot.hasError
                  ? Text(s.photoUnavailable)
                  : needsDamage
                  ? Text(s.damagePhotoMissing)
                  : evidence == null
                  ? null
                  : Text(
                      evidence.isEmpty
                          ? s.reviewNotAdded
                          : s.checkPhotoCount(evidence.length),
                    ),
              trailing: const Icon(Icons.chevron_right),
              onTap: _saving ? null : open,
            ),
          );
        },
      ),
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
