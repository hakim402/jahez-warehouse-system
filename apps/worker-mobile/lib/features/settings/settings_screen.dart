import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../office_requests/worker_alerts.dart';
import 'worker_notification_settings.dart';
import '../../app/session/quick_pin_screen.dart';
import '../../app/session/session_controller.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/language_selector.dart';
import '../../shared/widgets/worker_help_sheet.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.warehouseName,
    required this.idleLimit,
    required this.locale,
    required this.onLocaleChanged,
    required this.onSignOut,
    required this.countDrafts,
    this.session,
    this.lastChecked,
    this.connected,
    this.alerts,
  });

  final String warehouseName;
  final Duration idleLimit;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;
  final VoidCallback onSignOut;
  final Future<int> Function() countDrafts;
  final SessionController? session;
  final Future<DateTime?> Function()? lastChecked;
  final bool? connected;
  final WorkerAlerts? alerts;

  Future<void> _confirmSignOut(BuildContext context) async {
    int? drafts;
    try {
      drafts = await countDrafts().timeout(const Duration(seconds: 3));
    } catch (_) {
      // Sign-out still runs the purge if the count cannot be read.
    }
    if (!context.mounted) return;
    final confirmed = await confirmWorkerSignOut(context, drafts: drafts);
    if (context.mounted && confirmed == true) onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        _WarehouseCard(name: warehouseName),
        if (alerts case final value?) ...[
          const SizedBox(height: 22),
          WorkerNotificationSettings(alerts: value),
        ],
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: Text(strings.language, style: textTheme.titleLarge),
        ),
        const SizedBox(height: 12),
        LanguageSelector(locale: locale, onChanged: onLocaleChanged),
        const SizedBox(height: 22),
        Semantics(
          header: true,
          child: Text(strings.sharedDevice, style: textTheme.titleLarge),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: JahezColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: JahezColors.lavender,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset(
                  'assets/brand/settings-protection.png',
                  excludeFromSemantics: true,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.settingsAutomaticSignOut,
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      idleLimit == const Duration(days: 7)
                          ? strings.settingsWeeklySignOut
                          : strings.settingsIdleSignOut(idleLimit.inMinutes),
                      style: textTheme.bodyMedium?.copyWith(
                        color: JahezColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (session case final controller?) ...[
          const SizedBox(height: 12),
          QuickPinSettings(session: controller),
        ],
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ExcludeSemantics(
              child: Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: JahezColors.muted,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                strings.sharedDeviceHelp,
                style: textTheme.bodySmall?.copyWith(color: JahezColors.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.help_outline),
            title: Text(strings.workerAboutHelp),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openWorkerHelp(
              context,
              warehouse: warehouseName,
              lastChecked: lastChecked,
              connected: connected,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => _confirmSignOut(context),
          icon: const Icon(Icons.logout_rounded, size: 22),
          label: Text(strings.signOut),
        ),
      ],
    );
  }
}

Future<bool?> confirmWorkerSignOut(BuildContext context, {int? drafts}) =>
    showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => _SignOutConfirmation(drafts: drafts),
    );

class _WarehouseCard extends StatelessWidget {
  const _WarehouseCard({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          WorkerStrings.of(context).settingsAssignedWarehouse,
          style: theme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(name, style: theme.bodyMedium?.copyWith(color: JahezColors.muted)),
      ],
    );
    final illustration = Image.asset(
      'assets/brand/settings-warehouse.png',
      width: 80,
      height: 72,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: JahezColors.lavender,
        border: Border.all(color: JahezColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 290 ||
              MediaQuery.textScalerOf(context).scale(24) > 36) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: illustration,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 8),
              illustration,
            ],
          );
        },
      ),
    );
  }
}

class _SignOutConfirmation extends StatelessWidget {
  const _SignOutConfirmation({required this.drafts});

  final int? drafts;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: JahezColors.lavender,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Image.asset(
                    'assets/brand/settings-sign-out.png',
                    excludeFromSemantics: true,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          strings.signOutTitle,
                          style: textTheme.titleLarge?.copyWith(fontSize: 20),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.signOutMessage,
                        style: textTheme.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (drafts != 0) ...[
              const SizedBox(height: 18),
              Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xfffff3e9),
                    border: Border.all(color: const Color(0xffffd2ae)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const ExcludeSemantics(
                            child: Icon(
                              Icons.description_outlined,
                              color: Color(0xffb96512),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              drafts == null
                                  ? strings.discardDraftsUnknown
                                  : strings.settingsDraftsDeleted(drafts!),
                              style: textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      if (drafts != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          strings.settingsDraftsOnDevice,
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.signOut),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: JahezColors.border),
              ),
              child: Text(strings.cancel),
            ),
          ],
        ),
      ),
    );
  }
}
