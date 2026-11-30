import 'package:flutter/material.dart';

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
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: JahezColors.muted,
    );
    final details = {stock.customerLabel, stock.supplierAndBrand}.nonNulls;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: JahezColors.lavender,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const SizedBox.square(
                dimension: 42,
                child: Icon(
                  Icons.inventory_2_outlined,
                  color: JahezColors.deep,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stock.nameFor(language) ?? strings.stockItem,
                    style: theme.textTheme.titleMedium,
                  ),
                  for (final detail in details) Text(detail, style: secondary),
                  if (volume != null)
                    Text(
                      strings.cbmValue(workerNumber(context, volume)),
                      style: secondary,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Semantics(
                  label: strings.dispatchCartons(stock.cartons),
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        workerNumber(context, stock.cartons),
                        textAlign: TextAlign.end,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: JahezColors.deep,
                        ),
                      ),
                      Text(
                        strings.stockCartonUnit(stock.cartons),
                        textAlign: TextAlign.end,
                        style: secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
