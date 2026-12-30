import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_measurements_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_problem_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language at ${scale}x validates measurements and preserves problem observations',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final order = fixtureOrder();
          final locale = Locale(language);
          ReceiptMeasurements? measurements;
          ReceiptLineDetails? problem;
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: workerTheme(locale),
              localizationsDelegates: WorkerStrings.localizationsDelegates,
              supportedLocales: WorkerStrings.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Column(
                    children: [
                      TextButton(
                        onPressed: () async {
                          measurements =
                              await Navigator.push<ReceiptMeasurements>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ReceiptMeasurementsScreen(
                                    itemName: order.lines.single.nameFor(
                                      language,
                                    )!,
                                    cartons: 4,
                                    initial: const ReceiptMeasurements(),
                                    orderLine: order.lines.single,
                                  ),
                                ),
                              );
                        },
                        child: const Text('Measure'),
                      ),
                      TextButton(
                        onPressed: () async {
                          problem = await Navigator.push<ReceiptLineDetails>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ReceiptProblemScreen(
                                order: order,
                                delivery: ReceiptDraft(
                                  'draft',
                                  order,
                                  {'line-one': 4},
                                  details: {
                                    'line-one': ReceiptLineDetails(
                                      measurements:
                                          measurements ??
                                          const ReceiptMeasurements(),
                                    ),
                                  },
                                ).delivery.single,
                              ),
                            ),
                          );
                        },
                        child: const Text('Problem'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Measure'));
          await tester.pumpAndSettle();
          var s = WorkerStrings.of(
            tester.element(find.byType(ReceiptMeasurementsScreen)),
          );
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), '60');
          await tester.tap(
            find.widgetWithText(FilledButton, s.saveMeasurements),
          );
          await tester.pumpAndSettle();
          expect(find.text(s.completeDimensions), findsOneWidget);
          expect(measurements, isNull);
          await tester.enterText(fields.at(1), '40');
          await tester.enterText(fields.at(2), '20');
          await tester.enterText(fields.at(3), '12,5');
          await tester.pumpAndSettle();
          final saveMeasurements = find.widgetWithText(
            FilledButton,
            s.saveMeasurements,
          );
          expect(saveMeasurements.hitTestable(), findsOneWidget);
          await tester.tap(saveMeasurements);
          await tester.pumpAndSettle();
          expect(measurements!.cbm(4), closeTo(.192, .000001));
          expect(measurements!.weightKg, 12.5);
          await tester.tap(find.text('Problem'));
          await tester.pumpAndSettle();
          s = WorkerStrings.of(
            tester.element(find.byType(ReceiptProblemScreen)),
          );
          await tester.scrollUntilVisible(
            find.byType(SwitchListTile),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged!(
            true,
          );
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField).at(0), 'CB-04');
          await tester.enterText(
            find.byType(TextFormField).at(1),
            '  Crushed corner  ',
          );
          await tester.pumpAndSettle();
          final saveProblem = find.widgetWithText(FilledButton, s.saveProblem);
          expect(saveProblem.hitTestable(), findsOneWidget);
          await tester.tap(saveProblem);
          await tester.pumpAndSettle();
          expect(problem!.damaged, isTrue);
          expect(problem!.modelNo, 'CB-04');
          expect(problem!.observation, 'Crushed corner');
          expect(problem!.measurements.weightKg, 12.5);
          expect(problem!.measurements.cbm(4), closeTo(.192, .000001));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
