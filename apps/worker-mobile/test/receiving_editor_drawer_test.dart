import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_editor_drawer.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_packing_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_measurements_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_problem_screen.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'fixtures/receiving_order.dart';

void main() {
  for (final lang in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 1.5]) {
      testWidgets(
        '$lang $scale receiving drawers cancel and save at narrow text',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final order = fixtureOrder();
          Object? result;
          late BuildContext host;
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(lang),
              theme: workerTheme(Locale(lang)),
              localizationsDelegates: WorkerStrings.localizationsDelegates,
              supportedLocales: WorkerStrings.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Builder(
                builder: (context) {
                  host = context;
                  return const Scaffold(body: Text('Host'));
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(host);
          Future<void> open(Widget child) async {
            result = 'waiting';
            openReceivingEditor<Object>(
              host,
              child,
              heightFactor: child is ReceiptPackingScreen ? .54 : .85,
            ).then((value) => result = value);
            await tester.pumpAndSettle();
            expect(find.byType(BottomSheet), findsOneWidget);
            expect(find.text(s.save), findsOneWidget);
          }

          final delivery = ReceiptDeliveryLine(
            order.lines.single,
            2,
            const ReceiptLineDetails(
              packs: [ReceiptPack(2, 5, ReceiptObservation())],
            ),
          );
          await open(
            ReceiptPackingScreen(
              drawer: true,
              delivery: delivery,
              orderLabel: 'TEST',
              itemPhoto: const SizedBox(),
            ),
          );
          await tester.enterText(find.byType(TextField).first, '3');
          tester.testTextInput.hide();
          await tester.tap(
            find.widgetWithText(
              OutlinedButton,
              MaterialLocalizations.of(host).cancelButtonLabel,
            ),
          );
          await tester.pumpAndSettle();
          expect(result, isNull);
          await open(
            ReceiptPackingScreen(
              drawer: true,
              delivery: delivery,
              orderLabel: 'TEST',
              itemPhoto: const SizedBox(),
            ),
          );
          expect(
            tester
                .widget<TextField>(find.byType(TextField).first)
                .controller!
                .text,
            '2',
          );
          await tester.tap(find.widgetWithText(FilledButton, s.save));
          await tester.pumpAndSettle();
          expect((result as List<ReceiptPack>).single.units, 10);
          await open(
            const ReceiptMeasurementsScreen(
              drawer: true,
              itemName: 'Boxes',
              cartons: 0,
              initial: ReceiptMeasurements(
                lengthCm: 20,
                widthCm: 10,
                heightCm: 10,
                weightKg: 3,
              ),
            ),
          );
          await tester.tap(find.widgetWithText(FilledButton, s.save));
          await tester.pumpAndSettle();
          expect((result as ReceiptMeasurements).weightKg, 3);
          await open(
            ReceiptProblemScreen(
              drawer: true,
              delivery: delivery,
              order: order,
            ),
          );
          final model = find.byType(TextFormField).first;
          await tester.scrollUntilVisible(
            model,
            100,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.enterText(model, 'BOX-2');
          tester.testTextInput.hide();
          await tester.tap(find.widgetWithText(FilledButton, s.save));
          await tester.pumpAndSettle();
          expect((result as ReceiptLineDetails).modelNo, 'BOX-2');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
