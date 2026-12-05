import 'package:flutter/material.dart';

import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';

class ReceiptSummary extends StatelessWidget {
  const ReceiptSummary({super.key, required this.lines, this.afterTotals});

  final List<ReceiptDeliveryLine> lines;
  final Widget? afterTotals;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: JahezColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(strings.cartonSummary, style: text.titleLarge),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns =
                        MediaQuery.textScalerOf(context).scale(16) > 23
                        ? 2
                        : totals.length;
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
              ],
            ),
          ),
        ),
        if (afterTotals case final details?) ...[
          const SizedBox(height: 14),
          details,
        ],
        const SizedBox(height: 14),
        for (final (index, line) in lines.indexed) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  line.orderLine.nameFor(locale) ??
                      strings.itemProgress(index + 1, lines.length),
                  style: text.titleMedium,
                ),
                Text(
                  strings.receivingCartonProgress(line.cartons, line.due),
                  style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
                if (line.cartons > 0) ...[
                  if (line.details.damaged) Text(strings.damagedGoods),
                  ..._measurements(context, line),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  int _sum(int Function(ReceiptDeliveryLine) value) =>
      lines.fold(0, (total, line) => total + value(line));

  List<Widget> _measurements(BuildContext context, ReceiptDeliveryLine line) {
    final strings = WorkerStrings.of(context);
    final measurements = line.details.measurements;
    final cbm = measurements.cbm(line.cartons);
    return [
      if (cbm != null) ...[
        Text(
          strings.cartonSizeValue(
            workerNumber(context, measurements.lengthCm!),
            workerNumber(context, measurements.widthCm!),
            workerNumber(context, measurements.heightCm!),
          ),
        ),
        Text(strings.cbmValue(workerNumber(context, cbm))),
      ],
      if (measurements.weightKg case final weight?)
        Text(strings.weightValue(workerNumber(context, weight))),
    ];
  }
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
                color: difference ? amber : JahezColors.ink,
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
