import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/language_selector.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.warehouseName,
    required this.idleLimit,
    required this.locale,
    required this.onLocaleChanged,
    required this.onSignOut,
    required this.countDrafts,
  });

  final String warehouseName;
  final Duration idleLimit;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;
  final VoidCallback onSignOut;
  final Future<int> Function() countDrafts;

  Future<void> _confirmSignOut(BuildContext context) async {
    int? drafts;
    try {
      drafts = await countDrafts().timeout(const Duration(seconds: 3));
    } catch (_) {
      // Sign-out still runs the purge if the count cannot be read.
    }
    if (!context.mounted) return;
    final strings = WorkerStrings.of(context);
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.signOutTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(switch (drafts) {
                null => strings.discardDraftsUnknown,
                0 => strings.signOutMessage,
                final count => strings.discardDrafts(count),
              }),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(strings.signOut),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(strings.cancel),
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && confirmed == true) onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(strings.settings, style: textTheme.headlineMedium),
        const SizedBox(height: 24),
        Text(strings.language, style: textTheme.titleLarge),
        const SizedBox(height: 12),
        LanguageSelector(locale: locale, onChanged: onLocaleChanged),
        const SizedBox(height: 24),
        Text(strings.sharedDevice, style: textTheme.titleLarge),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: JahezColors.lavender,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: JahezColors.border,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          Icons.warehouse_outlined,
                          color: JahezColors.deep,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.settingsAssignedWarehouse,
                            style: textTheme.bodySmall,
                          ),
                          Text(warehouseName, style: textTheme.titleMedium),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    const Icon(
                      Icons.schedule_outlined,
                      color: JahezColors.muted,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        strings.settingsIdleSignOut(idleLimit.inMinutes),
                        style: textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: () => _confirmSignOut(context),
          icon: const Icon(Icons.logout),
          label: Text(strings.signOut),
        ),
      ],
    );
  }
}
