import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import 'receipt_measurements_screen.dart';
import 'receipt_item_photo.dart';
import 'receipt_problem_screen.dart';
import 'receipt_summary.dart';
import 'receipt_status_panel.dart';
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
    this.sync,
    this.photos,
    this.embedded = true,
  });

  final WorkerOrder order;
  final ReceiptDraft? draft;
  final LocalReceipt? confirmed;
  final Future<ReceiptDraft?> Function(WorkerOrderLine, ReceiptLineDetails)
  onSaveDetails;
  final Future<LocalReceipt?> Function() onConfirm;
  final Future<ReceiptDraft?> Function(WorkerOrderLine, int) onSave;
  final VoidCallback onDone;
  final ReceiptSyncController? sync;
  final ReceiptPhotoController? photos;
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

  Future<void> _persist(Future<void> Function() operation) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await operation();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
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

  Future<void> _editMeasurements(ReceiptDeliveryLine delivery) async {
    final line = delivery.orderLine;
    final updated = await Navigator.of(context).push<ReceiptMeasurements>(
      MaterialPageRoute(
        builder: (context) => ReceiptMeasurementsScreen(
          itemName:
              line.nameFor(Localizations.localeOf(context).languageCode) ??
              WorkerStrings.of(context).checkGoods,
          cartons: delivery.cartons,
          initial: delivery.details.measurements,
          itemPhoto: ReceiptItemPhoto(
            line: line,
            orderId: widget.order.id,
            photos: widget.photos,
          ),
        ),
      ),
    );
    if (mounted && updated != null) {
      await _saveDetails(
        line,
        ReceiptLineDetails(
          measurements: updated,
          damaged: delivery.details.damaged,
        ),
      );
    }
  }

  Future<void> _editDamage(ReceiptDeliveryLine delivery) async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ReceiptProblemScreen(
          delivery: delivery,
          order: widget.order,
          photos: widget.photos,
        ),
      ),
    );
    if (mounted && updated != null) {
      await _saveDetails(
        delivery.orderLine,
        ReceiptLineDetails(
          measurements: delivery.details.measurements,
          damaged: updated,
        ),
      );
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
      appBar: ReceivingAppBar(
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
    final itemName = line.nameFor(locale);
    final canEditDetails = !_saving && cartons > 0;
    return _withActions(
      body: ListView(
        key: ValueKey(_index),
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
        children: [
          if (widget.embedded) ...[
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: ReceivingStep(step: 2),
            ),
            const SizedBox(height: 8),
          ],
          ReceivingHeading(title: strings.checkGoods, detail: orderLabel),
          const SizedBox(height: 18),
          Container(
            constraints: const BoxConstraints(minHeight: 62),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xfff8f5ff),
              border: Border.all(color: JahezColors.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                ReceiptItemPhoto(
                  line: line,
                  orderId: order.id,
                  photos: widget.photos,
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    itemName ?? itemProgress,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (itemName != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(
                        itemProgress,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          _CartonCounter(
            cartons: cartons,
            due: line.remainingCartons,
            onDecrease: _saving || cartons <= 0
                ? null
                : () => _save(line, cartons - 1),
            onEdit: _saving ? null : () => _edit(line, cartons),
            onIncrease: _saving || cartons >= line.maximumReceiptCartons
                ? null
                : () => _save(line, cartons + 1),
          ),
          const SizedBox(height: 12),
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: JahezColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const _DetailIcon(Icons.straighten_outlined),
                  title: Text(strings.sizeAndWeight),
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: JahezColors.deep,
                  ),
                  onTap: canEditDetails
                      ? () => _editMeasurements(delivery)
                      : null,
                  enabled: canEditDetails,
                  minTileHeight: 48,
                ),
                const Divider(height: 1, indent: 12, endIndent: 12),
                ListTile(
                  leading: const _DetailIcon(
                    Icons.warning_amber_rounded,
                    warning: true,
                  ),
                  title: Text(strings.reportProblem),
                  subtitle: delivery.details.damaged && cartons > 0
                      ? Text(strings.damagedGoods)
                      : null,
                  trailing: const Icon(
                    Icons.chevron_right,
                    color: JahezColors.deep,
                  ),
                  onTap: canEditDetails ? () => _editDamage(delivery) : null,
                  enabled: canEditDetails,
                  minTileHeight: 48,
                ),
              ],
            ),
          ),
          if (widget.photos case final photos? when cartons > 0) ...[
            const SizedBox(height: 14),
            ReceiptPhotoEvidence(
              key: ValueKey(line.id),
              controller: photos,
              order: order,
              orderLineId: line.id,
              kinds: const [ReceiptPhotoKind.line, ReceiptPhotoKind.piece],
              compact: true,
            ),
          ],
        ],
      ),
      actions: [
        if (_draft != null && !_failed && !_saving)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              strings.savedDraft,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: JahezColors.muted,
              ),
            ),
          ),
        if (_saving) const LinearProgressIndicator(),
        if (_failed) Text(strings.draftStorageError),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: JahezColors.deep,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _saving || _failed
              ? null
              : hasNext
              ? () => setState(() => _index++)
              : () => setState(() => _reviewing = true),
          child: Text(
            hasNext
                ? strings.nextItem
                : widget.photos == null
                ? strings.reviewReceipt
                : strings.photosAndConfirm,
          ),
        ),
        if (_index > 0)
          TextButton(
            onPressed: _saving ? null : () => setState(() => _index--),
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
    final error = lines.every((line) => line.cartons == 0)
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
          const SizedBox(height: 20),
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
      (line) => line.cartons > 0 && line.details.damaged,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ReceiptPhotoEvidence(
          controller: photos,
          order: widget.order,
          kinds: const [ReceiptPhotoKind.receipt],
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

  Widget _withActions({required Widget body, required List<Widget> actions}) =>
      Column(
        children: [
          Expanded(child: body),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: actions,
            ),
          ),
        ],
      );
}

class _DetailIcon extends StatelessWidget {
  const _DetailIcon(this.icon, {this.warning = false});
  final IconData icon;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 34,
    decoration: BoxDecoration(
      color: warning ? const Color(0xffffebd9) : JahezColors.lavender,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Icon(
      icon,
      color: warning ? const Color(0xff9d500b) : JahezColors.deep,
    ),
  );
}

class _CartonCounter extends StatelessWidget {
  const _CartonCounter({
    required this.cartons,
    required this.due,
    required this.onDecrease,
    required this.onEdit,
    required this.onIncrease,
  });

  final int cartons;
  final int due;
  final VoidCallback? onDecrease;
  final VoidCallback? onEdit;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final stepStyle = IconButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: JahezColors.deep,
      minimumSize: const Size(56, 52),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xffefe8ff),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          spacing: 8,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(strings.cartonsArrived, style: text.titleLarge),
            ),
            Row(
              spacing: 10,
              children: [
                IconButton.outlined(
                  tooltip: strings.decreaseCartons,
                  style: stepStyle,
                  onPressed: onDecrease,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: JahezColors.ink,
                      minimumSize: const Size(0, 54),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 5,
                      ),
                      side: BorderSide.none,
                    ),
                    child: Semantics(
                      label: strings.editCartons,
                      child: Text(
                        workerNumber(context, cartons),
                        textAlign: TextAlign.center,
                        style: text.headlineMedium?.copyWith(
                          color: JahezColors.deep,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: strings.increaseCartons,
                  style: stepStyle,
                  onPressed: onIncrease,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Text(
              strings.receivingCartonsDue(due),
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: JahezColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
