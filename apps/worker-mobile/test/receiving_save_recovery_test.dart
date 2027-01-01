import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_product_drawer.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'fixtures/receiving_order.dart';

void main() {
  testWidgets('pending save survives swipe dismissal and commits only once', (
    tester,
  ) async {
    final order = fixtureOrder();
    final pending = Completer<ReceiptDraft?>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: workerTheme(const Locale('en')),
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: ReceiptDraftScreen(
          order: order,
          draft: ReceiptDraft('stable', order, {}),
          confirmed: null,
          embedded: false,
          onSave: (_, _) async => null,
          onSaveDetails: (_, _) {
            calls++;
            return pending.future;
          },
          onConfirm: () async => null,
          onDone: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paper boxes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '2');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save product'));
    await tester.pump();
    expect(calls, 1);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save product'),
          )
          .onPressed,
      isNull,
    );
    final top = tester.getTopLeft(find.byType(BottomSheet));
    await tester.dragFrom(top + const Offset(100, 12), const Offset(0, 700));
    await tester.pump(const Duration(seconds: 1));
    final remainedOpen = find
        .byType(ReceivingProductDrawer)
        .evaluate()
        .isNotEmpty;
    pending.complete(ReceiptDraft('stable', order, {'line-one': 2}));
    await tester.pumpAndSettle();
    expect(
      remainedOpen,
      isTrue,
      reason: 'A save-in-flight must not look cancelled by a sheet swipe.',
    );
    expect(calls, 1);
    expect(find.byType(ReceivingProductDrawer), findsNothing);
    expect(find.text('Arrived'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'failed product save retains entered data and retry persists it',
    (tester) async {
      final order = fixtureOrder();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: workerTheme(const Locale('en')),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: ReceiptDraftScreen(
            order: order,
            draft: ReceiptDraft('stable', order, {}),
            confirmed: null,
            embedded: false,
            onSave: (_, _) async => null,
            onSaveDetails: (_, details) async {
              calls++;
              return calls == 1
                  ? null
                  : ReceiptDraft(
                      'stable',
                      order,
                      {'line-one': 2},
                      details: {'line-one': details},
                    );
            },
            onConfirm: () async => null,
            onDone: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paper boxes'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '2');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save product'));
      await tester.pumpAndSettle();
      expect(find.byType(ReceivingProductDrawer), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        '2',
      );
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceivingProductDrawer)),
      );
      expect(find.text(s.draftStorageError), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Save product'));
      await tester.pumpAndSettle();
      expect(find.byType(ReceivingProductDrawer), findsNothing);
      expect(calls, 2);
      expect(find.text('Arrived'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
