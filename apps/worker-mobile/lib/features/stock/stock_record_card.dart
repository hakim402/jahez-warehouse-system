import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/carton_quantity_dialog.dart';
import '../../shared/widgets/product_thumbnail.dart';
import '../../shared/widgets/worker_workflow.dart';

class StockRecordCard extends StatelessWidget {
  const StockRecordCard({
    super.key,
    required this.title,
    required this.photoUrl,
    required this.metadata,
    required this.cartons,
    this.cbm,
    this.pieces,
    this.receipt,
    this.age,
  });

  final String title;
  final String? photoUrl;
  final Iterable<String> metadata;
  final int cartons;
  final num? cbm;
  final int? pieces;
  final String? receipt;
  final int? age;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final secondary = text.bodySmall?.copyWith(color: JahezColors.muted);
    final compact = receipt != null;
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;
    final thumbnailSize = compact ? 48.0 : 55.0;
    final badge = !compact
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: JahezColors.lavender,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Text(
                age == null
                    ? strings.stockAgeUnknown
                    : strings.stockAgeBadge(age!),
                style: text.labelSmall?.copyWith(
                  color: JahezColors.deep,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                ProductThumbnail(
                  reference: photoUrl,
                  size: thumbnailSize,
                  fallback: const WorkflowIcon(Icons.inventory_2_outlined),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        title,
                        style: text.titleMedium?.copyWith(height: 1.2),
                      ),
                      if (metadata.isNotEmpty)
                        Wrap(
                          spacing: 7,
                          runSpacing: 2,
                          children: [
                            for (final entry in metadata)
                              Text(entry, style: secondary),
                          ],
                        ),
                    ],
                  ),
                ),
                if (badge != null && !largeText && age != null) badge,
              ],
            ),
            if (receipt case final detail? when detail.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(detail, style: secondary),
            ],
            if (badge != null && (largeText || age == null)) ...[
              const SizedBox(height: 6),
              badge,
            ],
            const SizedBox(height: 9),
            const Divider(height: 1, color: JahezColors.border),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  label: strings.dispatchCartons(cartons),
                  excludeSemantics: true,
                  child: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        workerNumber(context, cartons),
                        style: text.titleMedium,
                      ),
                      Text(strings.stockCartonUnit(cartons), style: secondary),
                    ],
                  ),
                ),
                if (pieces case final value?)
                  Text(strings.piecesCount(value), style: text.bodySmall),
                if (cbm case final value?)
                  Text(
                    strings.cbmValue(workerNumber(context, value)),
                    style: text.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
