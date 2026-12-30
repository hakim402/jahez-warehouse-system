import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/product_thumbnail.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';

class UnexpectedGoodsNotice extends StatelessWidget {
  const UnexpectedGoodsNotice({super.key, this.illustrated = false});
  final bool illustrated;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    return WorkflowPanel(
      color: const Color(0xfffff0e5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (illustrated)
            Image.asset(
              'assets/brand/receiving-unexpected.png',
              width: 52,
              height: 52,
              excludeFromSemantics: true,
            )
          else
            const Icon(Icons.info_outline, size: 20, color: Color(0xff975322)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.unexpectedKeepSeparate,
                  style: text.titleSmall?.copyWith(fontSize: 14),
                ),
                const SizedBox(height: 4),
                Text(
                  s.unexpectedSeparateHelp,
                  style: text.bodySmall?.copyWith(
                    fontSize: 12,
                    color: JahezColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class UnexpectedKindSelector extends StatelessWidget {
  const UnexpectedKindSelector({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final String value;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (kind, label) in [
              ('wrong', s.wrongProduct),
              ('additional', s.additionalProduct),
            ])
              Expanded(
                child: Semantics(
                  selected: value == kind,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: value == kind
                          ? JahezColors.deep
                          : Colors.transparent,
                      foregroundColor: value == kind
                          ? Colors.white
                          : JahezColors.muted,
                      minimumSize: const Size(0, 46),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: onChanged == null
                        ? null
                        : () => onChanged!(kind),
                    child: Text(label, textAlign: TextAlign.center),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class UnexpectedGoodsSheet extends StatelessWidget {
  const UnexpectedGoodsSheet({
    super.key,
    required this.items,
    required this.order,
    required this.busy,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    this.photos,
  });
  final List<UnexpectedReceiptItem> items;
  final WorkerOrder order;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<UnexpectedReceiptItem> onEdit, onRemove;
  final ReceiptPhotoController? photos;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.unexpectedProducts,
                      style: text.titleLarge?.copyWith(fontSize: 21),
                    ),
                  ),
                  const CloseButton(),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const UnexpectedGoodsNotice(illustrated: true),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.unexpectedAddedProducts,
                            style: text.titleMedium?.copyWith(fontSize: 16),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Text(
                              s.dispatchProductsCount(items.length),
                              textAlign: TextAlign.end,
                              style: text.bodySmall?.copyWith(
                                color: JahezColors.muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          s.unexpectedNoneAdded,
                          textAlign: TextAlign.center,
                          style: text.bodySmall?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                      ),
                    for (final item in items) ...[
                      WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              onTap: busy ? null : () => onEdit(item),
                              borderRadius: BorderRadius.circular(10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ProductThumbnail(
                                    reference:
                                        item.product['photoUrl'] as String?,
                                    size: 48,
                                    catalog: true,
                                    fallback: Image.asset(
                                      'assets/brand/queue-carton.png',
                                      width: 48,
                                      height: 48,
                                      excludeFromSemantics: true,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: text.titleMedium?.copyWith(
                                            fontSize: 16,
                                          ),
                                        ),
                                        if (item
                                            .pack
                                            .actual
                                            .modelNo
                                            .isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            s.receivingModel(
                                              item.pack.actual.modelNo,
                                            ),
                                            style: text.bodySmall?.copyWith(
                                              color: JahezColors.muted,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        WorkflowBadge(
                                          item.kind == 'wrong'
                                              ? s.wrongProduct
                                              : s.additionalProduct,
                                        ),
                                        if (item.kind == 'wrong') ...[
                                          const SizedBox(height: 5),
                                          for (final line in order.lines.where(
                                            (line) =>
                                                line.id == item.orderLineId,
                                          ))
                                            Text(
                                              s.unexpectedReplaces(
                                                line.nameFor(locale) ??
                                                    s.stockProduct,
                                              ),
                                              style: text.bodySmall?.copyWith(
                                                color: JahezColors.muted,
                                              ),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Divider(height: 20),
                            Text(
                              '${s.dispatchCartons(item.pack.cartons)} · ${s.piecesCount(item.pack.units ?? 0)}',
                              style: text.bodySmall,
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Wrap(
                                spacing: 8,
                                children: [
                                  TextButton.icon(
                                    onPressed: busy ? null : () => onEdit(item),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: Text(s.unexpectedEdit),
                                  ),
                                  Tooltip(
                                    message: s.removeUnexpectedProduct,
                                    child: TextButton.icon(
                                      onPressed: busy
                                          ? null
                                          : () => onRemove(item),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xffb43640,
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                      ),
                                      label: Text(s.unexpectedRemove),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (photos case final controller?)
                              ReceiptPhotoEvidence(
                                key: ValueKey(item.id),
                                controller: controller,
                                order: order,
                                orderLineId: item.id,
                                kinds: const [
                                  ReceiptPhotoKind.piece,
                                  ReceiptPhotoKind.line,
                                ],
                                compact: true,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: FilledButton.icon(
                onPressed: busy ? null : onAdd,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.add, size: 20),
                label: Text(
                  s.addUnexpectedProduct,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
