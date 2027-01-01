import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../shared/widgets/carton_quantity_dialog.dart';
import '../../../photos/receipt_photo_controller.dart';
import 'receipt_item_photo.dart';

class CheckGoodsProductCard extends StatelessWidget {
  const CheckGoodsProductCard({
    super.key,
    required this.line,
    required this.orderId,
    required this.progress,
    this.onNotDelivered,
    this.photos,
  });
  final WorkerOrderLine line;
  final String orderId;
  final String progress;
  final VoidCallback? onNotDelivered;
  final ReceiptPhotoController? photos;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final name = line.nameFor(Localizations.localeOf(context).languageCode);
    final model = line.modelNumber?.trim();
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name ?? s.stockProduct,
          style: text.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (model?.isNotEmpty == true) ...[
          const SizedBox(height: 4),
          Text(
            s.receivingModel(model!),
            style: text.bodySmall?.copyWith(
              fontSize: 12,
              color: JahezColors.muted,
            ),
          ),
        ],
      ],
    );
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Text(
          progress,
          style: text.labelSmall?.copyWith(
            fontSize: 11,
            color: JahezColors.deep,
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(16) > 24;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReceiptItemPhoto(
                line: line,
                orderId: orderId,
                photos: photos,
                size: 48,
                padding: EdgeInsets.zero,
                fallback: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/brand/queue-cartons-icon.png',
                    width: 48,
                    height: 48,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [label, const SizedBox(height: 6), badge],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: label),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Align(
                              alignment: AlignmentDirectional.topEnd,
                              child: badge,
                            ),
                          ),
                        ],
                      ),
              ),
              if (onNotDelivered != null)
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  onSelected: (_) => onNotDelivered!(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'absent',
                      child: Text(s.receiveAbsent),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

class CheckGoodsDetailRow extends StatelessWidget {
  const CheckGoodsDetailRow({
    super.key,
    required this.title,
    required this.icon,
    this.subtitle,
    this.onTap,
    this.warning = false,
    this.add = false,
  });
  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback? onTap;
  final bool warning;
  final bool add;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      minTileHeight: subtitle == null ? 54 : 62,
      horizontalTitleGap: 10,
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: warning ? const Color(0xfffff0e5) : JahezColors.lavender,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(
          icon,
          size: 20,
          color: warning ? const Color(0xff9c530e) : JahezColors.deep,
        ),
      ),
      title: Text(
        title,
        style: text.titleSmall?.copyWith(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: text.bodySmall?.copyWith(
                fontSize: 11,
                color: JahezColors.muted,
              ),
            ),
      trailing: Icon(
        add ? Icons.add : Icons.arrow_forward_ios_rounded,
        size: add ? 20 : 15,
        color: JahezColors.deep,
      ),
      onTap: onTap,
      enabled: onTap != null,
    );
  }
}

class CheckGoodsCounter extends StatelessWidget {
  const CheckGoodsCounter({
    super.key,
    required this.cartons,
    required this.due,
    required this.onDecrease,
    required this.onEdit,
    required this.onIncrease,
  });
  final int cartons;
  final int due;
  final VoidCallback? onDecrease;
  final VoidCallback? onEdit;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final difference = cartons - due;
    final stepStyle = IconButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: JahezColors.deep,
      minimumSize: const Size(46, 46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 5,
            children: [
              Text(
                s.checkCartonsArrived,
                style: text.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                s.checkCartonsDue(due),
                style: text.bodySmall?.copyWith(
                  fontSize: 12,
                  color: JahezColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            spacing: 10,
            children: [
              IconButton(
                tooltip: s.decreaseCartons,
                style: stepStyle,
                onPressed: onDecrease,
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: OutlinedButton(
                  onPressed: onEdit,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: JahezColors.deep,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Semantics(
                    label: s.editCartons,
                    child: Text(
                      workerNumber(context, cartons),
                      textAlign: TextAlign.center,
                      style: text.headlineMedium?.copyWith(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: JahezColors.deep,
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: s.increaseCartons,
                style: stepStyle,
                onPressed: onIncrease,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            difference == 0
                ? s.checkQuantityMatches
                : difference < 0
                ? s.fewerCartonCount(-difference)
                : s.checkExtraCartons(difference),
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(
              fontSize: 11,
              color: difference == 0
                  ? JahezColors.muted
                  : const Color(0xff9c530e),
            ),
          ),
        ],
      ),
    );
  }
}
