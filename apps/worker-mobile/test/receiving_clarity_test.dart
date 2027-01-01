import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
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
