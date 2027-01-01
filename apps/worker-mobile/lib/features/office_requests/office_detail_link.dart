import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';

class OfficeDetailLink extends StatelessWidget {
  const OfficeDetailLink({
    super.key,
    this.onClosed,
    this.onOpen,
    this.onSave,
    this.subtitle,
    required this.icon,
    required this.title,
    required this.body,
    this.editable = false,
    this.compact = false,
  });

  final String? subtitle;
  final IconData icon;
  final String title;
  final Widget body;
  final bool editable;
  final bool compact;
  final VoidCallback? onClosed;
  final VoidCallback? onOpen;
  final Future<bool> Function()? onSave;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: compact ? EdgeInsets.zero : null,
    leading: compact ? null : WorkflowIcon(icon),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () async {
      onOpen?.call();
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: subtitle == null ? null : workerWorkflowBackground,
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: ColoredBox(
            color: subtitle == null ? Colors.white : workerWorkflowBackground,
            child: SafeArea(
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
                      padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                      child: Row(
                        spacing: 10,
                        children: [
                          if (subtitle != null) WorkflowIcon(icon, big: true),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  title,
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                if (subtitle case final value?) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    value,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(color: JahezColors.muted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            style: subtitle == null
                                ? null
                                : IconButton.styleFrom(
                                    backgroundColor: JahezColors.lavender,
                                    foregroundColor: JahezColors.muted,
                                  ),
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
                        child: body,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: onSave == null
                          ? FilledButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(WorkerStrings.of(context).done),
                            )
                          : Row(
                              spacing: 12,
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: Text(
                                      MaterialLocalizations.of(
                                        context,
                                      ).cancelButtonLabel,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: FilledButton(
                                    onPressed: !editable
                                        ? null
                                        : () async {
                                            FocusScope.of(context).unfocus();
                                            if (await onSave!() &&
                                                context.mounted) {
                                              Navigator.pop(context);
                                            }
                                          },
                                    child: Text(WorkerStrings.of(context).save),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      onClosed?.call();
    },
  );
}
