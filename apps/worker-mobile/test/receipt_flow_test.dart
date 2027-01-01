import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final locale in ['en', 'ar', 'zh']) {
    testWidgets(
      '$locale edits multiple unexpected observations without changing ordered goods',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final order = fixtureOrder();
        var draft = ReceiptDraft(
          'stable-draft',
          order,
          {'line-one': 3},
          unexpected: const [
            UnexpectedReceiptItem(
              id: 'wrong',
              kind: 'wrong',
              name: 'Observed chargers',
              orderLineId: 'line-one',
              pack: ReceiptPack(2, 40, ReceiptObservation()),
            ),
            UnexpectedReceiptItem(
              id: 'extra',
              kind: 'additional',
              name: 'Additional adapters',
              pack: ReceiptPack(1, 20, ReceiptObservation()),
            ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Scaffold(
              body: ReceiptDraftScreen(
                order: order,
                draft: draft,
                confirmed: null,
                onSave: (_, _) async => draft,
                onSaveDetails: (_, _) async => draft,
                onConfirm: () async => null,
                onDone: () {},
                catalog: (_) async => throw StateError('offline'),
                onSaveUnexpected: (items) async => draft = ReceiptDraft(
                  draft.id,
                  order,
                  draft.cartons,
                  unexpected: items,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(ReceiptDraftScreen)),
        );
        Future<void> tapVisible(Finder finder) async {
          await Scrollable.ensureVisible(
            tester.element(finder),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await tapVisible(find.text(s.unexpectedProducts));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.text(s.unexpectedSeparateHelp), findsOneWidget);
        await tapVisible(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Observed chargers'),
          ),
        );
        await tapVisible(find.text(s.findKnownProduct));
        expect(find.text(s.catalogUnavailable), findsOneWidget);
        final observedName = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == s.observedProductName,
        );
        await tester.enterText(observedName, 'Recounted chargers');
        await tapVisible(
          find.widgetWithText(FilledButton, s.saveUnexpectedProduct),
        );
        expect(draft.unexpected.first.id, 'wrong');
        expect(draft.unexpected.first.name, 'Recounted chargers');
        expect(draft.cartons['line-one'], 3);
        await tapVisible(find.byTooltip(s.removeUnexpectedProduct).last);
        expect(draft.unexpected.length, 1);
        await tapVisible(find.byType(CloseButton).last);
        await tapVisible(find.widgetWithText(FilledButton, s.reviewReceipt));
        expect(find.text(s.orderedGoods), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Recounted chargers'),
          120,
          scrollable: find
              .descendant(
                of: find.byKey(const ValueKey('receiptReview')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text(s.unexpectedProducts), findsOneWidget);
        expect(find.text('Recounted chargers'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('corrects a partial receipt and saves its measured summary', (
    tester,
  ) async {
    final order = fixtureOrder();
    var draft = ReceiptDraft('fixed-reference', order, {});
    LocalReceipt? receipt;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: ReceiptDraftScreen(
            order: order,
            draft: null,
            confirmed: null,
            onSave: (line, cartons) async => draft = ReceiptDraft(
              draft.id,
              order,
              {line.id: cartons},
              details: draft.details,
            ),
            onSaveDetails: (line, details) async => draft = ReceiptDraft(
              draft.id,
              order,
              {
                ...draft.cartons,
                if (details.packs.isNotEmpty)
                  line.id: details.packs.fold<int>(
                    0,
                    (sum, p) => sum + p.cartons,
                  ),
              },
              details: {line.id: details},
            ),
            onConfirm: () async => receipt = LocalReceipt(order, {
              'clientOperationId': draft.id,
              'lines': draft.delivery.map((line) => line.toJson()).toList(),
            }),
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tapVisible(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tapVisible(find.text('Paper boxes'));
    final sheetScroll = find
        .descendant(
          of: find.byType(SingleChildScrollView).last,
          matching: find.byType(Scrollable),
        )
        .first;
    Future<void> fill(String label, String value) async {
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await tester.scrollUntilVisible(field, 100, scrollable: sheetScroll);
      await tester.enterText(field, value);
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
    }

    Future<void> setDamaged({bool apply = true}) async {
      final card = find.byKey(const ValueKey('receiving-condition-0'));
      await tester.scrollUntilVisible(card, 100, scrollable: sheetScroll);
      await tapVisible(card);
      await tapVisible(find.widgetWithText(ChoiceChip, 'Damaged'));
      if (apply) {
        await tester.enterText(
          find.byWidgetPredicate(
            (w) =>
                w is TextField && w.decoration?.labelText == 'Damage details',
          ),
          'Corner dent',
        );
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        await tapVisible(find.widgetWithText(FilledButton, 'Done'));
      } else {
        await tapVisible(find.byTooltip('Close').last);
      }
    }

    await fill('Cartons', '3');
    await fill('Length (cm)', '60');
    await fill('Width (cm)', '45');
    await fill('Height (cm)', '9');
    await fill('Total weight (kg)', '12,5');
    await setDamaged(apply: false);
    expect(find.text('Damaged'), findsNothing);
    await setDamaged();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(draft.cartons, isEmpty);
    await tapVisible(find.text('Paper boxes'));
    await fill('Cartons', '3');
    await fill('Length (cm)', '60');
    await fill('Width (cm)', '45');
    await fill('Height (cm)', '9');
    await fill('Total weight (kg)', '12,5');
    await setDamaged();
    await tapVisible(find.widgetWithText(FilledButton, 'Save product'));
    await tapVisible(find.widgetWithText(FilledButton, 'Review and confirm'));
    expect(find.text('Missing'), findsOneWidget);
    await tapVisible(find.byType(ExpansionTile).first);
    expect(find.text('Damaged goods'), findsWidgets);
    expect(find.text('12.5 kg'), findsOneWidget);
    await tapVisible(find.widgetWithText(FilledButton, 'Confirm receipt'));
    expect(find.text('Receipt saved on device'), findsOneWidget);
    expect(receipt?.delivery.single.cartons, 3);
    expect(receipt?.delivery.single.packs.single.actual.damaged, isTrue);
    expect(
      receipt?.delivery.single.packs.single.actual.observation,
      'Corner dent',
    );
    expect(
      receipt?.delivery.single.packs.single.actual.measurements.cbm(3),
      0.0729,
    );
    expect(tester.takeException(), isNull);
  });
}
