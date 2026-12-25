import 'package:flutter/material.dart';

import '../../shared/widgets/product_thumbnail.dart';
import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';

class StockBalanceCard extends StatelessWidget {
  const StockBalanceCard({super.key, required this.stock});

  final WorkerStock stock;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final volume = stock.cbm;
    final quantity = workerNumber(context, stock.cartons);
    final details = {stock.customerLabel, stock.supplierAndBrand}.nonNulls;
    final title = Text(
      stock.nameFor(language) ?? strings.stockItem,
      style: theme.textTheme.titleMedium?.copyWith(height: 1.2),
    );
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
      reference: stock.photoUrl,
      size: 40,
      fallback: fallback,
    );
    final metadata = [
      for (final detail in details)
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
      if (volume != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: JahezColors.lavender,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Text(
                strings.cbmValue(workerNumber(context, volume)),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: JahezColors.muted,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
    ];
    final cartons = Semantics(
      label: strings.dispatchCartons(stock.cartons),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            quantity,
            textAlign: TextAlign.end,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: JahezColors.deep,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            strings.stockCartonUnit(stock.cartons),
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
                quantity.length > 5;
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
                    child: cartons,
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
                cartons,
              ],
            );
          },
        ),
      ),
    );
  }
}
