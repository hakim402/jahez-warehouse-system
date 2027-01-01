import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_product_drawer.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_item_photo.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'fixtures/receiving_order.dart';

void main() {
  for (final lang in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 1.5]) {
      testWidgets(
        '$lang $scale three-product list supports out-of-order save, cancel and review',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final json = fixtureOrder().toJson();
          json['lines'] = [
            ...json['lines'] as List,
            {
              'id': 'fan',
              'remainingCartons': 4,
              'product': {'nameEn': 'Standing fan'},
            },
            {
              'id': 'chair',
              'remainingCartons': 2,
              'product': {'nameEn': 'Dining chair'},
            },
          ];
          final order = WorkerOrder.fromJson(json);
          var draft = ReceiptDraft('stable', order, {});
          int saves = 0, confirms = 0;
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
              home: ReceiptDraftScreen(
                order: order,
                draft: draft,
                confirmed: null,
                embedded: false,
                onSave: (_, _) async => draft,
                onSaveDetails: (line, details) async {
                  saves++;
                  return draft = ReceiptDraft(
                    draft.id,
                    order,
                    {
                      ...draft.cartons,
                      line.id: details.packs.fold<int>(
                        0,
                        (sum, p) => sum + p.cartons,
                      ),
                    },
                    details: {...draft.details, line.id: details},
                    workerNote: draft.workerNote,
                  );
                },
                onConfirm: () async {
                  confirms++;
                  return null;
                },
                onDone: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(ReceiptDraftScreen)),
          );
          final mainScroll = find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first;
          Future<void> open(String name) async {
            tester.state<ScrollableState>(mainScroll).position.jumpTo(0);
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text(name),
              130,
              scrollable: mainScroll,
            );
            await Scrollable.ensureVisible(
              tester.element(find.text(name)),
              alignment: .4,
            );
            await tester.pumpAndSettle();
            expect(
              find.byWidgetPredicate(
                (w) => w is ReceiptItemPhoto && w.line.nameFor('en') == name,
              ),
              findsOneWidget,
            );
            await tester.tap(find.text(name));
            await tester.pumpAndSettle();
            expect(find.byType(ReceivingProductDrawer), findsOneWidget);
          }

          final review = find.widgetWithText(FilledButton, s.reviewReceipt);
          expect(tester.widget<FilledButton>(review).onPressed, isNull);
          await open('Standing fan');
          await tester.enterText(find.byType(TextFormField).first, '2');
          tester.testTextInput.hide();
          await tester.tap(find.byIcon(Icons.close));
          await tester.pumpAndSettle();
          expect(saves, 0);
          expect(draft.cartons, isEmpty);
          await open('Standing fan');
          await tester.enterText(find.byType(TextFormField).first, '1.2');
          tester.testTextInput.hide();
          await tester.tap(
            find.widgetWithText(FilledButton, s.receivingSaveProduct),
          );
          await tester.pumpAndSettle();
          expect(saves, 0);
          expect(find.text(s.workerInvalidValue), findsWidgets);
          await tester.enterText(find.byType(TextFormField).first, '2');
          tester.testTextInput.hide();
          await tester.tap(
            find.widgetWithText(FilledButton, s.receivingSaveProduct),
          );
          await tester.pumpAndSettle();
          expect(saves, 1);
          expect(draft.cartons, {'fan': 2});
          expect(find.byType(ReceivingProductDrawer), findsNothing);
          expect(tester.widget<FilledButton>(review).onPressed, isNull);
          await open('Dining chair');
          final arrivedHeight = tester
              .getSize(find.byKey(const ValueKey('receiving-product-sheet')))
              .height;
          await tester.tap(
            find.widgetWithText(ChoiceChip, s.receivingNotArrived),
          );
          await tester.pumpAndSettle();
          expect(find.text(s.receivingNoQuantity), findsOneWidget);
          expect(find.byType(TextFormField), findsNothing);
          if (scale == 1.0) {
            expect(
              tester
                  .getSize(
                    find.byKey(const ValueKey('receiving-product-sheet')),
                  )
                  .height,
              lessThan(arrivedHeight),
            );
          }
          await tester.tap(
            find.widgetWithText(FilledButton, s.receivingSaveStatus),
          );
          await tester.pumpAndSettle();
          expect(draft.cartons['chair'], 0);
          expect(saves, 2);
          await open('Paper boxes');
          await tester.enterText(find.byType(TextFormField).first, '3');
          tester.testTextInput.hide();
          await tester.tap(
            find.widgetWithText(FilledButton, s.receivingSaveProduct),
          );
          await tester.pumpAndSettle();
          expect(draft.cartons, {'fan': 2, 'chair': 0, 'line-one': 3});
          expect(tester.widget<FilledButton>(review).onPressed, isNotNull);
          expect(confirms, 0);
          await tester.tap(review);
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(FilledButton, s.confirmReceipt),
            findsOneWidget,
          );
          expect(confirms, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
