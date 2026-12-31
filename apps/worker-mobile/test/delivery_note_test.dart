import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/delivery_note_status.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/offline/delivery_note_store.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  test(
    'note preview uses scoped local bytes and private uploaded content',
    () async {
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = DeliveryNoteStore(db);
      final session = _PreviewSession();
      addTearDown(session.dispose);
      final controller = DeliveryNoteController(session, store);
      addTearDown(controller.dispose);
      final id = (await store.save(
        owner: 'worker',
        jpeg: Uint8List.fromList([1, 2]),
        capturedAt: DateTime.utc(2026),
        active: () => true,
      ))!;
      var note = (await store.list('worker')).single;
      expect(await controller.preview(note), [1, 2]);
      expect(session.reads, isEmpty);
      await store.complete('worker', id, 'private-file', () => true);
      note = (await store.list('worker')).single;
      expect(await store.bytes('worker', id), isNull);
      expect(await controller.preview(note), [3, 4]);
      expect(session.reads, [('scope', 'private-file')]);
      expect(
        await controller.preview(note.copyWith(ownerScope: 'other')),
        isNull,
      );
      expect(session.reads.length, 1);
      final pending = Completer<Uint8List>();
      session.onRead = () => pending.future;
      final preview = controller.preview(note);
      session.receivingScope = 'different-warehouse';
      pending.complete(Uint8List.fromList([5, 6]));
      expect(await preview, isNull);
    },
  );

  test(
    'reads and retries an authenticated note, validating its scope',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <(String, String, String?)>[];
      var response = <String, Object?>{
        'fileId': 'file-a',
        'warehouseId': 'yiwu',
        'status': 'waiting_for_review',
        'order': null,
      };
      server.listen((request) async {
        requests.add((
          request.method,
          request.uri.path,
          request.headers.value('authorization'),
        ));
        request.response.write(jsonEncode(response));
        await request.response.close();
      });
      final api = WorkerApi(
        Uri.parse('http://127.0.0.1:${server.port}/api/v1'),
      );
      addTearDown(api.close);
      Future<DeliveryNoteStatus> load({bool extract = false}) => api
          .getDeliveryNoteStatus('yiwu', 'file-a', 'worker', extract: extract);

      expect((await load()).stage, DeliveryNoteStage.waitingForReview);
      response['status'] = 'queued';
      expect((await load(extract: true)).stage, DeliveryNoteStage.queued);
      expect(requests, [
        ('GET', '/api/v1/delivery-notes/file-a', 'Bearer worker'),
        ('POST', '/api/v1/delivery-notes/file-a/extract', 'Bearer worker'),
      ]);

      response = {
        ...response,
        'status': 'order_ready',
        'order': {'id': 'order-a', 'orderNo': 'PO-01'},
      };
      expect((await load()).order, (id: 'order-a', number: 'PO-01'));
      response['fileId'] = 'file-b';
      await expectLater(load(), throwsFormatException);
      response['fileId'] = 'file-a';
      response['warehouseId'] = 'other';
      await expectLater(load(), throwsFormatException);
      response['warehouseId'] = 'yiwu';
      response['status'] = 'waiting_for_review';
      await expectLater(load(), throwsFormatException);
    },
  );

  test(
    'upgrades v5 and retains a queued note only for its original worker',
    () async {
      final temp = await Directory.systemTemp.createTemp('jahez-delivery-note');
      addTearDown(() => temp.delete(recursive: true));
      final file = File.fromUri(temp.uri.resolve('worker.sqlite'));
      var db = WorkerDatabase(NativeDatabase(file));
      await ReceivingStore(
        db,
      ).replaceQueue('existing', [fixtureOrder()], () => true);
      await db.close();
      final v5 = sqlite3.open(file.path);
      v5.execute(
        'DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states; DROP TABLE office_review_cache; DROP TABLE office_acknowledgments;',
      );
      v5.execute(
        'ALTER TABLE receipt_photos DROP COLUMN review_receipt_id; DROP TABLE office_replies; DROP TABLE delivery_notes; DROP TABLE delivery_note_bytes; PRAGMA user_version = 5;',
      );
      v5.close();

      db = WorkerDatabase(NativeDatabase(file));
      var notes = DeliveryNoteStore(db);
      final jpeg = Uint8List.fromList([255, 216, 25, 255, 217]);
      final time = DateTime.utc(2026, 11, 29, 12);
      expect(
        await notes.save(
          owner: 'a',
          jpeg: jpeg,
          capturedAt: time,
          active: () => false,
        ),
        isNull,
      );
      final id = (await notes.save(
        owner: 'a',
        jpeg: jpeg,
        capturedAt: time,
        active: () => true,
      ))!;
      await notes.fail('a', id, 0, true, () => true);
      await db.close();

      db = WorkerDatabase(NativeDatabase(file));
      addTearDown(db.close);
      notes = DeliveryNoteStore(db);
      expect(
        (await ReceivingStore(db).read('existing')).orders.single.id,
        fixtureOrder().id,
      );
      expect(await notes.list('b'), isEmpty);
      expect(await notes.bytes('b', id), isNull);
      await notes.complete('b', id, 'wrong-file', () => true);
      final saved = (await notes.list('a')).single;
      expect(saved.id, id);
      expect(saved.capturedAt.toUtc(), time);
      expect(saved.failureStatus, 0);
      expect(await notes.bytes('a', id), jpeg);
      await notes.complete('a', id, 'confirmed-file', () => true);
      await notes.complete('a', id, 'wrong-replay', () => true);
      await notes.fail('a', id, 503, true, () => true);
      final completed = (await notes.list('a')).single;
      expect(completed.fileId, 'confirmed-file');
      expect(completed.failureStatus, isNull);
      expect(await notes.bytes('a', id), isNull);
    },
  );

  test(
    'sends an unattached delivery note and checks its replay acknowledgment',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final parsed = <Map<String, String>>[];
      var wrongAssociation = false;
      server.listen((request) async {
        final boundary = request.headers.contentType!.parameters['boundary']!;
        final raw = latin1.decode(
          await request.fold(<int>[], (all, chunk) => all..addAll(chunk)),
        );
        final parts = raw.split('--$boundary\r\n').skip(1);
        final fields = <String, String>{};
        for (final part in parts) {
          final separator = part.indexOf('\r\n\r\n');
          final name = RegExp(
            r'name="([^"]+)"',
          ).firstMatch(part.substring(0, separator))!.group(1)!;
          fields[name] = part.substring(separator + 4).split('\r\n').first;
        }
        parsed.add({'uri': request.uri.toString(), ...fields});
        request.response.statusCode = HttpStatus.created;
        request.response.write(
          jsonEncode({
            'id': 'file-a',
            'warehouseId': 'yiwu',
            'uploadId': fields['uploadId'],
            'purpose': 'delivery_note',
            'entityType': wrongAssociation ? 'receipt' : null,
            'entityId': null,
            'sizeBytes': fields['file']!.length,
          }),
        );
        await request.response.close();
      });
      final api = WorkerApi(
        Uri.parse('http://127.0.0.1:${server.port}/api/v1'),
      );
      addTearDown(api.close);
      const jpeg = [255, 216, 255, 217];
      Future<String> upload() => api.uploadDeliveryNote(
        'yiwu',
        'test-token',
        uploadId: 'stable-note',
        jpeg: jpeg,
        takenAt: DateTime.utc(2026, 11, 29),
      );
      expect(await upload(), 'file-a');
      expect(await upload(), 'file-a');
      expect(parsed[0], {
        'uri': '/api/v1/files?warehouseId=yiwu',
        'uploadId': 'stable-note',
        'purpose': 'delivery_note',
        'takenAt': '2026-11-29T00:00:00.000Z',
        'file': latin1.decode(jpeg),
      });
      expect(parsed[1], parsed[0]);
      wrongAssociation = true;
      await expectLater(
        upload(),
        throwsA(
          isA<ApiFailure>().having((error) => error.status, 'status', 409),
        ),
      );
    },
  );
}

class _PreviewSession extends ChangeNotifier implements SessionController {
  @override
  String? receivingScope = 'scope';
  @override
  String? receivingOwnerScope = 'worker';
  final reads = <(String, String)>[];
  Future<Uint8List> Function()? onRead;
  @override
  Future<Uint8List> receiptPhotoContent(String scope, String fileId) async {
    reads.add((scope, fileId));
    return onRead == null ? Uint8List.fromList([3, 4]) : await onRead!();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
