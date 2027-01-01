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
      '$language review shows unexpected goods and explicit counts and returns safely',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final json = fixtureOrder().toJson();
        json['lines'] = [
          {
            'id': 'ordered',
            'cartons': 10,
            'remainingCartons': 10,
            'product': {'nameEn': 'Ordered boxes'},
          },
          {
            'id': 'over',
            'cartons': 0,
            'remainingCartons': 0,
            'product': {'nameEn': 'Extra cartons'},
          },
        ];
        final order = WorkerOrder.fromJson(json);
        final draft = ReceiptDraft(
          'review-draft',
          order,
          {'ordered': 0, 'over': 2},
          unexpected: const [
            UnexpectedReceiptItem(
              id: 'unplanned',
              kind: 'additional',
              name: 'Unplanned lamps',
              pack: ReceiptPack(
                3,
                4,
                ReceiptObservation(observation: 'Separate arrival'),
              ),
            ),
          ],
        );
        var confirms = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            theme: workerTheme(Locale(language)),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: ReceiptDraftScreen(
              order: order,
              draft: draft,
              confirmed: null,
              embedded: false,
              onSave: (_, _) async => draft,
              onSaveDetails: (_, _) async => draft,
              onSaveUnexpected: (_) async => draft,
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
        Future<void> review() async {
          await tester.tap(find.widgetWithText(FilledButton, s.reviewReceipt));
          await tester.pumpAndSettle();
        }

        await review();
        expect(find.text(s.receivingStage(3)), findsNothing);
        expect(find.text(s.editItems), findsNothing);
        final scroll = find
            .descendant(
              of: find.byKey(const ValueKey('receiptReview')),
              matching: find.byType(Scrollable),
            )
            .first;
        Future<void> show(Finder target) async {
          tester.state<ScrollableState>(scroll).position.jumpTo(0);
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(target, 140, scrollable: scroll);
          await Scrollable.ensureVisible(tester.element(target), alignment: .3);
          await tester.pumpAndSettle();
        }

        await show(find.text('Ordered boxes'));
        expect(find.text(s.receivingNotArrived), findsOneWidget);
        expect(find.text(s.receivingOfficeCartons(10)), findsOneWidget);
        await show(find.text('Extra cartons'));
        expect(find.text(s.receivingReceivedCartons(2)), findsOneWidget);
        expect(find.text(s.receivingOfficeCartons(0)), findsOneWidget);
        expect(find.text(s.receivingCartonProgress(2, 0)), findsNothing);
        await show(find.text('Unplanned lamps'));
        expect(find.text(s.receivingReceivedCartons(3)), findsOneWidget);
        await tester.tap(find.text('Unplanned lamps'));
        await tester.pumpAndSettle();
        await show(find.text('Separate arrival'));
        expect(find.text('Separate arrival'), findsOneWidget);
        expect(confirms, 0);
        // System Back returns to products without leaving the receiving route.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('receiptReview')), findsNothing);
        expect(find.byType(ReceiptDraftScreen), findsOneWidget);
        await review();
        final scrollAgain = find
            .descendant(
              of: find.byKey(const ValueKey('receiptReview')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Ordered boxes'),
          120,
          scrollable: scrollAgain,
        );
        final card = find.ancestor(
          of: find.text('Ordered boxes'),
          matching: find.byType(ExpansionTile),
        );
        final edit = find.descendant(
          of: card,
          matching: find.byTooltip(s.receiveEditItem),
        );
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();
        await tester.tap(edit);
        await tester.pumpAndSettle();
        expect(find.byType(ReceivingProductDrawer), findsOneWidget);
        await tester.tap(
          find
              .byTooltip(
                MaterialLocalizations.of(
                  tester.element(find.byType(ReceivingProductDrawer)),
                ).closeButtonTooltip,
              )
              .last,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('receiptReview')), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('receiptReview')), findsNothing);
        expect(confirms, 0);
        expect(draft.unexpected.single.pack.cartons, 3);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
