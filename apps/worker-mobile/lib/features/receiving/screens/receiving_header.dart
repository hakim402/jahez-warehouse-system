import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';

class ReceivingAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ReceivingAppBar({
    super.key,
    required this.step,
    this.centerTitle = false,
    this.action,
    this.backgroundColor = Colors.white,
  });

  final int step;
  final Widget? action;
  final bool centerTitle;
  final Color backgroundColor;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    backgroundColor: backgroundColor,
    scrolledUnderElevation: 0,
    centerTitle: centerTitle,
    foregroundColor: JahezColors.deep,
    titleSpacing: 0,
    title: ReceivingStep(step: step),
    actions: [if (action != null) action!],
  );
}

class ReceivingStep extends StatelessWidget {
  const ReceivingStep({super.key, required this.step});

  final int step;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: JahezColors.lavender,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text(
        WorkerStrings.of(context).receivingStage(step),
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(color: JahezColors.deep),
      ),
    ),
  );
}

class ReceivingHeading extends StatelessWidget {
  const ReceivingHeading({
    super.key,
    required this.title,
    required this.detail,
  });

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(title, style: text.headlineMedium),
        Text(detail, style: text.bodyLarge?.copyWith(color: JahezColors.muted)),
      ],
    );
  }
}
