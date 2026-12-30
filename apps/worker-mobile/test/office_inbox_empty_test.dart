import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/features/office_requests/office_inbox_empty.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('empty New inbox fits at 320 points in $language', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var showedAll = false;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: OfficeInboxEmpty(
                newOnly: true,
                onShowAll: () => showedAll = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final strings = WorkerStrings.of(
        tester.element(find.byType(OfficeInboxEmpty)),
      );
      expect(find.text(strings.workflowInboxCaughtUp), findsOneWidget);
      await tester.tap(find.text(strings.workflowInboxShowAll));
      expect(showedAll, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
