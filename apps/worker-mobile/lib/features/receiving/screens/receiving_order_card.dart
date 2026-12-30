import 'package:flutter/material.dart';

import '../../../api/worker_order.dart';
import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../shared/widgets/product_thumbnail.dart';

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
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    final ready = order.status == ReceivingOrderStatus.ready;
    final small = text.bodySmall?.copyWith(
      fontSize: 12,
      color: JahezColors.muted,
    );
    final first = order.lines.first;
    final name = first.nameFor(locale)?.trim();
    final model = first.modelNumber?.trim();
    final mark = order.shippingMark?.trim();
    final pending = order.lines.fold<int>(
      0,
      (sum, line) => sum + (line.pendingCartons ?? 0),
    );
    final approved = order.lines.fold<int>(
      0,
      (sum, line) => sum + (line.approvedCartons ?? 0),
    );
    final received = order.expectedCartons - order.remainingCartons;
    final product = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ProductThumbnail(
          reference: order.lines.length == 1 ? first.photoUrl : null,
          size: 60,
          fallback: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              'assets/brand/queue-cartons-icon.png',
              width: 60,
              height: 60,
              excludeFromSemantics: true,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name?.isNotEmpty == true ? name! : s.stockProduct,
                style: text.titleMedium?.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (model?.isNotEmpty == true) ...[
                const SizedBox(height: 5),
                Text(s.receivingModel(model!), style: small),
              ],
              if (order.lines.length > 1) ...[
                const SizedBox(height: 5),
                Text(
                  s.receivingMoreProducts(order.lines.length - 1),
                  style: small,
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final quantity = Semantics(
      label: s.remainingCartons(order.remainingCartons),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 100),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              workerNumber(context, order.remainingCartons),
              textAlign: TextAlign.end,
              style: text.headlineMedium?.copyWith(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: JahezColors.deep,
              ),
            ),
            Text(
              s.receivingCartonsLeftLabel(order.remainingCartons),
              textAlign: TextAlign.end,
              style: small,
            ),
          ],
        ),
      ),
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
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Text(
                          order.number,
                          style: small?.copyWith(fontSize: 11),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: ready
                                ? const Color(0xffe5f5e9)
                                : const Color(0xfffff2da),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            child: Text(
                              ready ? s.readyOrder : s.partlyReceived,
                              style: text.labelMedium?.copyWith(
                                fontSize: 11,
                                color: ready
                                    ? const Color(0xff166534)
                                    : const Color(0xff835000),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth < 290 ||
                            MediaQuery.textScalerOf(context).scale(17) > 25.5) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              product,
                              const SizedBox(height: 8),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: quantity,
                              ),
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: product),
                            const SizedBox(width: 12),
                            quantity,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        Wrap(
                          spacing: 5,
                          children: [
                            Text(s.receivingSupplier, style: small),
                            Text(
                              order.supplierFor(locale),
                              style: text.bodySmall?.copyWith(fontSize: 12),
                            ),
                          ],
                        ),
                        if (mark?.isNotEmpty == true)
                          Wrap(
                            spacing: 5,
                            children: [
                              Text(s.receivingMark, style: small),
                              Text(
                                mark!,
                                style: text.bodySmall?.copyWith(fontSize: 12),
                              ),
                            ],
                          ),
                      ],
                    ),
                    for (final label in [
                      if (pending > 0)
                        '${s.heldStock} · ${s.dispatchCartons(pending)}',
                      if (approved > 0)
                        '${s.releasedStock} · ${s.dispatchCartons(approved)}',
                      ?localStatus,
                      if (received > 0)
                        s.receivingProgress(received, order.expectedCartons),
                      if (received < 0)
                        s.expectedCartons(order.expectedCartons),
                    ]) ...[
                      const SizedBox(height: 8),
                      Text(label, style: small),
                    ],
                  ],
                ),
              ),
              const Divider(height: 1, thickness: 1, color: JahezColors.border),
              _ReceivingCardFooter(onTap: onTap),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReceivingCardFooter extends StatelessWidget {
  const _ReceivingCardFooter({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final label = Text(
      s.receivingOpenReceipt,
      style: text.bodySmall?.copyWith(fontSize: 12, color: JahezColors.muted),
    );
    final action = TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsetsDirectional.only(start: 8),
        textStyle: text.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(s.receivingReceiveGoods)),
          const SizedBox(width: 6),
          const Icon(Icons.arrow_forward_ios_rounded, size: 14),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
      child: MediaQuery.textScalerOf(context).scale(13) > 19.5
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, action],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: label),
                const SizedBox(width: 8),
                Flexible(child: action),
              ],
            ),
    );
  }
}
