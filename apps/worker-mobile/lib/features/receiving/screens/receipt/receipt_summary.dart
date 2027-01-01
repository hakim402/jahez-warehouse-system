import 'package:flutter/material.dart';

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import 'receipt_office_quantity.dart';

class ReceiptSummary extends StatelessWidget {
  const ReceiptSummary({
    super.key,
    required this.lines,
    this.afterTotals,
    this.beforeItems,
    this.itemPhoto,
    this.itemEvidence,
    this.reviewStyle = false,
    this.onEdit,
    this.workerReview = false,
  });

  final List<ReceiptDeliveryLine> lines;
  final bool reviewStyle;
  final bool workerReview;
  final ValueChanged<ReceiptDeliveryLine>? onEdit;
  final Widget? afterTotals;
  final Widget? beforeItems;
  final Widget Function(ReceiptDeliveryLine)? itemEvidence;
  final Widget Function(ReceiptDeliveryLine)? itemPhoto;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final missing = _sum((line) => line.missing);
    final extra = _sum((line) => line.extra);
    final totals = [
      (
        label: strings.receivingDueLabel,
        value: _sum((line) => line.due),
        difference: false,
      ),
      (
        label: strings.arrivedCartons,
        value: _sum((line) => line.cartons),
        difference: false,
      ),
      if (missing > 0)
        (
          label: strings.receivingMissingLabel,
          value: missing,
          difference: true,
        ),
      if (extra > 0)
        (label: strings.extraCartons, value: extra, difference: true),
    ];

    if (reviewStyle) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkflowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.cartonSummary,
                  style: text.titleMedium?.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, box) {
                    final single =
                        box.maxWidth < 220 ||
                        MediaQuery.textScalerOf(context).scale(16) > 30;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final total in totals)
                          SizedBox(
                            width: single
                                ? box.maxWidth
                                : (box.maxWidth - 8) / 2,
                            child: _CartonTotal(
                              label: total.label,
                              value: total.value,
                              difference: total.difference,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (missing == 0 &&
                    extra == 0 &&
                    _sum((line) => line.due) > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      const Icon(
                        Icons.check_circle,
                        size: 17,
                        color: Color(0xff178058),
                      ),
                      Text(
                        strings.reviewQuantitiesMatch,
                        style: text.bodySmall?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (beforeItems case final notice?) ...[
            const SizedBox(height: 12),
            notice,
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.receiptItems,
                  style: text.titleMedium?.copyWith(fontSize: 17),
                ),
              ),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    strings.dispatchProductsCount(lines.length),
                    textAlign: TextAlign.end,
                    style: text.bodySmall?.copyWith(color: JahezColors.muted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (index, line) in lines.indexed) ...[
            _itemRow(context, line, index),
            if (onEdit != null && !workerReview)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => onEdit!(line),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(WorkerStrings.of(context).receiveEditItem),
                ),
              ),
            const SizedBox(height: 10),
          ],
          if (afterTotals case final details?) ...[
            const SizedBox(height: 4),
            details,
          ],
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(strings.cartonSummary, style: text.titleLarge),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: JahezColors.lavender,
            borderRadius: BorderRadius.circular(16),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scaled = MediaQuery.textScalerOf(context).scale(16);
              final columns = (constraints.maxWidth / (scaled * 4))
                  .floor()
                  .clamp(1, totals.length);
              const gap = 6.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final total in totals)
                    SizedBox(
                      width: width,
                      child: _CartonTotal(
                        label: total.label,
                        value: total.value,
                        difference: total.difference,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        if (afterTotals case final details?) ...[
          const SizedBox(height: 14),
          details,
        ],
        const SizedBox(height: 14),
        Text(strings.receiptItems, style: text.titleLarge),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: JahezColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              for (final (index, line) in lines.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 10, endIndent: 10),
                _itemRow(context, line, index),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _itemRow(BuildContext context, ReceiptDeliveryLine line, int index) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    if (reviewStyle) {
      return WorkflowPanel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          key: PageStorageKey('review-${line.orderLine.id}'),
          tilePadding: const EdgeInsetsDirectional.only(start: 12, end: 8),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          shape: const Border(),
          collapsedShape: const Border(),
          title: Row(
            children: [
              SizedBox(
                width: 58,
                height: workerReview ? 56 : 48,
                child: Stack(
                  alignment: AlignmentDirectional.topStart,
                  children: [
                    Image.asset(
                      'assets/brand/queue-cartons-icon.png',
                      width: 48,
                      height: 48,
                      excludeFromSemantics: true,
                    ),
                    ?itemPhoto?.call(line),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.orderLine.nameFor(locale) ??
                          strings.itemProgress(index + 1, lines.length),
                      style: text.titleSmall?.copyWith(fontSize: 15),
                    ),
                    if (line.orderLine.modelNumber case final model?)
                      Text(
                        strings.receivingModel(model),
                        style: text.bodySmall?.copyWith(
                          fontSize: 11,
                          color: JahezColors.muted,
                        ),
                      ),
                    const SizedBox(height: 5),
                    if (workerReview) ...[
                      ReceiptOfficeQuantity(line: line.orderLine),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          WorkflowBadge(
                            line.cartons == 0
                                ? strings.receivingNotArrived
                                : strings.receivingReceivedCartons(
                                    line.cartons,
                                  ),
                            tone: line.cartons == 0
                                ? WorkerTone.neutral
                                : WorkerTone.success,
                          ),
                          if (line.missing > 0)
                            WorkflowBadge(
                              '${strings.receivingMissingLabel}: ${line.missing}',
                              tone: WorkerTone.attention,
                            ),
                          if (line.extra > 0)
                            WorkflowBadge(
                              '${strings.extraCartons}: ${line.extra}',
                              tone: WorkerTone.attention,
                            ),
                        ],
                      ),
                    ] else
                      WorkflowBadge(
                        strings.receivingCartonProgress(line.cartons, line.due),
                      ),
                    if (line.packs.any((pack) => pack.actual.damaged))
                      Text(
                        strings.damagedGoods,
                        style: text.bodySmall?.copyWith(
                          color: WorkerTone.attention.foreground,
                        ),
                      ),
                  ],
                ),
              ),
              if (workerReview && onEdit != null)
                IconButton(
                  tooltip: strings.receiveEditItem,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => onEdit!(line),
                ),
            ],
          ),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                ..._details(context, line),
                if (itemEvidence case final evidence? when line.cartons > 0)
                  evidence(line),
              ],
            ),
          ],
        ),
      );
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [
        Row(
          children: [
            ?itemPhoto?.call(line),
            Expanded(
              flex: 3,
              child: Text(
                line.orderLine.nameFor(locale) ??
                    strings.itemProgress(index + 1, lines.length),
                style: text.titleMedium,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  strings.receivingCartonProgress(line.cartons, line.due),
                  textAlign: TextAlign.end,
                  style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
              ),
            ),
          ],
        ),
        ..._details(context, line),
      ],
    );
    if (itemEvidence case final evidence? when line.cartons > 0) {
      return ExpansionTile(
        key: PageStorageKey(line.orderLine.id),
        title: content,
        tilePadding: const EdgeInsetsDirectional.only(start: 12, end: 8),
        shape: const Border(),
        collapsedShape: const Border(),
        children: [evidence(line)],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      child: content,
    );
  }

  List<Widget> _details(BuildContext context, ReceiptDeliveryLine line) => [
    if (line.cartons > 0)
      for (final pack in line.packs) ...receiptPackDetails(context, pack),
  ];

  int _sum(int Function(ReceiptDeliveryLine) value) =>
      lines.fold(0, (total, line) => total + value(line));
}

