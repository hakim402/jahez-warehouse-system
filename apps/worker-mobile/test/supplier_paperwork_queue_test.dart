import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  test(
    'reopens both paperwork types, isolates owners, and retries the lost upload alone',
    () async {
      final directory = await Directory.systemTemp.createTemp('paperwork');
      addTearDown(() => directory.delete(recursive: true));
      final database = File.fromUri(directory.uri.resolve('worker.db'));
      final order = fixtureOrder();
      final takenAt = DateTime.utc(2026, 12, 18);
      final originals = {
        ReceiptPhotoKind.supplierReceipt: Uint8List.fromList([
          255,
          216,
          10,
          255,
          217,
        ]),
        ReceiptPhotoKind.supplierInvoice: Uint8List.fromList([
          255,
          216,
          20,
          255,
          217,
        ]),
      };
      var db = WorkerDatabase(NativeDatabase(database));
      var store = ReceiptPhotoStore(db);
      for (final capture in originals.entries) {
        await store.add(
          scope: 'session-a',
          owner: 'worker-a',
          order: order,
          kind: capture.key,
          jpeg: capture.value,
          capturedAt: takenAt,
          active: () => true,
        );
      }
      for (final line in order.lines) {
        await ReceivingStore(db).saveCartons(
          'session-a',
          order,
          line,
          line.remainingCartons,
          () => true,
          ownerScope: 'worker-a',
        );
      }
      final local = (await ReceivingStore(
        db,
      ).confirm('session-a', 'worker-a', 'yiwu', order, () => true))!;
      final before = await store.list('worker-a');
      expect(before.map((p) => p.operationId), everyElement(local.operationId));
      expect(before.map((p) => p.entityId), everyElement(isNull));
      await db.close();

      // Reconstruct the previous release's on-disk layout with the real
      // confirmed receipt and its two pending JPEGs still in the tables.
      final v6 = sqlite3.open(database.path);
      v6.execute(
        'DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states; DROP TABLE office_review_cache; DROP TABLE office_acknowledgments;',
      );
      v6.execute('DROP TABLE office_replies');
      v6.execute('ALTER TABLE receipt_photos DROP COLUMN review_receipt_id');
      v6.execute('PRAGMA user_version = 6');
      v6.close();

      final session = _Session();
      final sync = _History();
      addTearDown(session.dispose);
      addTearDown(sync.dispose);

      Future<void> pass(ReceiptPhotoController controller) async {
        final done = Completer<void>();
        void watch() {
          if (controller.uploadingId == null && !done.isCompleted) {
            done.complete();
          }
        }

        controller.addListener(watch);
        controller.kick();
        await done.future.timeout(const Duration(seconds: 5));
        controller.removeListener(watch);
      }

      db = WorkerDatabase(NativeDatabase(database));
      store = ReceiptPhotoStore(db);
      final upgraded = (await ReceivingStore(
        db,
      ).pendingReceipts('worker-a')).single;
      expect(upgraded.payload, local.payload);
      expect(await ReceivingStore(db).pendingReceipts('worker-b'), isEmpty);
      for (final photo in before) {
        final migrated = (await store.list(
          'worker-a',
        )).singleWhere((p) => p.id == photo.id);
        expect(migrated.operationId, local.operationId);
        expect(migrated.entityId, isNull);
        expect(
          await store.bytes('worker-a', photo.id),
          originals[ReceiptPhotoKind.values.byName(photo.kind)],
        );
      }
      var photos = ReceiptPhotoController(session, store, sync);
      await pass(photos);
      expect(session.sent, isEmpty);
      final ack = ReceiptAcknowledgment.fromJson({
        'id': 'receipt-ack',
        'orderId': order.id,
        'receiptNo': 'GR-01',
        'warehouseId': 'yiwu',
        'orderStatus': 'partly_received',
        'reviewId': 'review-1',
        'stockState': 'held',
        'lines': local.payload['lines'],
        'findings': [],
      });
      await ReceivingStore(db).acceptReceipt(
        'session-a',
        'worker-a',
        local.operationId,
        ack,
        () => true,
      );
      sync.entries = await ReceivingStore(db).receiptHistory('worker-a');
      expect(sync.entries.single.acknowledgment?.reviewId, 'review-1');

      session.owner = 'worker-b';
      expect(await photos.list(), isEmpty);
      expect(await photos.bytes(before.first.id), isNull);
      await expectLater(
        store.add(
          scope: 'session-b',
          owner: 'worker-b',
          order: order,
          kind: ReceiptPhotoKind.supplierInvoice,
          jpeg: originals.values.last,
          capturedAt: takenAt,
          active: () => true,
          operationId: local.operationId,
        ),
        throwsStateError,
      );
      await pass(photos);
      expect(session.sent, isEmpty);
      session.owner = 'worker-a';
      await pass(photos);
      expect(
        session.sent.map((event) => event.kind).toSet(),
        originals.keys.toSet(),
      );
      final first = await store.list('worker-a');
      final receipt = first.singleWhere((p) => p.kind == 'supplierReceipt');
      final invoice = first.singleWhere((p) => p.kind == 'supplierInvoice');
      expect(invoice.fileId, 'supplier_invoice-file');
      expect(receipt.failureStatus, 0);
      expect(receipt.entityId, 'receipt-ack');
      expect(await photos.bytes(receipt.id), originals.values.first);
      photos.dispose();
      await db.close();

      db = WorkerDatabase(NativeDatabase(database));
      addTearDown(db.close);
      store = ReceiptPhotoStore(db);
      sync.unavailable = true;
      photos = ReceiptPhotoController(session, store, sync);
      addTearDown(photos.dispose);
      await pass(photos);
      expect(session.sent, hasLength(3));
      final original = session.sent.firstWhere(
        (event) => event.kind == ReceiptPhotoKind.supplierReceipt,
      );
      final replay = session.sent.last;
      expect(replay.id, original.id);
      expect(replay.kind, original.kind);
      expect(replay.entityType, 'receipt');
      expect(replay.entityId, original.entityId);
      expect(replay.jpeg, original.jpeg);
      expect(replay.takenAt, original.takenAt);
      expect(
        (await store.list('worker-a')).map((photo) => photo.fileId).toSet(),
        {'supplier_receipt-file', 'supplier_invoice-file'},
      );
      expect(await photos.bytes(receipt.id), isNull);
      expect(
        await photos.preview(
          (await store.list(
            'worker-a',
          )).singleWhere((photo) => photo.id == receipt.id),
        ),
        isNull,
      );
    },
  );

  test(
    'additional goods correction evidence keeps its line target after restart',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final directory = await Directory.systemTemp.createTemp(
        'unexpected-evidence',
      );
      addTearDown(() => directory.delete(recursive: true));
      final image = File.fromUri(directory.uri.resolve('piece.png'));
      await image.writeAsBytes(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNIaXADAAJ2ASsO52GHAAAAAElFTkSuQmCC',
        ),
      );
      const channel = MethodChannel('plugins.flutter.io/image_picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => image.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final session = _Session();
      final sync = _History()..unavailable = true;
      addTearDown(session.dispose);
      addTearDown(sync.dispose);
      final database = File.fromUri(directory.uri.resolve('worker.db'));
      var db = WorkerDatabase(NativeDatabase(database));
      var store = ReceiptPhotoStore(db);
      var photos = ReceiptPhotoController(session, store, sync)
        ..foreground(false);
      final receipt = ReceiptAcknowledgment.fromJson({
        'id': 'receipt-extra',
        'receiptNo': 'GR-EXTRA',
        'orderId': 'order-one',
        'warehouseId': WorkerConfig.yiwuWarehouseId,
        'orderStatus': 'partly_received',
        'stockState': 'held',
        'reviewId': 'review-extra',
        'findings': [],
        'lines': [
          {
            'id': 'extra-line',
            'orderLineId': null,
            'unexpectedKind': 'additional',
            'observedName': 'Chargers',
            'cartons': 2,
            'totalUnits': 80,
            'condition': 'ok',
          },
        ],
      });
      await photos.captureReviewEvidence(
        scope: session.receivingScope,
        source: ImageSource.gallery,
        receipt: receipt,
        request: (kind: ReceiptPhotoKind.piece, receiptLineId: 'extra-line'),
      );
      final original = (await store.list('worker-a')).single;
      expect(original.entityId, 'extra-line');
      expect(original.orderLineId, 'extra-line');
      expect(original.reviewReceiptId, receipt.id);
      final jpeg = await store.bytes('worker-a', original.id);
      expect(jpeg, isNotEmpty);
      expect(await store.list('worker-b'), isEmpty);
      Future<void> upload(ReceiptPhotoController controller) async {
        final done = Completer<void>();
        void watch() {
          if (controller.uploadingId == null && !done.isCompleted) {
            done.complete();
          }
        }

        controller.addListener(watch);
        controller.foreground(true);
        await done.future.timeout(const Duration(seconds: 5));
        controller.removeListener(watch);
      }

      await upload(photos);
      expect(session.sent.single.entityType, 'receipt_line');
      expect(session.sent.single.entityId, 'extra-line');
      expect((await store.list('worker-a')).single.failureStatus, 0);
      photos.dispose();
      await db.close();
      db = WorkerDatabase(NativeDatabase(database));
      addTearDown(db.close);
      store = ReceiptPhotoStore(db);
      photos = ReceiptPhotoController(session, store, sync)..foreground(false);
      addTearDown(photos.dispose);
      await upload(photos);
      expect(session.sent, hasLength(2));
      expect(session.sent.last.id, original.id);
      expect(session.sent.last.entityType, 'receipt_line');
      expect(session.sent.last.entityId, session.sent.first.entityId);
      expect(session.sent.last.jpeg, jpeg);
      expect((await store.list('worker-a')).single.fileId, 'piece_photo-file');
      expect(await store.bytes('worker-a', original.id), isNull);
    },
  );
}

class _History extends ChangeNotifier implements ReceiptSyncController {
  List<LocalReceipt> entries = [];
  bool unavailable = false;
  @override
  Future<List<LocalReceipt>> history() async {
    if (unavailable) throw StateError('Receipt history unavailable');
    return entries;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends ChangeNotifier implements SessionController {
  String owner = 'worker-a';
  @override
  String get receivingScope => 'session-$owner';
  @override
  String get receivingOwnerScope => owner;
  @override
  WorkerConfig get config => const WorkerConfig();
  final sent = <EvidenceUpload>[];
  bool lost = false;
  @override
  Future<String> uploadReceiptPhoto(String scope, EvidenceUpload upload) async {
    expect(scope, 'session-worker-a');
    sent.add(upload);
    if (!lost &&
        (upload.kind == ReceiptPhotoKind.supplierReceipt ||
            upload.kind == ReceiptPhotoKind.piece)) {
      lost = true;
      throw const ApiFailure();
    }
    return '${upload.kind.purpose}-file';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
