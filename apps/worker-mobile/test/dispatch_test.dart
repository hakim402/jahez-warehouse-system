import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/dispatch.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/offline/dispatch_store.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  test(
    'migrates v4 and keeps only the original worker’s unresolved request',
    () async {
      final dir = await Directory.systemTemp.createTemp('jahez-dispatch-v4');
      addTearDown(() => dir.delete(recursive: true));
      final file = File.fromUri(dir.uri.resolve('worker.sqlite'));
      var db = WorkerDatabase(NativeDatabase(file));
      await ReceivingStore(
        db,
      ).replaceQueue('receiving-scope', [fixtureOrder()], () => true);
      await db.close();
      final old = sqlite3.open(file.path);
      old.execute('''
        DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states;
        DROP TABLE office_review_cache; DROP TABLE office_acknowledgments;
        ALTER TABLE receipt_photos DROP COLUMN review_receipt_id; DROP TABLE office_replies; DROP TABLE delivery_notes;
        DROP TABLE delivery_note_bytes;
        DROP TABLE dispatch_drafts;
        DROP TABLE dispatch_stocks;
        PRAGMA user_version = 4;
        ''');
      old.close();

      db = WorkerDatabase(NativeDatabase(file));
      var store = DispatchStore(db);
      await store.cache('session-a', [_stock], () => true);
      await store.save('worker-a', _draft(4), () => true);
      await store.save('worker-b', _draft(2), () => true);
      await db.close();

      db = WorkerDatabase(NativeDatabase(file));
      store = DispatchStore(db);
      expect(
        (await ReceivingStore(db).read('receiving-scope')).orders.single.id,
        fixtureOrder().id,
      );
      expect(
        (await store.stock('session-a'))!.single.customerMark,
        'TEST-MARK',
      );
      expect(await store.stock('session-b'), isNull);
      expect((await store.read('worker-a'))?.draft.cartons, 4);
      final first = await store.reserve('worker-a', 'yiwu', () => true);
      await expectLater(
        store.save('worker-a', _draft(1), () => true),
        throwsStateError,
      );
      await store.purge();
      expect(await store.stock('session-a'), isNull);
      expect(await store.read('worker-b'), isNull);
      await db.close();

      db = WorkerDatabase(NativeDatabase(file));
      addTearDown(db.close);
      store = DispatchStore(db);
      final retry = await store.reserve('worker-a', 'yiwu', () => true);
      expect(retry.operation, first.operation);
      expect(jsonEncode(retry.request), jsonEncode(first.request));
      await store.reject('worker-a', retry.operation!);
      await store.save('worker-a', _draft(1), () => true);
      final corrected = await store.reserve('worker-a', 'yiwu', () => true);
      expect(corrected.operation, isNot(first.operation));
      final packing = DispatchPacking.fromJson({
        ..._packing(1),
        'customerName': 'Synthetic customer',
      });
      expect(packing.matches('yiwu', corrected.draft), isTrue);
      expect(
        DispatchPacking.fromJson(_packing(4)).matches('yiwu', corrected.draft),
        isFalse,
      );
      await store.complete('worker-a', corrected.operation!, packing);
      expect((await store.read('worker-a'))?.packing?.number, 'DSP-000001');
      expect(
        (await store.read('worker-a'))?.packing?.customerName,
        'Synthetic customer',
      );
      await store.dismissPacking('worker-a', packing.id, () => true);
      expect(await store.read('worker-a'), isNull);
    },
  );

  test(
    'uses scoped stock and decodes only the documented dispatch shortage',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <(String, String?, String)>[];
      var shortage = true;
      var conflict = false;
      server.listen((request) async {
        requests.add((
          request.uri.toString(),
          request.headers.value('authorization'),
          await utf8.decoder.bind(request).join(),
        ));
        final Object response;
        if (request.method == 'GET') {
          response = {
            'warehouseId': 'yiwu',
            'balances': [_stock.toJson()],
          };
        } else if (shortage) {
          request.response.statusCode = HttpStatus.conflict;
          response = {
            'shortages': [
              {'line': 0, 'requested': 4, 'available': 1, 'shortage': 3},
            ],
          };
        } else if (conflict) {
          request.response.statusCode = HttpStatus.conflict;
          response = {
            'message':
                'Client operation is already recorded for a different request',
          };
        } else {
          request.response.statusCode = HttpStatus.created;
          response = _packing(4);
        }
        request.response.write(jsonEncode(response));
        await request.response.close();
      });
      final api = WorkerApi(
        Uri.parse('http://127.0.0.1:${server.port}/api/v1'),
      );
      addTearDown(api.close);
      final draft = _draft(4);
      final payload = draft.request('yiwu', 'stable-operation');
      expect((await api.getStock('yiwu', 'token')).single.cartons, 5);
      await expectLater(
        api.confirmDispatch(payload, 'token'),
        throwsA(
          isA<DispatchShortage>().having(
            (error) => error.matches(draft),
            'matches submitted line',
            isTrue,
          ),
        ),
      );
      shortage = false;
      expect(
        (await api.confirmDispatch(payload, 'token')).matches('yiwu', draft),
        isTrue,
      );
      conflict = true;
      await expectLater(
        api.confirmDispatch(payload, 'token'),
        throwsA(
          isA<ApiFailure>().having((error) => error.status, 'status', 409),
        ),
      );
      expect(requests.first.$1, '/api/v1/stock?warehouseId=yiwu');
      expect(
        requests.skip(1).map((row) => row.$1),
        everyElement('/api/v1/dispatches'),
      );
      expect(requests.map((row) => row.$2), everyElement('Bearer token'));
      expect(
        requests.skip(1).map((row) => row.$3),
        everyElement(jsonEncode(payload)),
      );
    },
  );
}

final _stock = WorkerStock.fromJson({
  'customerId': 'test-customer',
  'customerMark': 'TEST-MARK',
  'supplierId': 'test-supplier',
  'brand': 'Test Brand',
  'productId': 'test-product',
  'product': {'nameEn': 'Synthetic cartons'},
  'cartons': 5,
});

DispatchDraft _draft(int cartons) => DispatchDraft(
  customerId: _stock.customerId!,
  lines: [DispatchSelection(_stock, cartons)],
);

Map<String, Object?> _packing(int cartons) => {
  'id': 'test-dispatch',
  'dispatchNo': 'DSP-000001',
  'warehouseId': 'yiwu',
  'customerId': _stock.customerId,
  'customerMark': _stock.customerMark,
  'status': 'confirmed',
  'lines': [
    {..._stock.toJson(), 'cartons': cartons},
  ],
};
