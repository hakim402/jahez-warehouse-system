import 'package:flutter/material.dart';

import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';

class OfficeDetailLink extends StatelessWidget {
  const OfficeDetailLink({
    super.key,
    this.onClosed,
    required this.icon,
    required this.title,
    required this.body,
    this.editable = false,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final Widget body;
  final bool editable;
  final bool compact;
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: compact ? EdgeInsets.zero : null,
    leading: compact ? null : WorkflowIcon(icon),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: () async {
      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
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
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Text(
                            title,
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
                      child: body,
                    ),
                  ),
                  if (editable)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(WorkerStrings.of(context).done),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      onClosed?.call();
    },
  );
}
