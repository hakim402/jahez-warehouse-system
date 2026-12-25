import 'package:flutter/material.dart';

import '../../../shared/widgets/product_thumbnail.dart';
import '../../../api/worker_order.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../shared/widgets/carton_quantity_dialog.dart';

class ReceivingOrderCard extends StatelessWidget {
  const ReceivingOrderCard({
    super.key,
    required this.order,
    required this.selected,
    required this.onTap,
    this.localStatus,
  });

  final WorkerOrder order;
  final bool selected;
  final VoidCallback onTap;
  final String? localStatus;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    final ready = order.status == ReceivingOrderStatus.ready;
    final subtitle = text.bodySmall?.copyWith(color: JahezColors.muted);
    final cartons = order.remainingCartons;

    final pending = order.lines.fold<int>(
      0,
      (s, l) => s + (l.pendingCartons ?? 0),
    );
    final approved = order.lines.fold<int>(
      0,
      (s, l) => s + (l.approvedCartons ?? 0),
    );
    return Material(
      color: selected ? JahezColors.lavender : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? JahezColors.deep : JahezColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        selected: selected,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              spacing: 10,
              children: [
                ProductThumbnail(
                  reference: order.lines.length == 1
                      ? order.lines.single.photoUrl
                      : null,
                  size: 52,
                  fallback: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/brand/queue-cartons-icon.png',
                      width: 52,
                      height: 52,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(order.supplierFor(locale), style: text.titleMedium),
                      Text(
                        [order.number, ?order.shippingMark].join(' · '),
                        style: subtitle,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: ready
                              ? const Color(0xffe5f5e9)
                              : const Color(0xfffff2da),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            ready ? strings.readyOrder : strings.partlyReceived,
                            style: text.labelMedium?.copyWith(
                              color: ready
                                  ? const Color(0xff166534)
                                  : const Color(0xff835000),
                            ),
                          ),
                        ),
                      ),
                      if (pending > 0)
                        Text(
                          '${strings.heldStock} · ${strings.dispatchCartons(pending)}',
                          style: subtitle,
                        ),
                      if (approved > 0)
                        Text(
                          '${strings.releasedStock} · ${strings.dispatchCartons(approved)}',
                          style: subtitle,
                        ),
                      if (localStatus case final status?)
                        Text(status, style: subtitle),
                      if (order.expectedCartons != cartons)
                        Text(
                          strings.expectedCartons(order.expectedCartons),
                          style: subtitle,
                        ),
                    ],
                  ),
                ),
                Container(width: 1, height: 64, color: JahezColors.border),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Semantics(
                      label: strings.remainingCartons(cartons),
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            workerNumber(context, cartons),
                            textAlign: TextAlign.end,
                            style: text.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: JahezColors.deep,
                            ),
                          ),
                          Text(
                            strings.receivingCartonsLeftLabel(cartons),
                            textAlign: TextAlign.end,
                            style: subtitle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
