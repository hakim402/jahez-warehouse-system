import 'package:flutter/material.dart';
import '../../../api/worker_order.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../shared/widgets/product_thumbnail.dart';
import '../../../shared/widgets/worker_workflow.dart';

class ReceivingOrderCard extends StatelessWidget {
  const ReceivingOrderCard({
    super.key,
    required this.order,
    required this.selected,
    required this.onTap,
    this.localStatus,
    this.receivedCartons,
    this.statusTone = WorkerTone.accent,
  });
  final WorkerOrder order;
  final bool selected;
  final VoidCallback onTap;
  final String? localStatus;
  final int? receivedCartons;
  final WorkerTone statusTone;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    final first = order.lines.first;
    final mark = order.shippingMark?.trim();
    final label =
        localStatus ??
        (order.status == ReceivingOrderStatus.partlyReceived
            ? s.partlyReceived
            : s.receiveTasks);
    final count = receivedCartons ?? order.remainingCartons;
    final product = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ProductThumbnail(
          reference: first.photoUrl,
          size: 56,
          fallback: Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: JahezColors.lavender,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.inventory_2_outlined,
              color: JahezColors.deep,
              size: 28,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                first.nameFor(locale) ?? s.stockProduct,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                s.dispatchProductsCount(order.lines.length),
                style: text.bodySmall?.copyWith(color: JahezColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
    final quantity = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          workerNumber(context, count),
          style: text.headlineSmall?.copyWith(
            color: JahezColors.deep,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          receivedCartons == null
              ? s.receivingCartonsLeftLabel(count)
              : s.receivingQueueReceived,
          textAlign: TextAlign.end,
          style: text.bodySmall?.copyWith(color: JahezColors.muted),
        ),
      ],
    );
    return Material(
      color: selected ? JahezColors.lavender : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? JahezColors.deep : JahezColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8),
                        child: Text(
                          order.supplierFor(locale),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: WorkflowBadge(label, tone: statusTone),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (mark?.isNotEmpty == true)
                      WorkflowBadge('${s.receivingMark} $mark'),
                    Text(
                      order.number,
                      style: text.bodySmall?.copyWith(color: JahezColors.muted),
                    ),
                  ],
                ),
                const Divider(height: 20, color: JahezColors.border),
                LayoutBuilder(
                  builder: (context, box) {
                    final stack =
                        box.maxWidth < 265 ||
                        MediaQuery.textScalerOf(context).scale(14) > 21;
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: stack
                              ? Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    product,
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: quantity,
                                    ),
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: product),
                                    const SizedBox(width: 10),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 100,
                                      ),
                                      child: quantity,
                                    ),
                                  ],
                                ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.chevron_right,
                          color: JahezColors.muted,
                          size: 21,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
