import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/unexpected_product_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x switches unexpected kinds, selects a replacement and preserves observations',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final json = fixtureOrder().toJson();
          json['lines'] = [
            ...(json['lines'] as List),
            {
              'id': 'second',
              'remainingCartons': 2,
              'product': {'nameEn': 'Second product', 'modelNo': 'P-02'},
            },
          ];
          final order = WorkerOrder.fromJson(json);
          final locale = Locale(language);
          UnexpectedReceiptItem? saved;
          const initial = UnexpectedReceiptItem(
            id: 'stable-item',
            kind: 'wrong',
            name: 'Observed product',
            orderLineId: 'line-one',
            pack: ReceiptPack(
              2,
              3,
              ReceiptObservation(
                damaged: true,
                modelNo: 'OB-01',
                observation: 'Inspect wrapping',
                measurements: ReceiptMeasurements(
                  lengthCm: 20,
                  widthCm: 10,
                  heightCm: 10,
                  weightKg: 4,
                ),
              ),
            ),
          );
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
                  body: TextButton(
                    onPressed: () async {
                      saved = await Navigator.push<UnexpectedReceiptItem>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => UnexpectedProductScreen(
                            order: order,
                            initial: initial,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(UnexpectedProductScreen)),
          );
          Future<void> show(Finder finder) async {
            await tester.scrollUntilVisible(
              finder,
              120,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
          }

          await show(find.text(s.additionalProduct));
          await tester.tap(find.text(s.additionalProduct));
          await tester.pumpAndSettle();
          expect(find.text(s.replacesOrderedProduct), findsNothing);
          await show(find.text(s.wrongProduct));
          await tester.tap(find.text(s.wrongProduct));
          await tester.pumpAndSettle();
          await show(find.text(s.replacesOrderedProduct));
          await tester.tap(find.text(s.replacesOrderedProduct));
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsOneWidget);
          await tester.ensureVisible(find.text('Second product'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Second product'));
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing);
          expect(find.text('Second product'), findsOneWidget);
          final name = find.byWidgetPredicate(
            (widget) =>
                widget is TextField &&
                widget.decoration?.hintText == s.observedProductName,
          );
          await show(name);
          await tester.enterText(name, 'Updated observation');
          await tester.pumpAndSettle();
          if (scale == 2) {
            await tester.drag(find.byType(ListView), const Offset(0, 1500));
            await tester.pumpAndSettle();
            await show(find.text(s.additionalProduct));
            await tester.tap(find.text(s.additionalProduct));
            await tester.pumpAndSettle();
          }
          final save = find.widgetWithText(
            FilledButton,
            s.saveUnexpectedProduct,
          );
          expect(save.hitTestable(), findsOneWidget);
          expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(saved!.id, initial.id);
          expect(saved!.kind, scale == 2 ? 'additional' : 'wrong');
          expect(saved!.orderLineId, scale == 2 ? isNull : 'second');
          expect(saved!.name, 'Updated observation');
          expect(saved!.pack.cartons, 2);
          expect(saved!.pack.units, 6);
          expect(saved!.pack.actual.damaged, isTrue);
          expect(saved!.pack.actual.modelNo, 'OB-01');
          expect(saved!.pack.actual.observation, 'Inspect wrapping');
          expect(saved!.pack.actual.measurements.weightKg, 4);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
