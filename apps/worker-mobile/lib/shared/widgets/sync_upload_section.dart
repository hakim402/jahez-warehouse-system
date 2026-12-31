import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';

class SyncUploadSection extends StatelessWidget {
  const SyncUploadSection({
    super.key,
    required this.title,
    required this.children,
    this.action,
  });

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: JahezColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, color: JahezColors.border),
                child,
              ],
            ],
          ),
        ),
        if (action case final button?) ...[const SizedBox(height: 16), button],
      ],
    ),
  );
}

class SyncUploadRow extends StatelessWidget {
  const SyncUploadRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.warning = false,
    this.peachIcon = false,
    this.onTap,
    this.leading,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final bool warning;
  final bool peachIcon;
  final VoidCallback? onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = warning ? const Color(0xffa64700) : JahezColors.deep;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth < 300 ||
                MediaQuery.textScalerOf(context).scale(14) > 18;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: leading == null ? 46 : 64,
                  height: leading == null ? 50 : 64,
                  decoration: BoxDecoration(
                    color: warning || peachIcon
                        ? const Color(0xffffeddf)
                        : JahezColors.lavender,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: leading ?? Icon(icon, color: color, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: text.bodyMedium?.copyWith(
                          color: warning ? color : JahezColors.muted,
                        ),
                      ),
                      if (stacked) ...[const SizedBox(height: 8), trailing],
                    ],
                  ),
                ),
                if (!stacked) ...[const SizedBox(width: 8), trailing],
              ],
            );
          },
        ),
      ),
    );
  }
}
