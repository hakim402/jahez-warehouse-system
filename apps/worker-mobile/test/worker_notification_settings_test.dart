import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/office_requests/worker_alerts.dart';
import 'package:worker_mobile/features/settings/worker_notification_settings.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

class _Alerts extends ChangeNotifier implements WorkerAlerts {
  @override
  bool sound = true;
  @override
  String permission = 'foreground';
  int prompts = 0, tests = 0, settings = 0;
  @override
  Future<void> refresh({bool ask = false}) async {
    if (ask) prompts++;
  }

  @override
  Future<void> setSound(bool value) async {
    sound = value;
    notifyListeners();
  }

  @override
  Future<void> testSound() async {
    tests++;
  }

  @override
  Future<void> systemSettings() async {
    settings++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language notification controls fit and retain sound preference',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final alerts = _Alerts();
        addTearDown(alerts.dispose);
        final locale = Locale(language);
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: workerTheme(locale),
            supportedLocales: WorkerStrings.supportedLocales,
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkerNotificationSettings(alerts: alerts),
              ),
            ),
          ),
        );
        final s = WorkerStrings.of(
          tester.element(find.byType(WorkerNotificationSettings)),
        );
        expect(find.text(s.alertForegroundOnly), findsOneWidget);
        await tester.tap(find.text(s.alertSettings));
        await tester.pumpAndSettle();
        expect(alerts.prompts, 1);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(alerts.sound, isFalse);
        await tester.tap(find.text(s.alertTest));
        expect(alerts.tests, 0);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.alertTest));
        expect(alerts.tests, 1);
        await tester.ensureVisible(find.text(s.alertSystemSettings));
        await tester.tap(find.text(s.alertSystemSettings));
        expect(alerts.settings, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
