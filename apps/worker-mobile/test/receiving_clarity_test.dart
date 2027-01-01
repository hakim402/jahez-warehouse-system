import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_packing_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';
import 'fixtures/receiving_order.dart';

void main() {
  test(
    'unchecked and partially checked orders cannot confirm; zero and restart persist',
    () async {
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      var store = ReceivingStore(db);
      final json = fixtureOrder().toJson();
      json['lines'] = [
        ...json['lines'] as List,
        {
          'id': 'second',
          'remainingCartons': 2,
          'product': {'nameEn': 'Bags'},
        },
      ];
      final order = WorkerOrder.fromJson(json);
      Future<Object?> confirm() =>
          store.confirm('scope', 'owner', 'warehouse', order, () => true);
      await expectLater(confirm(), throwsStateError);
      await store.saveCartons(
        'scope',
        order,
        order.lines.first,
        3,
        () => true,
        ownerScope: 'owner',
      );
      await expectLater(confirm(), throwsStateError);
      await store.saveCartons(
        'scope',
        order,
        order.lines.last,
        0,
        () => true,
        ownerScope: 'owner',
      );
      store = ReceivingStore(db);
      final restored = (await store.read('scope')).drafts[order.id]!;
      expect(restored.cartons, {'line-one': 3, 'second': 0});
      final first = await confirm() as LocalReceipt;
      final again = await confirm() as LocalReceipt;
      expect(first.operationId, again.operationId);
      expect((first.payload['lines'] as List).length, 1);
    },
  );
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language explicit check and per-product review correction fit narrow text',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final order = fixtureOrder();
        ReceiptDraft? draft;
        int confirmed = 0;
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
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: ReceiptDraftScreen(
              order: order,
              draft: null,
              confirmed: null,
              embedded: false,
              onSave: (line, count) async =>
                  draft = ReceiptDraft('draft', order, {line.id: count}),
              onSaveDetails: (_, _) async => draft,
              onConfirm: () async {
                confirmed++;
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
        expect(find.text(s.receiveUnchecked), findsOneWidget);
        expect(draft, isNull);
        await tester.tap(
          find.widgetWithText(
            FilledButton,
            '${s.receiveAccept} · ${s.reviewReceipt}',
          ),
        );
        await tester.pumpAndSettle();
        expect(draft!.cartons['line-one'], 4);
        expect(confirmed, 0);
        await tester.scrollUntilVisible(
          find.widgetWithText(TextButton, s.receiveEditItem).first,
          120,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(TextButton, s.receiveEditItem).first,
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text(s.receiveAbsent), -100);
        await Scrollable.ensureVisible(
          tester.element(find.text(s.receiveAbsent)),
          alignment: .4,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.receiveAbsent));
        await tester.pumpAndSettle();
        expect(draft!.cartons['line-one'], 0);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '$language total-only packing avoids multiplication and preserves total',
      (tester) async {
        final order = fixtureOrder();
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: ReceiptPackingScreen(
              delivery: ReceiptDeliveryLine(
                order.lines.single,
                2,
                const ReceiptLineDetails(
                  packs: [
                    ReceiptPack(2, null, ReceiptObservation(), countedUnits: 7),
                  ],
                ),
              ),
              orderLabel: 'TEST',
              itemPhoto: const SizedBox(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('×'), findsNothing);
        expect(find.text('7'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
