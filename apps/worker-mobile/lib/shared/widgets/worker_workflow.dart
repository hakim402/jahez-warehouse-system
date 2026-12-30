import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import 'worker_empty_state.dart';

export 'worker_empty_state.dart' show WorkerEmptyIllustration;
export 'worker_empty_scroll_view.dart';

const workerWorkflowBackground = Color(0xfffaf9fd);
const workerWorkflowPadding = EdgeInsets.fromLTRB(20, 6, 20, 20);

enum WorkerTone { neutral, accent, success, attention }

extension WorkerToneColors on WorkerTone {
  Color get foreground => switch (this) {
    WorkerTone.neutral => JahezColors.muted,
    WorkerTone.accent => JahezColors.deep,
    WorkerTone.success => const Color(0xff176048),
    WorkerTone.attention => const Color(0xff79440b),
  };

  Color get background => switch (this) {
    WorkerTone.neutral => const Color(0xfff1eef5),
    WorkerTone.accent => JahezColors.lavender,
    WorkerTone.success => const Color(0xffe6f5ed),
    WorkerTone.attention => const Color(0xfffff1df),
  };
}

class WorkflowPanel extends StatelessWidget {
  const WorkflowPanel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: const BorderSide(color: JahezColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class WorkflowIcon extends StatelessWidget {
  const WorkflowIcon(
    this.icon, {
    super.key,
    this.tone = WorkerTone.accent,
    this.big = false,
  });

  final IconData icon;
  final WorkerTone tone;
  final bool big;

  @override
  Widget build(BuildContext context) => Container(
    width: big ? 54 : 34,
    height: big ? 54 : 34,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: tone.background,
      borderRadius: BorderRadius.circular(big ? 16 : 10),
    ),
    child: Icon(icon, size: big ? 25 : 19, color: tone.foreground),
  );
}

class WorkflowBadge extends StatelessWidget {
  const WorkflowBadge(this.label, {super.key, this.tone = WorkerTone.accent});

  final String label;
  final WorkerTone tone;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tone.background,
      borderRadius: BorderRadius.circular(40),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: tone.foreground,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class WorkflowHero extends StatelessWidget {
  const WorkflowHero({
    super.key,
    required this.title,
    required this.illustration,
    this.subtitle,
    this.illustrationSize = const Size(80, 72),
  });

  final String title;
  final String illustration;
  final String? subtitle;
  final Size illustrationSize;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return WorkflowPanel(
      color: JahezColors.lavender,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final label = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subtitle case final value? when value.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  value,
                  style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
              ],
            ],
          );
          final art = Image.asset(
            illustration,
            width: illustrationSize.width,
            height: illustrationSize.height,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          );
          if (constraints.maxWidth < 290 ||
              MediaQuery.textScalerOf(context).scale(24) > 36) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 8),
                Align(alignment: AlignmentDirectional.centerEnd, child: art),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 8),
              art,
            ],
          );
        },
      ),
    );
  }
}

class WorkflowHeading extends StatelessWidget {
  const WorkflowHeading(this.title, {super.key, this.subtitle, this.art});

  final String title;
  final String? subtitle;
  final String? art;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: text.headlineMedium?.copyWith(
                      fontSize: 32,
                      height: 1.12,
                    ),
                  ),
                ),
                if (subtitle case final value? when value.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                  ),
                ],
              ],
            ),
          ),
          if (art case final asset?) ...[
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: Image.asset(
                'assets/brand/$asset.png',
                width: 64,
                height: 58,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class WorkflowSection extends StatelessWidget {
  const WorkflowSection(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Row(
      spacing: 8,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontSize: 18),
            ),
          ),
        ),
        if (trailing case final widget?) Flexible(child: widget),
      ],
    ),
  );
}

class WorkflowEmpty extends StatelessWidget {
  const WorkflowEmpty({
    super.key,
    required this.title,
    required this.message,
    required this.illustration,
    this.actionLabel,
    this.onAction,
    this.completed = false,
  });

  final String title;
  final String message;
  final WorkerEmptyIllustration illustration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool completed;

  @override
  Widget build(BuildContext context) => WorkerEmptyState(
    title: title,
    message: message,
    illustration: illustration,
    actionLabel: actionLabel,
    onAction: onAction,
    completed: completed,
  );
}

class WorkflowNotice extends StatelessWidget {
  const WorkflowNotice({
    super.key,
    required this.title,
    required this.icon,
    required this.tone,
    this.message,
    this.metadata,
  });

  final String title;
  final IconData icon;
  final WorkerTone tone;
  final String? message;
  final String? metadata;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return WorkflowPanel(
      color: tone.background,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(icon, color: tone.foreground, size: 21),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: text.titleSmall?.copyWith(
                    color: tone.foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (metadata case final value? when value.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: text.bodySmall?.copyWith(color: JahezColors.muted),
                  ),
                ],
                if (message case final value? when value.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(value, style: text.bodyMedium),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WorkflowFooter extends StatelessWidget {
  const WorkflowFooter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: JahezColors.border)),
    ),
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 9, 20, 9),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class WorkflowBrandBar extends StatelessWidget {
  const WorkflowBrandBar({super.key, required this.name, this.action});

  final String name;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 49,
    child: Row(
      spacing: 6,
      children: [
        Image.asset(
          'assets/brand/jahez-icon-brand.png',
          width: 31,
          height: 29,
          excludeFromSemantics: true,
        ),
        Expanded(
          child: Text(name, style: Theme.of(context).textTheme.titleSmall),
        ),
        ?action,
      ],
    ),
  );
}
