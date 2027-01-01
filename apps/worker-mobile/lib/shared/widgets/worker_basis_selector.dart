import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import 'worker_workflow.dart';

class WorkerBasisSelector extends StatelessWidget {
  const WorkerBasisSelector({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String>? onChanged;

  static IconData _icon(String key) => switch (key) {
    'all' => Icons.filter_list,
    'receipts' => Icons.receipt_long_outlined,
    'replies' => Icons.reply_outlined,
    'photos' => Icons.photo_outlined,
    'notes' => Icons.description_outlined,
    'row_total' => Icons.view_list_outlined,
    'per_carton' => Icons.inventory_2_outlined,
    'per_carton_dimensions' => Icons.straighten,
    _ => Icons.help_outline,
  };

  Future<void> _choose(BuildContext context) async {
    final choice = await choose(
      context,
      label: label,
      value: value,
      options: options,
    );
    if (choice != null && context.mounted) onChanged?.call(choice);
  }

  static Future<String?> choose(
    BuildContext context, {
    required String label,
    required String value,
    required Map<String, String> options,
  }) async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: workerWorkflowBackground,
      builder: (context) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
                child: Row(
                  spacing: 10,
                  children: [
                    WorkflowIcon(_icon(value)),
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    spacing: 8,
                    children: [
                      for (final option in options.entries)
                        Semantics(
                          selected: option.key == value,
                          child: Material(
                            color: option.key == value
                                ? JahezColors.lavender
                                : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(
                                color: option.key == value
                                    ? JahezColors.deep
                                    : JahezColors.border,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.pop(context, option.key),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  spacing: 12,
                                  children: [
                                    WorkflowIcon(_icon(option.key)),
                                    Expanded(
                                      child: Text(
                                        option.value,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                              fontWeight: option.key == value
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                    Icon(
                                      option.key == value
                                          ? Icons.check_circle
                                          : Icons.circle_outlined,
                                      size: 22,
                                      color: option.key == value
                                          ? JahezColors.deep
                                          : JahezColors.border,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return choice;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: JahezColors.muted),
      ),
      const SizedBox(height: 6),
      Material(
        color: onChanged == null ? JahezColors.lavender : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: JahezColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onChanged == null ? null : () => _choose(context),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              spacing: 10,
              children: [
                WorkflowIcon(_icon(value)),
                Expanded(
                  child: Text(
                    options[value] ?? options.values.first,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: JahezColors.deep,
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
