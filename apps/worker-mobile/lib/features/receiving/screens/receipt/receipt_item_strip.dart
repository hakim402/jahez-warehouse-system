import '../../../../l10n/generated/worker_strings.dart';
import 'package:flutter/material.dart';

import '../../../../app/worker_theme.dart';
import '../../../../shared/widgets/worker_workflow.dart';

class ReceiptItemStrip extends StatelessWidget {
  const ReceiptItemStrip({
    super.key,
    required this.itemName,
    required this.cartonCount,
    this.itemPhoto,
    this.model,
    this.child,
  });
  final String itemName;
  final String cartonCount;
  final Widget? itemPhoto;
  final String? model;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(itemName, style: text.titleMedium?.copyWith(fontSize: 16)),
        if (model case final value? when value.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            value,
            style: text.bodySmall?.copyWith(
              fontSize: 12,
              color: JahezColors.muted,
            ),
          ),
        ],
      ],
    );
    final badge = WorkflowBadge(cartonCount);
    return WorkflowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final stacked =
                  box.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(16) > 24;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 66,
                    height: 56,
                    child: Stack(
                      alignment: AlignmentDirectional.topStart,
                      children: [
                        Image.asset(
                          'assets/brand/queue-cartons-icon.png',
                          width: 56,
                          height: 56,
                          excludeFromSemantics: true,
                        ),
                        ?itemPhoto,
                      ],
                    ),
                  ),
                  Expanded(
                    child: stacked
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [label, const SizedBox(height: 6), badge],
                          )
                        : Row(
                            children: [
                              Expanded(child: label),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: badge,
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
          if (child case final value?) ...[const Divider(height: 22), value],
        ],
      ),
    );
  }
}

class ReceiptDetailFooter extends StatelessWidget {
  const ReceiptDetailFooter({
    super.key,
    this.drawer = false,
    required this.label,
    required this.onSave,
    this.summary,
    this.error,
  });
  final bool drawer;
  final String label;
  final VoidCallback? onSave;
  final Widget? summary;
  final Widget? error;

  @override
  Widget build(BuildContext context) => WorkflowFooter(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary case final value?) ...[value, const SizedBox(height: 10)],
        if (error case final value?) ...[value, const SizedBox(height: 6)],
        if (drawer)
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: onSave,
                  child: Text(WorkerStrings.of(context).save),
                ),
              ),
            ],
          )
        else
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: onSave,
            child: Row(
              children: [
                Expanded(child: Text(label, textAlign: TextAlign.center)),
                const SizedBox(width: 8),
                const Icon(Icons.check_rounded, size: 20),
              ],
            ),
          ),
      ],
    ),
  );
}
