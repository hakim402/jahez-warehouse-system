import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';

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
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: JahezColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth < 330 ||
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              final availability = Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: available > 0
                      ? const Color(0xffe6f6e8)
                      : JahezColors.lavender,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  strings.dispatchAvailable(available),
                  style: text.bodySmall?.copyWith(
                    color: available > 0
                        ? const Color(0xff17692e)
                        : JahezColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
              final counter = Row(
                spacing: 6,
                children: [
                  IconButton.filledTonal(
                    tooltip: strings.decreaseCartons,
                    onPressed: onDecrease,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: JahezColors.deep,
                      minimumSize: const Size(48, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.remove),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onEdit,
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        minimumSize: const Size(0, 52),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Semantics(
                        label: strings.editCartons,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            workerNumber(context, cartons),
                            style: text.headlineMedium?.copyWith(
                              color: JahezColors.deep,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: strings.increaseCartons,
                    onPressed: onIncrease,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.add),
                  ),
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Image.asset(
                        'assets/brand/queue-cartons-icon.png',
                        width: 48,
                        height: 56,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stock.nameFor(language) ?? strings.stockItem,
                              style: text.titleMedium,
                            ),
                            if (stock.supplierAndBrand case final details?) ...[
                              const SizedBox(height: 2),
                              Text(
                                details,
                                style: text.bodySmall?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                            ],
                            if (compact) ...[
                              const SizedBox(height: 6),
                              availability,
                            ],
                          ],
                        ),
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: availability,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: JahezColors.lavender,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: compact
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                strings.dispatchCartonsToShip,
                                style: text.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              counter,
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: Text(
                                  strings.dispatchCartonsToShip,
                                  style: text.bodySmall,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(width: 194, child: counter),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
