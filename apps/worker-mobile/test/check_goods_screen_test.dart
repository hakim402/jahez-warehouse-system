import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_product_drawer.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language list restores arrived/absent products and opens zero-count details',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final json = fixtureOrder().toJson();
        json['lines'] = [
          ...json['lines'] as List,
          {
            'id': 'second',
            'remainingCartons': 2,
            'product': {'nameEn': 'Paper bags'},
          },
        ];
        final order = WorkerOrder.fromJson(json);
        final draft = ReceiptDraft('stable', order, {
          'line-one': 3,
          'second': 0,
        });
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            theme: workerTheme(Locale(language)),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: ReceiptDraftScreen(
              order: order,
              draft: draft,
              confirmed: null,
              embedded: false,
              onSave: (_, _) async => draft,
              onSaveDetails: (_, _) async => draft,
              onConfirm: () async => null,
              onDone: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(ReceiptDraftScreen)),
        );
        expect(find.widgetWithText(FilledButton, s.nextItem), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, s.reviewReceipt),
              )
              .onPressed,
          isNotNull,
        );
        await tester.scrollUntilVisible(find.text('Paper bags'), 120);
        await Scrollable.ensureVisible(
          tester.element(find.text('Paper bags')),
          alignment: .4,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Paper bags'));
        await tester.pumpAndSettle();
        expect(find.byType(ReceivingProductDrawer), findsOneWidget);
        expect(find.byType(TextFormField), findsWidgets);
        expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, s.receivingArrived),
              )
              .selected,
          isTrue,
        );
        await tester.tap(
          find.widgetWithText(
            OutlinedButton,
            MaterialLocalizations.of(
              tester.element(find.byType(ReceivingProductDrawer)),
            ).cancelButtonLabel,
          ),
        );
        await tester.pumpAndSettle();
        expect(draft.cartons['second'], 0);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
