import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  test(
    'unexpected drafts survive restart, prune evidence and freeze submissions',
    () async {
      final dir = await Directory.systemTemp.createTemp('jahez-unexpected');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('worker.sqlite'));
      final order = fixtureOrder();
      var db = WorkerDatabase(NativeDatabase(file));
      var store = ReceivingStore(db);
      var photos = ReceiptPhotoStore(db);
      const wrong = UnexpectedReceiptItem(
        id: 'wrong-line',
        kind: 'wrong',
        name: 'Observed chargers',
        orderLineId: 'line-one',
        pack: ReceiptPack(2, 40, ReceiptObservation(modelNo: 'CH-40')),
      );
      const additional = UnexpectedReceiptItem(
        id: 'extra-line',
        kind: 'additional',
        name: '充电器',
        productId: 'charger',
        product: {
          'id': 'charger',
          'nameEn': 'Chargers',
          'nameCn': '充电器',
          'unitPrice': 'never-store-this',
        },
        pack: ReceiptPack(1, 40, ReceiptObservation(damaged: true)),
      );
      final saved = (await store.saveUnexpected('session', 'worker-a', order, [
        wrong,
        additional,
      ], () => true))!;
      await store.saveDetails(
        'session',
        'worker-a',
        order,
        order.lines.single,
        const ReceiptLineDetails(
          packs: [ReceiptPack(3, 40, ReceiptObservation())],
        ),
        () => true,
      );
      await store.saveNote(
        'session',
        'worker-a',
        order,
        'Keep unexpected goods separate',
        () => true,
      );
      final bytes = Uint8List.fromList([255, 216, 255, 217]);
      for (final item in [wrong, additional]) {
        await photos.add(
          scope: 'session',
          owner: 'worker-a',
          order: order,
          kind: ReceiptPhotoKind.piece,
          jpeg: bytes,
          capturedAt: DateTime.utc(2026),
          orderLineId: item.id,
          active: () => true,
        );
      }
      final before = await photos.forDraft('worker-a', 'session', order.id);
      final removedPhoto = before.singleWhere(
        (photo) => photo.orderLineId == additional.id,
      );
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      addTearDown(() => db.close());
      store = ReceivingStore(db);
      photos = ReceiptPhotoStore(db);
      final restored = (await store.read('session')).drafts[order.id]!;
      expect(restored.id, saved.id);
      expect(restored.unexpected.map((item) => item.id), [
        'wrong-line',
        'extra-line',
      ]);
      expect(restored.unexpected.last.product['nameCn'], '充电器');
      expect(
        jsonEncode(restored.unexpected.last.toJson(local: true)),
        isNot(contains('never-store-this')),
      );
      expect(restored.delivery.single.cartons, 3);
      expect(restored.workerNote, 'Keep unexpected goods separate');
      await store.saveUnexpected('session', 'worker-a', order, [
        wrong,
      ], () => true);
      expect(await photos.bytes('worker-a', removedPhoto.id), isNull);
      expect(
        (await photos.forDraft(
          'worker-a',
          'session',
          order.id,
        )).single.orderLineId,
        wrong.id,
      );
      final confirmed = (await store.confirm(
        'session',
        'worker-a',
        'warehouse',
        order,
        () => true,
      ))!;
      final frozen = jsonEncode(confirmed.payload);
      expect(confirmed.operationId, saved.id);
      expect(confirmed.delivery.single.cartons, 3);
      expect(confirmed.unexpected.single.pack.units, 80);
      expect((confirmed.payload['lines'] as List).length, 2);
      expect(jsonEncode(confirmed.payload), isNot(contains('_product')));
      expect(
        await store.saveUnexpected(
          'session',
          'worker-a',
          order,
          [],
          () => true,
        ),
        isNull,
      );
      await store.failReceipt('worker-a', saved.id, 0, true, () => true);
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      store = ReceivingStore(db);
      final retry = (await store.confirm(
        'session',
        'worker-a',
        'warehouse',
        order,
        () => true,
      ))!;
      expect(jsonEncode(retry.payload), frozen);
      expect((await store.pendingReceipts('worker-b')), isEmpty);
      final ack = ReceiptAcknowledgment.fromJson({
        'id': 'receipt',
        'receiptNo': 'RCPT-103',
        'orderId': order.id,
        'warehouseId': 'warehouse',
        'orderStatus': 'partly_received',
        'status': 'held',
        'stockState': 'held',
        'findings': [],
        'lines': [
          {
            'id': 'ordered',
            'orderLineId': 'line-one',
            'productId': 'ordered-product',
            'cartons': 3,
            'qty': 120,
            'totalUnits': 120,
            'condition': 'good',
          },
          {
            'id': wrong.id,
            'orderLineId': 'line-one',
            'productId': null,
            'unexpectedKind': 'wrong',
            'observedName': wrong.name,
            'cartons': 2,
            'qty': 80,
            'totalUnits': 80,
            'condition': 'good',
          },
          {
            'id': additional.id,
            'orderLineId': null,
            'productId': 'charger',
            'unexpectedKind': 'additional',
            'observedName': additional.name,
            'cartons': 1,
            'qty': 40,
            'totalUnits': 40,
            'condition': 'good',
          },
        ],
        'approvedLines': [
          {
            'id': wrong.id,
            'productId': 'charger',
            'totalUnits': 80,
            'product': {'nameCn': '充电器'},
          },
        ],
        'orderBalance': [
          {'orderLineId': 'line-one', 'remainingUnits': 40},
        ],
      });
      final local = LocalReceipt(order, retry.payload, acknowledgment: ack);
      expect(local.delivery.single.cartons, 3);
      expect(local.unexpected.map((item) => item.id), [
        wrong.id,
        additional.id,
      ]);
      expect(
        ReceiptAcknowledgment.fromJson(
          ack.toJson(),
        ).approvedLines.single['productId'],
        'charger',
      );
      expect(
        ReceiptAcknowledgment.fromJson(
          ack.toJson(),
        ).orderBalance.single['remainingUnits'],
        40,
      );
    },
  );

  test(
    'migrates the photo queue and preserves confirmed evidence through retries',
    () async {
      final dir = await Directory.systemTemp.createTemp('jahez-photo-v3');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('worker.sqlite'));
      final order = fixtureOrder();
      var db = WorkerDatabase(NativeDatabase(file));
      var receiving = ReceivingStore(db);
      await receiving.replaceQueue('session', [order], () => true);
      await db.close();
      final v3 = sqlite3.open(file.path);
      v3.execute('''
        DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states;
        DROP TABLE office_review_cache; DROP TABLE office_acknowledgments;
        DROP TABLE office_replies; DROP TABLE delivery_notes;
        DROP TABLE delivery_note_bytes;
        DROP TABLE dispatch_drafts;
        DROP TABLE dispatch_stocks;
        DROP TABLE receipt_photos;
        DROP TABLE receipt_photo_bytes;
        PRAGMA user_version = 3;
      ''');
      v3.close();

      db = WorkerDatabase(NativeDatabase(file));
      receiving = ReceivingStore(db);
      var photos = ReceiptPhotoStore(db);
      final jpeg = Uint8List.fromList([255, 216, 255, 217]);
      await photos.add(
        scope: 'session',
        owner: 'worker-a',
        order: order,
        kind: ReceiptPhotoKind.damage,
        jpeg: jpeg,
        capturedAt: DateTime.utc(2026),
        orderLineId: order.lines.single.id,
        active: () => true,
      );
      final photo = (await photos.forDraft(
        'worker-a',
        'session',
        order.id,
      )).single;
      await receiving.saveCartons(
        'session',
        order,
        order.lines.single,
        order.lines.single.remainingCartons,
        () => true,
        ownerScope: 'worker-a',
      );
      final receipt = (await receiving.confirm(
        'session',
        'worker-a',
        'yiwu',
        order,
        () => true,
      ))!;
      expect(receipt.operationId, photo.operationId);
      await db.close();

      db = WorkerDatabase(NativeDatabase(file));
      addTearDown(db.close);
      receiving = ReceivingStore(db);
      photos = ReceiptPhotoStore(db);
      final abandonedOrder = fixtureOrder('abandoned-order');
      await photos.add(
        scope: 'session',
        owner: 'worker-a',
        order: abandonedOrder,
        kind: ReceiptPhotoKind.receipt,
        jpeg: jpeg,
        capturedAt: DateTime.utc(2026),
        active: () => true,
      );
      final abandoned = (await photos.forDraft(
        'worker-a',
        'session',
        abandonedOrder.id,
      )).single;
      await receiving.purge();
      expect(await photos.bytes('worker-a', abandoned.id), isNull);
      expect(await photos.list('worker-b'), isEmpty);
      expect(await photos.bytes('worker-b', photo.id), isNull);
      expect(await photos.bytes('worker-a', photo.id), jpeg);
      await photos.reserveTarget(
        'worker-a',
        photo.id,
        'first-line',
        () => true,
      );
      await photos.fail('worker-a', photo.id, 0, true, () => true);
      await photos.reserveTarget(
        'worker-a',
        photo.id,
        'different-line',
        () => true,
      );
      final retry = (await photos.list('worker-a')).single;
      expect(retry.id, photo.id);
      expect(retry.entityId, 'first-line');
      expect(retry.retryable, isTrue);
      expect(await photos.bytes('worker-a', photo.id), jpeg);
      await photos.complete('worker-a', photo.id, 'file-1', () => true);
      expect((await photos.list('worker-a')).single.fileId, 'file-1');
      expect(await photos.bytes('worker-a', photo.id), isNull);
    },
  );

  test(
    'holds existing version 2 receipts and archives an accepted operation atomically',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jahez-outbox-v2',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('worker.sqlite'));
      final order = fixtureOrder();
      final initial = WorkerDatabase(NativeDatabase(file));
      final initialStore = ReceivingStore(initial);
      await initialStore.replaceQueue('session', [order], () => true);
      await initialStore.saveCartons(
        'session',
        order,
        order.lines.single,
        order.lines.single.remainingCartons,
        () => true,
        ownerScope: 'worker-a',
      );
      final draft = (await initialStore.confirm(
        'session',
        'worker-a',
        'yiwu',
        order,
        () => true,
      ))!;
      await initial.close();

      final v2 = sqlite3.open(file.path);
      v2.execute('''
      DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states;
      DROP TABLE office_review_cache; DROP TABLE office_acknowledgments;
      DROP TABLE office_replies; DROP TABLE delivery_notes;
      DROP TABLE delivery_note_bytes;
      DROP TABLE dispatch_drafts;
      DROP TABLE dispatch_stocks;
      DROP TABLE synced_receipts;
      DROP TABLE receiving_cursors;
      DROP TABLE receipt_photos;
      DROP TABLE receipt_photo_bytes;
      ALTER TABLE local_receipts DROP COLUMN needs_review;
      ALTER TABLE local_receipts DROP COLUMN failure_status;
      ALTER TABLE local_receipts DROP COLUMN retryable;
      PRAGMA user_version = 2;
    ''');
      v2.close();

      final store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      addTearDown(store.close);
      final held = (await store.pendingReceipts('worker-a')).single;
      expect(held.needsReview, isTrue);
      expect(held.payload, draft.payload);
      await store.approveReceipt('worker-b', held.operationId, () => true);
      expect(
        (await store.pendingReceipts('worker-a')).single.needsReview,
        isTrue,
      );
      await store.approveReceipt('worker-a', held.operationId, () => true);
      expect(
        (await store.pendingReceipts('worker-a')).single.needsReview,
        isFalse,
      );

      final acknowledgment = ReceiptAcknowledgment.fromJson({
        'id': 'receipt-id',
        'receiptNo': 'RCPT-000011',
        'orderId': order.id,
        'warehouseId': 'yiwu',
        'orderStatus': 'partly_received',
        'lines': [
          {
            'orderLineId': order.lines.single.id,
            'cartons': 2,
            'condition': 'ok',
          },
        ],
        'findings': [{}],
      });
      await store.acceptReceipt(
        'session',
        'worker-a',
        draft.operationId,
        acknowledgment,
        () => true,
      );
      await store.acceptReceipt(
        'session',
        'worker-a',
        draft.operationId,
        acknowledgment,
        () => true,
      );
      expect(await store.pendingReceipts('worker-a'), isEmpty);
      expect((await store.read('session')).orders, isEmpty);
      await store.purge();
      expect(await store.receiptHistory('worker-b'), isEmpty);
      final synced = (await store.receiptHistory('worker-a')).single;
      expect(synced.operationId, draft.operationId);
      expect(synced.reference, 'RCPT-000011');
      expect(synced.delivery.single.cartons, 2);
      expect(synced.acknowledgment?.findings, 1);
    },
  );

  test(
    'migrates a version 1 draft and confirms it once for its owner',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jahez-receipt-v1',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('worker.sqlite'));
      final order = fixtureOrder();
      const draftId = '36ddb82b-45ec-47da-8e40-88629c180cc9';
      final v1 = sqlite3.open(file.path);
      v1.execute('''
      CREATE TABLE cached_orders (
        scope TEXT NOT NULL, order_id TEXT NOT NULL, snapshot TEXT NOT NULL,
        position INTEGER NOT NULL, PRIMARY KEY (scope, order_id)
      );
      CREATE TABLE receipt_drafts (
        scope TEXT NOT NULL, order_id TEXT NOT NULL, draft_id TEXT NOT NULL UNIQUE,
        snapshot TEXT NOT NULL, carton_edits TEXT NOT NULL,
        PRIMARY KEY (scope, order_id)
      );
      PRAGMA user_version = 1;
    ''');
      v1.execute('INSERT INTO receipt_drafts VALUES (?, ?, ?, ?, ?)', [
        'worker-session-1',
        order.id,
        draftId,
        jsonEncode(order.toJson()),
        '{"line-one":2}',
      ]);
      v1.close();

      var store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      final migrated = (await store.read('worker-session-1')).drafts[order.id]!;
      expect(migrated.id, draftId);
      expect(migrated.cartons, {'line-one': 2});
      expect(migrated.details, isEmpty);
      await store.saveDetails(
        'worker-session-1',
        'worker-a',
        order,
        order.lines.single,
        const ReceiptLineDetails(
          damaged: true,
          measurements: ReceiptMeasurements(
            lengthCm: 60,
            widthCm: 45,
            heightCm: 9,
            weightKg: 12.5,
          ),
        ),
        () => true,
      );
      final confirmations = await Future.wait([
        for (var attempt = 0; attempt < 2; attempt++)
          store.confirm(
            'worker-session-1',
            'worker-a',
            'yiwu',
            order,
            () => true,
          ),
      ]);
      final saved = confirmations.first!;
      expect(saved.operationId, draftId);
      expect(confirmations.last?.payload, saved.payload);
      expect(saved.delivery.single.missing, 2);
      expect(saved.delivery.single.details.measurements.cbm(2), 0.0486);
      expect((await store.read('worker-session-1')).drafts, isEmpty);
      await store.purge();
      await store.close();

      store = ReceivingStore(WorkerDatabase(NativeDatabase(file)));
      addTearDown(store.close);
      final recovered = await store.read(
        'worker-session-2',
        ownerScope: 'worker-a',
      );
      expect(recovered.receipts[order.id]?.payload, saved.payload);
      expect(
        (await store.read('worker-b-session', ownerScope: 'worker-b')).receipts,
        isEmpty,
      );
    },
  );

  test(
    'cache and draft survive reopening, isolate scopes and purge on sign-out',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jahez-receiving-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File.fromUri(directory.uri.resolve('receiving.sqlite'));
      var database = WorkerDatabase(NativeDatabase(file));
      var store = ReceivingStore(database);
      final order = fixtureOrder();
      const workerA = 'tenant-a/worker-a/warehouse-a';
      const workerB = 'tenant-a/worker-b/warehouse-a';

      await store.replaceQueue(workerA, [order], () => true);
      final draft = await store.saveCartons(
        workerA,
        order,
        order.lines.single,
        2,
        () => true,
      );
      expect(draft, isNotNull);
      expect(
        (await database.select(database.cachedOrders).get()).single.snapshot,
        isNot(contains('never-store-this')),
      );
      expect(
        (await database.select(database.receiptDrafts).get()).single.snapshot,
        isNot(contains('never-store-this')),
      );
      await store.close();

      database = WorkerDatabase(NativeDatabase(file));
      store = ReceivingStore(database);
      addTearDown(store.close);
      final persisted = await store.read(workerA);
      expect(persisted.orders.single.id, order.id);
      expect(persisted.drafts[order.id]?.id, draft!.id);
      expect(persisted.drafts[order.id]?.cartons, {'line-one': 2});
      expect(await store.countDrafts(workerA), 1);
      expect((await store.read(workerB)).orders, isEmpty);
      expect((await store.read(workerB)).drafts, isEmpty);

      expect(
        () => store.replaceQueue(workerA, [order, order], () => true),
        throwsFormatException,
      );
      expect((await store.read(workerA)).orders, hasLength(1));
      await store.replaceQueue(workerA, [], () => true);
      expect((await store.read(workerA)).orders, isEmpty);
      final updated = await store.saveCartons(
        workerA,
        order,
        order.lines.single,
        3,
        () => true,
      );
      expect(updated?.id, draft.id);

      await store.purge();
      await store.replaceQueue(workerA, [order], () => false);
      expect(
        await store.saveCartons(
          workerA,
          order,
          order.lines.single,
          1,
          () => false,
        ),
        isNull,
      );
      expect((await store.read(workerA)).orders, isEmpty);
      expect(await store.countDrafts(workerA), 0);
    },
  );
}
