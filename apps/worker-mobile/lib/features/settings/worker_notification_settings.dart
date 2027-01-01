import 'package:flutter/material.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../office_requests/worker_alerts.dart';

class WorkerNotificationSettings extends StatelessWidget {
  const WorkerNotificationSettings({super.key, required this.alerts});
  final WorkerAlerts alerts;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: alerts,
    builder: (context, _) {
      final s = WorkerStrings.of(context);
      Future<void> run(Future<void> Function() action) async {
        try {
          await action();
        } catch (_) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(s.officeUnavailable)));
          }
        }
      }

      final status = switch (alerts.permission) {
        'allowed' => s.pushEnabled,
        'foreground' => s.alertForegroundOnly,
        'denied' => s.pushDenied,
        'pending' => s.pushPending,
        'signin' => s.pushSignIn,
        _ => s.pushEnable,
      };
      return WorkflowPanel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            ListTile(
              leading: const WorkflowIcon(Icons.notifications_outlined),
              title: Text(s.alertSettings),
              subtitle: Text(status),
              trailing: const Icon(
                Icons.chevron_right,
                color: JahezColors.deep,
              ),
              onTap: () => run(() => alerts.refresh(ask: true)),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            SwitchListTile.adaptive(
              title: Text(s.alertSound),
              value: alerts.sound,
              onChanged: (value) => run(() => alerts.setSound(value)),
            ),
            ListTile(
              leading: const Icon(Icons.volume_up_outlined),
              title: Text(s.alertTest),
              onTap: alerts.sound ? () => run(alerts.testSound) : null,
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: Text(s.alertSystemSettings),
              onTap: () => run(alerts.systemSettings),
            ),
          ],
        ),
      );
    },
  );
}