List<Widget> receiptPackDetails(BuildContext context, ReceiptPack pack) {
  final s = WorkerStrings.of(context);
  final m = pack.actual.measurements;
  final cbm = pack.serverCbm ?? m.cbm(pack.cartons);
  return [
    if (pack.pieces != null)
      Text(
        '${s.packCount(pack.cartons, pack.pieces!)} · ${s.piecesCount(pack.units!)}',
      )
    else if (pack.units != null)
      Text(s.piecesCount(pack.units!)),
    if (pack.actual.damaged) Text(s.damagedGoods),
    if (pack.actual.modelNo.isNotEmpty)
      Text('${s.observedModel} · ${pack.actual.modelNo}'),
    if (pack.actual.observation.isNotEmpty) Text(pack.actual.observation),
    if (m.lengthCm != null && m.widthCm != null && m.heightCm != null)
      Text(
        s.cartonSizeValue(
          workerNumber(context, m.lengthCm!),
          workerNumber(context, m.widthCm!),
          workerNumber(context, m.heightCm!),
        ),
      ),
    if (cbm != null) Text(s.cbmValue(workerNumber(context, cbm))),
    if (m.weightKg case final weight?)
      Text(s.weightValue(workerNumber(context, weight))),
  ];
}

class _CartonTotal extends StatelessWidget {
  const _CartonTotal({
    required this.label,
    required this.value,
    required this.difference,
  });

  final String label;
  final int value;
  final bool difference;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const amber = Color(0xff835000);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: difference ? const Color(0xfffff2da) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          children: [
            Text(
              workerNumber(context, value),
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(
                color: difference ? amber : JahezColors.deep,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(
                color: difference ? amber : JahezColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
