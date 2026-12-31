import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/customer_delivery_detail_sheet.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x optional drawers save, cancel and retain counted cartons',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final original = <String, Object?>{
            'description': 'Fixture goods',
            'cartons': 4,
            'brand': 'Original',
            'receiptLineId': 'stable-line',
          };
          bool? result;
          var packing = false;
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
                      final copy = Map<String, Object?>.of(original);
                      result = await showModalBottomSheet<bool>(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        showDragHandle: true,
                        builder: (_) => CustomerDeliveryDetailSheet(
                          values: copy,
                          packing: packing,
                          measurementSummary: 'Unknown',
                        ),
                      );
                      if (result == true) {
                        original.clear();
                        original.addAll(copy);
                      }
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          final s = WorkerStrings.of(tester.element(find.text('Open')));
          Future<void> open() async {
            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();
          }

          Future<void> field(String key, String value) async {
            final target = find.byKey(ValueKey('delivery-detail-$key'));
            await tester.ensureVisible(target);
            await tester.pumpAndSettle();
            await tester.enterText(target, value);
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pumpAndSettle();
          }

          await open();
          await field('brand', 'Discarded');
          await tester.tap(
            find.text(
              MaterialLocalizations.of(
                tester.element(find.byType(CustomerDeliveryDetailSheet)),
              ).cancelButtonLabel,
            ),
          );
          await tester.pumpAndSettle();
          expect(original['brand'], 'Original');
          expect(result, isNull);
          await open();
          await field('modelNo', 'M-20');
          await field('brand', 'Saved brand');
          await field('material', 'Metal');
          await field('shippingMark', 'MARK-01');
          await field('observation', 'Saved note');
          tester.view.viewInsets = const FakeViewPadding(bottom: 250);
          await tester.pumpAndSettle();
          expect(
            find
                .widgetWithText(FilledButton, s.detailSaveDetails)
                .hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
          expect(
            find
                .widgetWithText(FilledButton, s.detailSaveDetails)
                .hitTestable(),
            findsOneWidget,
          );
          await tester.tap(
            find.widgetWithText(FilledButton, s.detailSaveDetails),
          );
          await tester.pumpAndSettle();
          expect(original['brand'], 'Saved brand');
          expect(original['observation'], 'Saved note');
          packing = true;
          await open();
          await field('unitsPerCarton', '2');
          expect(find.text(s.detailPackingTotal(4, 2, 8)), findsOneWidget);
          final carrier = find.text(s.detailCarrierTitle);
          await tester.ensureVisible(carrier);
          await tester.tap(carrier);
          await tester.pumpAndSettle();
          await field('declaredCartons', '5');
          await field('carrierLabel', 'LABEL-01');
          await tester.tap(
            find.widgetWithText(FilledButton, s.detailSavePacking),
          );
          await tester.pumpAndSettle();
          expect(original['unitsPerCarton'], 2);
          expect(original['declaredCartons'], 5);
          expect(original['carrierLabel'], 'LABEL-01');
          expect(original['cartons'], 4);
          expect(original['receiptLineId'], 'stable-line');
          expect(original.containsKey('cbmValue'), isFalse);
          expect(original.containsKey('weightValue'), isFalse);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
