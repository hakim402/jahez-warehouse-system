import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.warehouseName,
    required this.onReceiving,
    required this.onSync,
    this.onDispatch,
  });

  final String warehouseName;
  final VoidCallback onReceiving;
  final VoidCallback onSync;
  final VoidCallback? onDispatch;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(warehouseName, style: textTheme.headlineMedium),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final sideBySide =
                box.maxWidth >= 330 &&
                MediaQuery.textScalerOf(context).scale(16) <= 22;
            final width = sideBySide ? (box.maxWidth - 12) / 2 : box.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: width,
                  child: _WorkflowCard(
                    icon: Icons.move_to_inbox_outlined,
                    title: strings.receiving,
                    subtitle: strings.ordersWaiting,
                    primary: true,
                    onTap: onReceiving,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _WorkflowCard(
                    icon: Icons.local_shipping_outlined,
                    title: strings.dispatch,
                    subtitle: onDispatch == null
                        ? strings.comingSoon
                        : strings.dispatchFromStock,
                    onTap: onDispatch,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
        Card(
          color: JahezColors.lavender,
          child: ListTile(
            leading: const Icon(Icons.sync),
            title: Text(strings.syncAndUploads, style: textTheme.titleMedium),
            subtitle: Text(strings.openReceiptSync),
            trailing: const Icon(Icons.chevron_right),
            onTap: onSync,
          ),
        ),
      ],
    );
  }
}

class _WorkflowCard extends StatelessWidget {
  const _WorkflowCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.primary = false,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleColor = primary ? Colors.white : JahezColors.ink;
    return Material(
      color: primary ? JahezColors.deep : JahezColors.lavender,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: primary ? JahezColors.deep : JahezColors.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                color: primary ? Colors.white : JahezColors.deep,
                size: 28,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(color: titleColor),
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: primary ? Colors.white : JahezColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
