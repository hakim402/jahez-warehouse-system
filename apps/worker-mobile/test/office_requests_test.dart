import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/session_store.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/features/office_requests/office_requests.dart';
import 'package:worker_mobile/features/office_requests/office_request_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/office_reply_store.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language comparison fits a narrow iPhone layout', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final review = WorkerReview({
        'id': 'review',
        'warehouseId': _warehouse,
        'receiptId': 'receipt',
        'orderId': 'order',
        'workerId': 'worker-a',
        'revision': 2,
        'status': 'returned',
        'issues': [],
        'history': [],
        'expectedLines': [
          {
            'orderLineId': 'line',
            'cartons': 10,
            'unitsPerCarton': 40,
            'totalUnits': 400,
          },
        ],
        'actualRevisions': [
          {'lines': _OfficeFixture._lines},
        ],
      });
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.35)),
            child: child!,
          ),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                OfficeComparison(
                  review: review,
                  issue: null,
                  lines: review.latestLines,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OfficeComparison));
      final strings = WorkerStrings.of(context);
      expect(
        Directionality.of(context),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      expect(find.text(strings.officePack(1)), findsOneWidget);
      expect(find.text(strings.officePack(2)), findsOneWidget);
      expect(find.text('400'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'upgrades v6, isolates drafts and keeps confirmed evidence and frozen replies across restart',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jahez-office-reply',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      var database = WorkerDatabase(NativeDatabase(file));
      await database.customSelect('SELECT 1').get();
      await database.close();
      final sqlite = sqlite3.open(file.path);
      sqlite.execute('''
      DROP TABLE office_replies;
      ALTER TABLE receipt_photos DROP COLUMN review_receipt_id;
      PRAGMA user_version = 6;
    ''');
      sqlite.close();

      database = WorkerDatabase(NativeDatabase(file));
      var store = OfficeReplyStore(database);
      const key = (owner: 'worker-a', review: 'review', issue: 'issue');
      const other = (owner: 'worker-b', review: 'review', issue: 'issue');
      const draft = <String, Object?>{'note': 'Recounted the split packs.'};
      const corrections = <ReviewJson>[
        {'receiptLineId': 'pack-b', 'cartons': 10},
      ];
      await store.save(key, 4, draft);
      final command = await store.freeze(key, 4, 'Recounted', corrections);
      final photos = ReceiptPhotoStore(database);
      await photos.addReviewEvidence(
        owner: key.owner,
        receiptId: 'receipt',
        entityId: 'pack-b',
        orderLineId: 'line',
        kind: ReceiptPhotoKind.damage,
        jpeg: Uint8List.fromList([255, 216, 255, 217]),
        active: () => true,
      );
      final photo = (await photos.list(key.owner)).single;
      expect(photo.entityId, 'pack-b');
      expect(photo.reviewReceiptId, 'receipt');
      expect(await photos.list(other.owner), isEmpty);
      await database.close();

      database = WorkerDatabase(NativeDatabase(file));
      addTearDown(database.close);
      store = OfficeReplyStore(database);
      expect(await store.read(other), isNull);
      expect(
        await ReceiptPhotoStore(database).bytes(other.owner, photo.id),
        isNull,
      );
      expect(await ReceiptPhotoStore(database).bytes(key.owner, photo.id), [
        255,
        216,
        255,
        217,
      ]);
      await store.purgeEditable();
      expect(await store.freeze(key, 12, 'Lost response', []), command);

      await store.finish(key, command, success: false, stale: true);
      final preserved = (await store.read(key))!;
      expect(jsonDecode(preserved.draft), draft);
      expect(preserved.needsRebase, isTrue);
      await expectLater(
        store.freeze(key, 12, 'Recounted', corrections),
        throwsStateError,
      );
      await store.save(key, 12, draft, rebase: true);
      final rebased = await store.freeze(key, 12, 'Recounted', corrections);
      expect((jsonDecode(rebased) as Map)['expectedRevision'], 12);
      expect(
        (jsonDecode(rebased) as Map)['clientOperationId'],
        isNot((jsonDecode(command) as Map)['clientOperationId']),
      );
      // Late completion of an older attempt must leave the newer attempt intact.
      await store.finish(key, command, success: true);
      expect((await store.read(key))?.outgoing, rebased);
    },
  );

  test(
    'catches up by cursor, opens separately, keeps split packs and retries one office reply',
    () => HttpOverrides.runWithHttpOverrides(() async {
      FlutterSecureStorage.setMockInitialValues({});
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final fixture = _OfficeFixture();
      server.listen(fixture.route);
      final api = WorkerApi(Uri.parse('http://127.0.0.1:${server.port}'));
      final session = SessionController(
        config: _config,
        api: api,
        store: SessionStore(),
        purgePrivateData: () async {},
      );
      addTearDown(() {
        session.dispose();
        api.close();
      });
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final drafts = OfficeReplyStore(db);
      await session.start();
      await session.signIn('worker-a', 'synthetic-password');
      final requests = OfficeRequests(session, drafts);
      addTearDown(requests.dispose);
      await requests.load();
      expect(requests.items.keys, ['notification']);
      expect(requests.cursor, 'page-2');
      await requests.load(more: true);
      expect(requests.items.keys, ['notification', 'older']);
      expect(requests.cursor, isNull);
      final item = requests.items['notification']!;
      expect(item.opened, isFalse);

      final (review, receipt) = await requests.detail(item.reviewId);
      expect(
        review
            .relevantLines(review.latestLines, review.issue(item.issueId))
            .length,
        2,
      );
      expect(
        review.latestLines.fold<int>(
          0,
          (sum, line) => sum + (line['totalUnits'] as int),
        ),
        400,
      );
      expect(receipt.number, 'RCPT-000014');
      expect(fixture.actions, isEmpty);
      await requests.open(item);
      expect(fixture.actions, ['open']);
      await requests.view(review, null);
      await requests.view(review, item.issueId);
      expect(fixture.actions, ['open', 'review-view', 'issue-view']);
      await requests.load();
      expect(requests.items['notification']!.opened, isTrue);

      final key = requests.key(review.id, item.issueId!);
      const draft = <String, Object?>{'note': 'Recounted the cartons.'};
      const lines = <ReviewJson>[
        {'receiptLineId': 'pack-b', 'modelNo': 'CB-04'},
      ];
      await drafts.save(key, 4, draft);
      final old = await drafts.freeze(key, 4, 'Recounted the cartons.', lines);
      await expectLater(
        requests.send(key, old),
        throwsA(
          isA<ApiFailure>().having(
            (failure) => failure.code,
            'code',
            'STALE_REVIEW',
          ),
        ),
      );
      expect((await drafts.read(key))!.needsRebase, isTrue);
      expect(jsonDecode((await drafts.read(key))!.draft), draft);
      final (latest, _) = await requests.detail(review.id);
      expect(latest.revision, 5);

      await drafts.save(key, 5, draft, rebase: true);
      final command = await drafts.freeze(
        key,
        5,
        'Recounted the cartons.',
        lines,
      );
      await expectLater(
        requests.send(key, command),
        throwsA(isA<ApiFailure>()),
      );
      expect((await drafts.read(key))!.outgoing, command);
      await requests.send(key, command);
      expect(await drafts.read(key), isNull);
      expect(fixture.replies[1], fixture.replies[2]);
      expect(fixture.accepted, 1);
      expect((await requests.detail(review.id)).$1.status, 'under_review');

      fixture.reviewWorker = 'different-worker';
      await expectLater(
        requests.detail(review.id),
        throwsA(
          isA<ApiFailure>().having((failure) => failure.status, 'status', 404),
        ),
      );
      expect(session.phase, SessionPhase.ready);
      await session.signOut();
      expect(requests.active, isFalse);
      await expectLater(requests.open(item), throwsA(isA<ApiFailure>()));
    }, _LocalHttpOverrides()),
  );
}

