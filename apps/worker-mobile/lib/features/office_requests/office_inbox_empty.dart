import 'package:flutter/material.dart';

import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_empty_state.dart';

class OfficeInboxEmpty extends StatefulWidget {
  const OfficeInboxEmpty({
    super.key,
    required this.newOnly,
    required this.onShowAll,
  });

  final bool newOnly;
  final VoidCallback onShowAll;

  @override
  State<OfficeInboxEmpty> createState() => _OfficeInboxEmptyState();
}

class _OfficeInboxEmptyState extends State<OfficeInboxEmpty> {
  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    return WorkerEmptyState(
      title: widget.newOnly ? s.workflowInboxCaughtUp : s.officeNoRequests,
      message: widget.newOnly ? s.workflowInboxUnreadHelp : s.workflowInboxHelp,
      illustration: WorkerEmptyIllustration.inbox,
      completed: true,
      actionLabel: widget.newOnly ? s.workflowInboxShowAll : null,
      onAction: widget.newOnly ? widget.onShowAll : null,
    );
  }
}
