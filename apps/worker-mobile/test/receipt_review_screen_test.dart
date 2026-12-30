import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_note_sheet.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/shared/widgets/carton_quantity_dialog.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x reviews details, cancels and saves notes without confirming',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final order = fixtureOrder();
          var draft = ReceiptDraft(
            'stable-draft',
            order,
            {'line-one': 3},
            workerNote: 'Original note',
            details: const {
              'line-one': ReceiptLineDetails(
                packs: [
                  ReceiptPack(
                    3,
                    2,
                    ReceiptObservation(
                      measurements: ReceiptMeasurements(
                        lengthCm: 20,
                        widthCm: 10,
                        heightCm: 10,
                        weightKg: 12.5,
                      ),
                    ),
                  ),
                ],
              ),
            },
          );
          var noteSaves = 0, confirmations = 0;
          final locale = Locale(language);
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
              home: ReceiptDraftScreen(
                embedded: false,
                order: order,
                draft: draft,
                confirmed: null,
                onSave: (_, _) async => draft,
                onSaveDetails: (_, _) async => draft,
                onSaveNote: (note) async {
                  noteSaves++;
                  return draft = ReceiptDraft(
                    draft.id,
                    order,
                    draft.cartons,
                    details: draft.details,
                    workerNote: note,
                  );
                },
                onConfirm: () async {
                  confirmations++;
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
          await tester.tap(find.widgetWithText(FilledButton, s.reviewReceipt));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(
            find.text(s.receivingMissingLabel),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.text(s.receivingMissingLabel), findsOneWidget);
          expect(find.text(s.reviewQuantitiesMatch), findsNothing);
          Future<void> show(Finder finder) async {
            await tester.scrollUntilVisible(
              finder,
              120,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
          }

          final item = find.byType(ExpansionTile).first;
          await show(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
          expect(
            find.text(
              s.weightValue(
                workerNumber(
                  tester.element(find.byType(ReceiptDraftScreen)),
                  12.5,
                ),
              ),
            ),
            findsOneWidget,
          );
          await show(find.text(s.deliveryNoteText));
          await tester.tap(find.text(s.deliveryNoteText));
          await tester.pumpAndSettle();
          expect(find.byType(ReceiptNoteSheet), findsOneWidget);
          await tester.enterText(find.byType(TextField), 'Discard this edit');
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(OutlinedButton, s.cancel));
          await tester.pumpAndSettle();
          expect(draft.workerNote, 'Original note');
          expect(noteSaves, 0);
          await show(find.text(s.deliveryNoteText));
          await tester.tap(find.text(s.deliveryNoteText));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), '  Updated note  ');
          await tester.pumpAndSettle();
          final save = find.widgetWithText(FilledButton, s.reviewSaveNote);
          expect(save.hitTestable(), findsOneWidget);
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(draft.workerNote, 'Updated note');
          expect(noteSaves, 1);
          expect(confirmations, 0);
          expect(draft.id, 'stable-draft');
          expect(draft.cartons['line-one'], 3);
          expect(
            draft.delivery.single.packs.single.actual.measurements.weightKg,
            12.5,
          );
          final confirm = find.widgetWithText(FilledButton, s.confirmReceipt);
          expect(confirm.hitTestable(), findsOneWidget);
          await tester.tap(confirm);
          await tester.pumpAndSettle();
          expect(confirmations, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
