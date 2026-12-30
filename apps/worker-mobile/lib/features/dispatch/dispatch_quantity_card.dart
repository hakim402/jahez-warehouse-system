import 'package:flutter/material.dart';

import '../../shared/widgets/product_thumbnail.dart';
import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../../shared/widgets/worker_workflow.dart';

class DispatchQuantityCard extends StatelessWidget {
  const DispatchQuantityCard({
    super.key,
    required this.stock,
    required this.cartons,
    required this.available,
    required this.onDecrease,
    required this.onEdit,
    required this.onIncrease,
  });

  final WorkerStock stock;
  final int cartons;
  final int available;
  final VoidCallback? onDecrease;
  final VoidCallback? onEdit;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final language = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: WorkflowPanel(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < 330 ||
                MediaQuery.textScalerOf(context).scale(14) > 18 ||
                workerNumber(context, cartons).length > 4;
            Widget stepper(
              IconData icon,
              String tooltip,
              VoidCallback? callback,
            ) => IconButton(
              onPressed: callback,
              tooltip: tooltip,
              style: IconButton.styleFrom(
                foregroundColor: JahezColors.deep,
                backgroundColor: JahezColors.lavender,
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: Icon(icon, size: 19),
            );
            final counter = Row(
              spacing: 8,
              children: [
                stepper(Icons.remove, strings.decreaseCartons, onDecrease),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      minimumSize: const Size(0, 44),
                      side: const BorderSide(color: JahezColors.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Semantics(
                      label: strings.editCartons,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          workerNumber(context, cartons),
                          style: text.titleMedium?.copyWith(
                            color: JahezColors.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                stepper(Icons.add, strings.increaseCartons, onIncrease),
              ],
            );
            final information = Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ProductThumbnail(
                  reference: stock.photoUrl,
                  size: 72,
                  fallback: const WorkflowIcon(Icons.inventory_2_outlined),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stock.nameFor(language) ?? strings.stockItem,
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (stock.supplierAndBrand case final details?)
                        Text(
                          details,
                          style: text.bodySmall?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                      Text(
                        strings.dispatchCartonsAvailable(available),
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: available > 0
                              ? WorkerTone.success.foreground
                              : JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                information,
                const Divider(height: 24, color: JahezColors.border),
                if (stacked) ...[
                  Text(strings.dispatchCartonsToShip, style: text.bodyMedium),
                  const SizedBox(height: 8),
                  counter,
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.dispatchCartonsToShip,
                          style: text.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(width: 168, child: counter),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
