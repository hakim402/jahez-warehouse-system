import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/delivery_choice_sheet.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x preserves delivery choices and dismissal',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 700));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final results = <bool?>[];
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(language),
              theme: workerTheme(Locale(language)),
              supportedLocales: WorkerStrings.supportedLocales,
              localizationsDelegates: WorkerStrings.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      results.add(
                        await showModalBottomSheet<bool>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          showDragHandle: true,
                          builder: (_) => const DeliveryChoiceSheet(),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          final s = WorkerStrings.of(tester.element(find.text('Open')));
          for (final (label, result) in [
            (s.deliveryRouteCustomer, true),
            (s.deliveryRouteSupplier, false),
          ]) {
            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();
            expect(find.text(s.deliveryChoiceTitle), findsOneWidget);
            await tester.ensureVisible(find.text(label));
            await tester.pumpAndSettle();
            await tester.tap(find.text(label));
            await tester.pumpAndSettle();
            expect(results.last, result);
            expect(tester.takeException(), isNull);
          }
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(CloseButton));
          await tester.pumpAndSettle();
          expect(results, [true, false, null]);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
