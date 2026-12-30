import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';

/// Presents the existing customer and purchase-order routes without starting one
/// until the worker selects it. Null means the sheet was dismissed.
class DeliveryChoiceSheet extends StatelessWidget {
  const DeliveryChoiceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.deliveryChoiceTitle,
                      style: text.titleLarge?.copyWith(fontSize: 23),
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
              Text(
                s.deliveryChoiceQuestion,
                style: text.bodyMedium?.copyWith(
                  fontSize: 13,
                  color: JahezColors.muted,
                ),
              ),
              const SizedBox(height: 14),
              for (final route in [
                (
                  true,
                  s.deliveryRouteCustomer,
                  s.deliveryRouteCustomerHelp,
                  'home-customer-delivery',
                ),
                (
                  false,
                  s.deliveryRouteSupplier,
                  s.deliveryRouteSupplierHelp,
                  'home-delivery-note',
                ),
              ]) ...[
                Material(
                  color: route.$1 ? JahezColors.lavender : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: JahezColors.border),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.pop(context, route.$1),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Image.asset(
                            'assets/brand/${route.$4}.png',
                            width: 58,
                            height: 62,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  route.$2,
                                  style: text.titleSmall?.copyWith(
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  route.$3,
                                  style: text.bodySmall?.copyWith(
                                    fontSize: 12,
                                    color: JahezColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.chevron_right,
                            color: JahezColors.deep,
                            size: 21,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 4),
              Text(
                s.deliveryChoiceContinue,
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(
                  fontSize: 12,
                  color: JahezColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
