import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_packing_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

WorkerOrder packingOrder() {
  final json = fixtureOrder().toJson();
  final line = (json['lines'] as List).single as Map<String, Object?>;
  line.addAll({
    'cartons': 10,
    'remainingCartons': 10,
    'qtyPerCarton': 40,
    'orderedUnits': 400,
    'remainingUnits': 400,
  });
  return WorkerOrder.fromJson(json);
}

void main() {
  test(
    'restores split pack observations and submits the identical operation after restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('worker-split');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('worker.db'));
      var store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      final order = packingOrder(), line = order.lines.single;
      final draft = await store.saveDetails(
        'scope',
        'worker',
        order,
        line,
        const ReceiptLineDetails(
          packs: [
            ReceiptPack(
              8,
              20,
              ReceiptObservation(
                modelNo: 'CB-04',
                measurements: ReceiptMeasurements(
                  lengthCm: 50,
                  widthCm: 40,
                  heightCm: 20,
                  weightKg: 22,
                ),
              ),
            ),
            ReceiptPack(
              8,
              30,
              ReceiptObservation(damaged: true, observation: 'Damaged rim'),
            ),
          ],
        ),
        () => true,
      );
      await store.saveNote(
        'scope',
        'worker',
        order,
        'Inspect packing',
        () => true,
      );
      await store.close();
      store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      final restored = (await store.read('scope')).drafts[order.id]!;
      expect(restored.workerNote, 'Inspect packing');
      expect(restored.delivery.single.cartons, 16);
      expect(restored.order.lines.single.expectedWidth, isNull);
      final receipt = (await store.confirm(
        'scope',
        'worker',
        'warehouse',
        order,
        () => true,
      ))!;
      expect(receipt.operationId, draft!.id);
      final exact = jsonEncode(receipt.payload);
      expect(receipt.payload['workerNote'], 'Inspect packing');
      final rows = (receipt.payload['lines'] as List)
          .cast<Map<String, Object?>>();
      expect(rows.map((r) => r['totalUnits']), [160, 240]);
      expect(rows.map((r) => r['orderLineId']), [line.id, line.id]);
      expect(rows.first['weightKg'], 22);
      expect(rows.last.containsKey('weightKg'), isFalse);
      expect(rows.last['condition'], 'damaged');
      expect(rows.last['observation'], 'Damaged rim');
      await store.close();
      store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      addTearDown(store.close);
      expect(await store.pendingReceipts('other-worker'), isEmpty);
      expect(
        jsonEncode((await store.pendingReceipts('worker')).single.payload),
        exact,
      );
      final replay = (await store.confirm(
        'scope',
        'worker',
        'warehouse',
        order,
        () => true,
      ))!;
      expect(jsonEncode(replay.payload), exact);
      final ack = ReceiptAcknowledgment.fromJson({
        'id': 'receipt',
        'warehouseId': 'warehouse',
        'receiptNo': 'GR-017',
        'orderId': order.id,
        'orderStatus': 'partly_received',
        'stockState': 'held',
        'lines': [
          {...rows.last, 'id': 'b'},
          {...rows.first, 'id': 'a', 'cbm': 0.32},
        ],
        'findings': [],
        'stockMovements': [],
      });
      await store.acceptReceipt(
        'scope',
        'worker',
        replay.operationId,
        ack,
        () => true,
      );
      await store.acceptReceipt(
        'scope',
        'worker',
        replay.operationId,
        ack,
        () => true,
      );
      final archived = (await store.receiptHistory('worker')).single;
      expect(archived.acknowledgment!.stockState, 'held');
      expect(archived.delivery.single.cartons, 16);
      expect(archived.delivery.single.packs.last.serverCbm, 0.32);
      expect(receiptEvidenceLineId(ack, line.id), 'a');
      expect(receiptEvidenceLineId(ack, line.id, damage: true), 'b');
    },
  );

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      'edits 16 × 25, split and total-only packing on a narrow phone ($language)',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final order = packingOrder();
        final locale = Locale(language);
        List<ReceiptPack>? saved;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: workerTheme(locale),
            supportedLocales: WorkerStrings.supportedLocales,
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.push<List<ReceiptPack>>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ReceiptPackingScreen(
                          delivery: ReceiptDraft(
                            'draft',
                            order,
                            {},
                          ).delivery.single,
                          orderLabel: order.number,
                          itemPhoto: const SizedBox.shrink(),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(ReceiptPackingScreen)),
            s = WorkerStrings.of(context);
        expect(
          Directionality.of(context),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), '16');
        await tester.enterText(fields.at(1), '25');
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(s.piecesMatch(400)),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(s.piecesMatch(400)), findsOneWidget);
        expect(find.textContaining(s.extraCartonCount(6)), findsOneWidget);
        expect(find.textContaining(s.fewerPackPieces(15)), findsOneWidget);
        await tester.ensureVisible(find.text(s.addPack));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.addPack));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, s.savePacking),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(fields.at(0), '8');
        await tester.enterText(fields.at(1), '20');
        await tester.enterText(fields.at(2), '8');
        final menu = find.byType(PopupMenuButton<bool>).last;
        await Scrollable.ensureVisible(tester.element(menu), alignment: 0.45);
        await tester.pumpAndSettle();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.countOnly));
        await tester.pumpAndSettle();
        await tester.enterText(fields.at(3), '240');
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.savePacking));
        await tester.pumpAndSettle();
        expect(saved!.map((p) => p.units), [160, 240]);
        expect(saved!.last.toJson().containsKey('unitsPerCarton'), isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
