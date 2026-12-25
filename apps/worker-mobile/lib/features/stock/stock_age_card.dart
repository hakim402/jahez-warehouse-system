import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../api/stock_age.dart';
import '../../app/worker_theme.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/product_thumbnail.dart';

/// Read-only remaining-lot card for the oldest-first Stock age view.
class StockAgeCard extends StatelessWidget {
  const StockAgeCard({super.key, required this.lot});

  final StockAgeLot lot;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final locale = Localizations.localeOf(context).toString();
    final days = lot.daysInStorage;
    final daysText = days == null ? '—' : workerNumber(context, days);
    final received = lot.receivedAt == null
        ? null
        : DateFormat.yMMMd(locale).format(lot.receivedAt!.toLocal());
    final fallback = ExcludeSemantics(
      child: Container(
        width: 36,
        height: 40,
        decoration: BoxDecoration(
          color: JahezColors.lavender,
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Icon(
          Icons.inventory_2_outlined,
          size: 23,
          color: JahezColors.deep,
        ),
      ),
    );
    final icon = ProductThumbnail(
      reference: lot.photoUrl,
      size: 40,
      fallback: fallback,
    );
    final title = Text(
      lot.nameFor(language) ?? strings.stockItem,
      style: theme.textTheme.titleMedium?.copyWith(height: 1.2),
    );
    final metadata = [
      for (final detail in [lot.customerLabel, lot.supplierAndBrand].nonNulls)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            detail,
            style: theme.textTheme.bodySmall?.copyWith(
              color: JahezColors.muted,
              fontSize: 13,
              height: 1.25,
            ),
          ),
        ),
      if (lot.receiptNo != null || received != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            [
              ?lot.receiptNo,
              if (received != null) strings.stockAgeReceived(received),
            ].nonNulls.join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: JahezColors.muted,
              fontSize: 12,
              height: 1.25,
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _Chip(label: strings.stockCartonUnit(lot.cartons)),
            if (lot.qty != null) _Chip(label: strings.piecesCount(lot.qty!)),
            if (lot.cbm != null)
              _Chip(label: strings.cbmValue(workerNumber(context, lot.cbm!))),
          ],
        ),
      ),
    ];
    final age = Semantics(
      label: days == null
          ? strings.stockAgeUnknown
          : strings.stockAgeDays(days),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            daysText,
            textAlign: TextAlign.end,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: JahezColors.deep,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            strings.stockAgeDaysUnit,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(
              color: JahezColors.muted,
            ),
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < 290 ||
                MediaQuery.textScalerOf(context).scale(14) > 19 ||
                daysText.length > 5;
            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      icon,
                      const SizedBox(width: 10),
                      Expanded(child: title),
                    ],
                  ),
                  ...metadata,
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: age,
                  ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                icon,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, ...metadata],
                  ),
                ),
                const SizedBox(width: 10),
                age,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: JahezColors.muted,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