const _config = WorkerConfig(apiBaseUrl: 'https://test.invalid');
const _warehouse = WorkerConfig.yiwuWarehouseId;

class _OfficeFixture {
  final actions = <String>[];
  final replies = <String>[];
  var revision = 4;
  var accepted = 0;
  var reviewWorker = 'worker-a';

  ReviewJson _item(String id, {String warehouse = _warehouse}) => {
    'id': id,
    'kind': 'returned',
    'warehouseId': warehouse,
    'reviewId': 'review',
    'issueId': 'issue',
    'revision': 4,
    'createdAt': '2026-12-18T08:32:00Z',
    if (actions.contains('open')) 'openedAt': '2026-12-18T08:41:00Z',
  };

  static const _lines = [
    {
      'id': 'pack-a',
      'receiptLineId': 'pack-a',
      'orderLineId': 'line',
      'cartons': 8,
      'unitsPerCarton': 30,
      'totalUnits': 240,
      'condition': 'ok',
    },
    {
      'id': 'pack-b',
      'receiptLineId': 'pack-b',
      'orderLineId': 'line',
      'cartons': 8,
      'unitsPerCarton': 20,
      'totalUnits': 160,
      'condition': 'ok',
    },
  ];

  Future<void> route(HttpRequest request) async {
    final path = request.uri.path;
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (path != '/auth/login') {
      expect(request.headers.value('authorization'), 'Bearer access');
    }
    Object? body;
    if (path == '/auth/login') {
      await request.drain<void>();
      body = {
        'user': {'id': 'worker-a', 'tenantId': 'tenant', 'role': 'worker'},
        'sessionId': 'session',
        'accessToken': 'access',
        'refreshToken': 'refresh',
      };
    } else if (path == '/auth/logout') {
      await request.drain<void>();
      response.statusCode = 204;
    } else if (path == '/warehouses/$_warehouse') {
      body = {'id': _warehouse, 'tenantId': 'tenant', 'name': 'Yiwu Warehouse'};
    } else if (path == '/staff/inbox') {
      body = request.uri.queryParameters['after'] == 'page-2'
          ? {
              'items': [_item('notification'), _item('older')],
              'nextCursor': null,
            }
          : {
              'items': [
                _item('notification'),
                _item('other', warehouse: 'elsewhere'),
              ],
              'nextCursor': 'page-2',
            };
    } else if (path == '/staff/inbox/notification/open') {
      expect(request.method, 'PATCH');
      actions.add('open');
      body = _item('notification');
    } else if (path == '/receipts/receipt') {
      body = {
        'id': 'receipt',
        'receiptNo': 'RCPT-000014',
        'orderId': 'order',
        'warehouseId': _warehouse,
        'orderStatus': 'partly_received',
        'findings': [],
        'lines': _lines,
      };
    } else if (path.endsWith('/review')) {
      body = {
        'id': 'review',
        'receiptId': 'receipt',
        'orderId': 'order',
        'warehouseId': _warehouse,
        'workerId': reviewWorker,
        'revision': revision,
        'status': accepted == 0 ? 'returned' : 'under_review',
        'expectedLines': [
          {
            'orderLineId': 'line',
            'cartons': 10,
            'unitsPerCarton': 40,
            'totalUnits': 400,
          },
        ],
        'actualRevisions': [
          {'revision': 1, 'lines': _lines},
        ],
        'issues': [
          {'id': 'issue', 'orderLineId': 'line', 'status': 'returned'},
        ],
        'history': [
          {
            'action': 'returned',
            'issueId': 'issue',
            'note': 'Confirm packing.',
          },
        ],
      };
    } else if (path.endsWith('/view')) {
      final command =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      actions.add(
        command.containsKey('issueId') ? 'issue-view' : 'review-view',
      );
      body = {'id': 'review', 'revision': revision, 'status': 'returned'};
    } else if (path.endsWith('/reply')) {
      final raw = await utf8.decoder.bind(request).join();
      final command = jsonDecode(raw) as Map;
      replies.add(raw);
      if (command['expectedRevision'] == 4) {
        revision = 5;
        response.statusCode = 409;
        body = {'code': 'STALE_REVIEW', 'currentRevision': 5};
      } else if (accepted == 0) {
        accepted++;
        revision = 6;
        response.statusCode = 503;
      } else {
        body = {'id': 'review', 'revision': 6, 'status': 'under_review'};
      }
    } else {
      response.statusCode = 404;
    }
    if (body != null) response.write(jsonEncode(body));
    await response.close();
  }
}

class _LocalHttpOverrides extends HttpOverrides {}
