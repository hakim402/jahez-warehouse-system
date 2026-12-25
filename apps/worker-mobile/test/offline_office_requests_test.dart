import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/features/office_requests/office_inbox_screen.dart';
import 'package:worker_mobile/features/office_requests/office_request_screen.dart';
import 'package:worker_mobile/features/office_requests/office_reply_screen.dart';
import 'package:worker_mobile/features/office_requests/office_requests.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/office_reply_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late WorkerDatabase db;
  late OfficeReplyStore store;
  late _Session session;
  late OfficeRequests requests;
  setUp(() {
    db = WorkerDatabase(NativeDatabase.memory());
    store = OfficeReplyStore(db);
    session = _Session();
    requests = OfficeRequests(session, store);
  });
  tearDown(() async {
    requests.dispose();
    await db.close();
  });

  test(
    'fresh cache stores only logistics fields and safe photo references',
    () async {
      await requests.load();
      await requests.detail('review');
      final row = (await db.select(db.officeReviewCache).get()).single;
      final raw = '${row.review} ${row.receipt}';
      for (final secret in [
        'cost',
        'price',
        'accessToken',
        'secret',
        'password',
        'javascript:',
      ]) {
        expect(raw, isNot(contains(secret)));
      }
      final cached = (await store.requests.detail(
        requests.owner,
        'review',
        () => true,
      ))!;
      expect(cached.review.latestLines.single['unexpectedKind'], 'unknown');
      expect(cached.review.latestLines.single['observedName'], 'Blue chargers');
      expect(cached.review.products['product']!.nameFor('zh'), '充电器');
      expect(cached.review.products['product']!.photoUrl, isNull);
      expect(cached.review.issues.single['requiredEvidence'], ['piece_photo']);
      expect(cached.review.viewed, isFalse);
      expect(cached.receipt.number, 'RCPT-001');
    },
  );

  test(
    'v7 upgrade retains drafts, immutable replies and cached order rows',
    () async {
      final directory = await Directory.systemTemp.createTemp('office-v7');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      var legacy = WorkerDatabase(NativeDatabase(file));
      final old = OfficeReplyStore(legacy);
      final key = requests.key('review', 'issue');
      await old.save(key, 2, {'note': 'keep', 'edits': {}});
      final command = await old.freeze(key, 2, 'keep', []);
      await legacy.customStatement(
        "INSERT INTO cached_orders VALUES ('scope', 'order', '{}', 0)",
      );
      await legacy.close();
      final sqlite = sqlite3.open(file.path);
      sqlite.execute(
        'DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states; DROP TABLE office_review_cache; DROP TABLE office_acknowledgments; PRAGMA user_version=7;',
      );
      sqlite.close();
      legacy = WorkerDatabase(NativeDatabase(file));
      addTearDown(legacy.close);
      expect((await OfficeReplyStore(legacy).read(key))!.outgoing, command);
      expect(await legacy.select(legacy.cachedOrders).get(), hasLength(1));
      expect(await legacy.select(legacy.officeReviewCache).get(), isEmpty);
      expect(
        (await legacy.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version'),
        8,
      );
    },
  );

  test(
    'cached inbox, detail, views and exact reply survive offline database restart',
    () async {
      final directory = await Directory.systemTemp.createTemp('office-restart');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      store = OfficeReplyStore(db);
      requests.dispose();
      requests = OfficeRequests(session, store);
      await requests.load();
      final (review, _) = await requests.detail('review');
      final synced = requests.lastSynced;
      session.unavailable = true;
      await requests.open(requests.items['notice']!);
      await requests.view(review, null);
      await requests.view(review, 'issue');
      expect(requests.items['notice']!.opened, isFalse);
      expect(
        (await store.requests.pending(requests.owner, () => true)),
        hasLength(3),
      );
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'Counted offline', 'edits': {}});
      final command = await store.freeze(key, 2, 'Counted offline', []);
      await expectLater(
        requests.send(key, command),
        throwsA(isA<ApiFailure>()),
      );
      requests.dispose();
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      store = OfficeReplyStore(db);
      requests = OfficeRequests(session, store);
      await requests.load();
      expect(requests.offline, isTrue);
      expect(
        requests.lastSynced!.millisecondsSinceEpoch ~/ 1000,
        synced!.millisecondsSinceEpoch ~/ 1000,
      );
      expect(requests.items, hasLength(2));
      final (cached, receipt) = await requests.detail('review');
      expect(cached.revision, 2);
      expect(cached.viewed, isFalse);
      expect(receipt.lines.single['observedName'], 'Blue chargers');
      expect(requests.cachedDetails, contains('review'));
      expect((await store.read(key))!.outgoing, command);
      session.unavailable = false;
      await Future.wait([
        requests.replayPending(() => true),
        requests.replayPending(() => true),
      ]);
      expect(session.replyCommands, [command]);
      expect(session.accepted, 1);
      expect(session.opened, contains('notice'));
      expect(session.viewCommands, hasLength(2));
      expect(await store.requests.pending(requests.owner, () => true), isEmpty);
      expect(await store.read(key), isNull);
    },
  );

  for (final status in [403, 404]) {
    test(
      '$status detail denial removes linked snapshots, inbox and private drafts',
      () async {
        await requests.load();
        await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'private'});
        session.reviewFailure = ApiFailure(status);
        await expectLater(
          requests.detail('review'),
          throwsA(isA<ApiFailure>()),
        );
        expect(
          await store.requests.detail(requests.owner, 'review', () => true),
          isNull,
        );
        expect(requests.items.keys, ['message']);
        expect(await store.read(key), isNull);
        expect(requests.offline, isFalse);
      },
    );
    test(
      '$status reply denial after revalidation removes private request data',
      () async {
        await requests.load();
        final (review, _) = await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'private'});
        final command = await store.freeze(key, 2, 'private', []);
        session.unavailable = true;
        await requests.view(review, 'issue');
        session.unavailable = false;
        session.replyFailure = ApiFailure(status);
        await expectLater(
          requests.send(key, command),
          throwsA(isA<ApiFailure>()),
        );
        expect(
          await store.requests.detail(requests.owner, 'review', () => true),
          isNull,
        );
        expect(requests.items.keys, ['message']);
        expect(await store.read(key), isNull);
        expect(
          await store.requests.pending(requests.owner, () => true),
          isEmpty,
        );
        expect(session.accepted, 0);
        expect(requests.offline, isFalse);
      },
    );
    test(
      '$status inbox denial purges the cache instead of falling back',
      () async {
        await requests.load();
        await requests.detail('review');
        session.inboxFailure = ApiFailure(status);
        await requests.load();
        expect(requests.items, isEmpty);
        expect(requests.lastSynced, isNull);
        expect(requests.offline, isFalse);
        expect(await db.select(db.officeReviewCache).get(), isEmpty);
      },
    );
  }

  test(
    'sign-out purge clears private cache and editable drafts without losing frozen replies',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      final key = requests.key('review', 'issue');
      final editable = requests.key('review', 'other');
      await store.save(editable, 2, {'note': 'private'});
      await store.save(key, 2, {'note': 'sent'});
      final command = await store.freeze(key, 2, 'sent', []);
      session.unavailable = true;
      await requests.view(review, 'issue');
      await store.purgeEditable();
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
      expect(await db.select(db.officeReviewCache).get(), isEmpty);
      expect(await db.select(db.officeAcknowledgments).get(), isEmpty);
      expect(await store.read(editable), isNull);
      expect((await store.read(key))!.outgoing, command);
    },
  );

  for (final scope in [
    'other-worker',
    'other-tenant',
    'other-warehouse',
    'other-region',
  ]) {
    test(
      '$scope cannot read the previous owner cache or send their command',
      () async {
        await requests.load();
        await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'keep'});
        final command = await store.freeze(key, 2, 'keep', []);
        session.owner = scope;
        session.scope = '$scope-session';
        final peer = OfficeRequests(session, store);
        addTearDown(peer.dispose);
        session.unavailable = true;
        await peer.load();
        expect(peer.items, isEmpty);
        await expectLater(peer.detail('review'), throwsA(isA<ApiFailure>()));
        expect(await store.pending(peer.owner), isEmpty);
        await expectLater(peer.send(key, command), throwsA(isA<ApiFailure>()));
        await expectLater(
          requests.detail('review'),
          throwsA(isA<ApiFailure>()),
        );
      },
    );
  }

  test(
    'late inbox response cannot repopulate cleared cache after switch',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      session.beforeInbox = () async {
        started.complete();
        await release.future;
      };
      final load = requests.load();
      await started.future;
      session.scope = 'new-session';
      session.owner = 'new-owner';
      await store.purgeEditable();
      release.complete();
      await load;
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
      expect(await db.select(db.officeInboxStates).get(), isEmpty);
    },
  );

  test(
    'late detail response cannot repopulate cleared cache after switch',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      session.beforeReceipt = () async {
        started.complete();
        await release.future;
      };
      final detail = requests.detail('review');
      await started.future;
      session.scope = 'new-session';
      await store.purgeEditable();
      release.complete();
      await expectLater(detail, throwsA(isA<ApiFailure>()));
      expect(await db.select(db.officeReviewCache).get(), isEmpty);
    },
  );

  test(
    'guarded transaction rolls back a write when the active session changes',
    () async {
      var checks = 0;
      await expectLater(
        store.requests.saveInbox(requests.owner, [
          WorkerInboxItem(session.message),
        ], () => ++checks < 2),
        throwsA(isA<ApiFailure>()),
      );
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
    },
  );

  test(
    'lost reply response retries the original payload after a later Office revision',
    () async {
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'exact'});
      final command = await store.freeze(key, 2, 'exact', []);
      session.loseResponse = true;
      await expectLater(
        requests.send(key, command),
        throwsA(isA<ApiFailure>()),
      );
      expect(session.accepted, 1);
      session.revision = 7;
      await Future.wait([
        requests.replayPending(() => true),
        requests.send(key, command),
      ]);
      expect(session.replyCommands, [command, command]);
      expect(session.accepted, 1);
      expect(await store.read(key), isNull);
    },
  );

  test(
    'stale reply retains the draft and requires explicit fresh review before submission',
    () async {
      final key = requests.key('review', 'issue');
      final draft = {
        'note': 'offline',
        'edits': {
          'pack': {'cartons': '2'},
        },
      };
      await store.save(key, 2, draft);
      final command = await store.freeze(key, 2, 'offline', []);
      session.revision = 3;
      await requests.replayPending(() => true);
      final saved = (await store.read(key))!;
      expect(saved.needsRebase, isTrue);
      expect(jsonDecode(saved.draft), draft);
      expect(saved.outgoing, isNull);
      await expectLater(store.freeze(key, 3, 'offline', []), throwsStateError);
      final (latest, _) = await requests.detail('review', requireOnline: true);
      await store.save(key, latest.revision, draft, rebase: true);
      final fresh = await store.freeze(key, 3, 'offline', []);
      expect(fresh, isNot(command));
      await requests.send(key, fresh);
      expect(session.accepted, 1);
    },
  );

  test(
    'partial pages merge duplicate IDs and remove definitively inaccessible old items',
    () async {
      session.pages = {
        'first': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
        'next': WorkerInboxPage({
          'items': [
            session.notice,
            {...session.message, 'id': 'old'},
          ],
          'nextCursor': null,
        }),
      };
      await requests.load();
      await requests.load(more: true);
      expect(requests.items.keys, ['notice', 'old']);
      session.removed.add('old');
      await requests.load();
      expect(requests.items.keys, ['notice']);
      expect(requests.partial, isTrue);
      expect(requests.cursor, 'next');
    },
  );

  test(
    'repeated cursors stop pagination without claiming complete results',
    () async {
      session.pages = {
        'first': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
        'next': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
      };
      await requests.load();
      await requests.load(more: true);
      expect(requests.cursor, isNull);
      expect(requests.failed, isTrue);
      expect(requests.partial, isTrue);
      requests.dispose();
      requests = OfficeRequests(session, store);
      session.unavailable = true;
      await requests.load();
      expect(requests.partial, isTrue);
    },
  );

  test(
    'offline acknowledgments reuse stable IDs and never invent server viewed/opened timestamps',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      session.unavailable = true;
      await requests.open(requests.items['message']!);
      await requests.view(review, null);
      await requests.view(review, 'issue');
      final commands = await store.requests.pending(requests.owner, () => true);
      await requests.view(review, 'issue');
      expect(
        (await store.requests.pending(
          requests.owner,
          () => true,
        )).map((row) => row.command),
        commands.map((row) => row.command),
      );
      expect(requests.items['message']!.opened, isFalse);
      expect((await requests.detail('review')).$1.viewed, isFalse);
      session.unavailable = false;
      await requests.replayPending(() => true);
      expect(
        session.viewCommands.map((value) => value['clientOperationId']),
        commands
            .where((row) => row.target.startsWith('view:'))
            .map(
              (row) => (jsonDecode(row.command) as Map)['clientOperationId'],
            ),
      );
    },
  );

  test(
    'stale queued view refreshes without deleting a correction draft',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      session.unavailable = true;
      await requests.view(review, 'issue');
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'Recounted offline', 'edits': {}});
      session.unavailable = false;
      session.revision = 3;
      session.viewFailure = const ApiFailure(409, 'STALE_REVIEW');
      await requests.replayPending(() => true);
      expect(await store.requests.pending(requests.owner, () => true), isEmpty);
      expect(
        (await store.requests.detail(
          requests.owner,
          'review',
          () => true,
        ))!.review.revision,
        3,
      );
      expect((await store.read(key))!.revision, 2);
      expect(requests.cachedDetails, isEmpty);
      expect(requests.offline, isFalse);
    },
  );

  for (final status in [403, 404]) {
    testWidgets(
      'live $status closes a saved correction and purges its private data',
      (tester) async {
        late WorkerReview review;
        late ReceiptAcknowledgment receipt;
        await tester.runAsync(() async {
          await requests.load();
          final detail = await requests.detail('review');
          review = detail.$1;
          receipt = detail.$2;
          await store.save(requests.key('review', 'issue'), 1, {
            'note': 'Private draft',
            'edits': {},
          });
          session.reviewFailure = ApiFailure(status);
        });
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => OfficeReplyScreen(
                        requests: requests,
                        review: review,
                        receipt: receipt,
                        issueId: 'issue',
                      ),
                    ),
                  ),
                  child: const Text('Open saved correction'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open saved correction'));
        await tester.pumpAndSettle();
        expect(find.byType(OfficeReplyScreen), findsNothing);
        await tester.runAsync(() async {
          expect(await db.select(db.officeReviewCache).get(), isEmpty);
          expect(await store.read(requests.key('review', 'issue')), isNull);
        });
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language cached inbox, message, correction and reply fit 320px offline',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.runAsync(() async {
          await requests.load();
          await requests.detail('review');
          session.unavailable = true;
          await requests.load();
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
            home: OfficeInboxScreen(requests: requests),
          ),
        );
        await tester.pumpAndSettle();
        final strings = WorkerStrings.of(
          tester.element(find.byType(OfficeInboxScreen)),
        );
        expect(find.text(strings.officeOffline), findsOneWidget);
        expect(
          find.textContaining(strings.officeLastSynced('').trim()),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Arrival time'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arrival time'));
        await tester.pumpAndSettle();
        expect(find.text('Please confirm arrival.'), findsOneWidget);
        expect(requests.items['message']!.opened, isFalse);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text(strings.officeUpdate), 150);
        await tester.tap(find.text(strings.officeUpdate).first);
        await tester.pumpAndSettle();
        expect(find.byType(OfficeRequestScreen), findsOneWidget);
        expect(find.text(strings.officeCachedDetail), findsOneWidget);
        await tester.scrollUntilVisible(find.text('80'), 150);
        expect(find.text('80'), findsWidgets);
        await tester.tap(find.text(strings.officeReply));
        await tester.pumpAndSettle();
        expect(find.byType(OfficeReplyScreen), findsOneWidget);
        final note = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.maxLength == 2000,
        );
        await tester.scrollUntilVisible(
          note,
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.enterText(note, 'Counted offline');
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.officeSend));
        await tester.pumpAndSettle();
        expect(find.text(strings.workflowReplyQueued), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
    testWidgets(
      '$language uncached offline inbox is not a false empty success',
      (tester) async {
        session.unavailable = true;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: OfficeInboxScreen(requests: requests),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(OfficeInboxScreen)),
        );
        expect(find.text(s.officeNoCached), findsOneWidget);
        expect(find.text(s.officeNoRequests), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

const _warehouse = WorkerConfig.yiwuWarehouseId;

class _Session extends Fake implements SessionController {
  String scope = 'region-tenant-worker-warehouse-session';
  String owner = 'region-tenant-worker-warehouse';
  bool unavailable = false;
  ApiFailure? reviewFailure;
  ApiFailure? inboxFailure;
  ApiFailure? viewFailure;
  ApiFailure? replyFailure;
  Future<void> Function()? beforeInbox;
  Future<void> Function()? beforeReceipt;
  Map<String, WorkerInboxPage>? pages;
  int revision = 2;
  int accepted = 0;
  bool loseResponse = false;
  final opened = <String>{};
  final removed = <String>{};
  final viewCommands = <ReviewJson>[];
  final replyCommands = <String>[];
  final applied = <String>{};
  @override
  String get receivingScope => scope;
  @override
  String get receivingOwnerScope => owner;
  @override
  WorkerConfig get config =>
      const WorkerConfig(apiBaseUrl: 'https://test.invalid');
  @override
  Warehouse? get warehouse => null;

  ReviewJson get notice => {
    'id': 'notice',
    'warehouseId': _warehouse,
    'kind': 'returned',
    'reviewId': 'review',
    'issueId': 'issue',
    'createdAt': '2026-12-25T08:00:00Z',
    if (opened.contains('notice')) 'openedAt': '2026-12-25T08:30:00Z',
  };
  ReviewJson get message => {
    'id': 'message',
    'warehouseId': _warehouse,
    'kind': 'message',
    'subject': 'Arrival time',
    'message': 'Please confirm arrival.',
    'senderName': 'Office',
    'createdAt': '2026-12-25T08:01:00Z',
    if (opened.contains('message')) 'openedAt': '2026-12-25T08:30:00Z',
    'price': 'secret',
  };
  static const line = <String, Object?>{
    'id': 'pack',
    'receiptLineId': 'pack',
    'orderLineId': null,
    'productId': 'product',
    'unexpectedKind': 'unknown',
    'observedName': 'Blue chargers',
    'cartons': 2,
    'unitsPerCarton': 40,
    'totalUnits': 80,
    'condition': 'ok',
    'price': 'secret',
  };
  void check() {
    if (unavailable) throw const ApiFailure();
  }

  @override
  Future<WorkerInboxPage> fetchOfficeInbox(
    String scope, {
    String? after,
  }) async {
    await beforeInbox?.call();
    check();
    if (inboxFailure != null) throw inboxFailure!;
    return pages?[after ?? 'first'] ??
        WorkerInboxPage({
          'items': [notice, message],
          'nextCursor': null,
        });
  }

  @override
  Future<WorkerInboxItem> inboxItem(String scope, String id) async {
    check();
    if (removed.contains(id)) throw const ApiFailure(404);
    return WorkerInboxItem(id == 'notice' ? notice : {...message, 'id': id});
  }

  @override
  Future<WorkerInboxItem> openOfficeRequest(String scope, String id) async {
    check();
    if (removed.contains(id)) throw const ApiFailure(404);
    opened.add(id);
    return WorkerInboxItem(id == 'notice' ? notice : {...message, 'id': id});
  }

  @override
  Future<WorkerReview> fetchOfficeReview(String scope, String id) async {
    check();
    if (reviewFailure != null) throw reviewFailure!;
    return WorkerReview({
      'id': 'review',
      'warehouseId': _warehouse,
      'receiptId': 'receipt',
      'orderId': 'order',
      'workerId': 'worker',
      'revision': revision,
      'status': 'returned',
      'expectedLines': [],
      'actualRevisions': [
        {
          'revision': 1,
          'lines': [line],
          'cost': 'secret',
        },
      ],
      'issues': [
        {
          'id': 'issue',
          'kind': 'unknown_product',
          'status': 'returned',
          'receiptLineId': 'pack',
          'requiredEvidence': ['piece_photo', 'password'],
          'expected': {'cost': 'secret'},
        },
      ],
      'history': [
        {
          'id': 'event',
          'action': 'returned',
          'issueId': 'issue',
          'note': 'Please recount.',
          'accessToken': 'secret',
        },
      ],
      'products': [
        {
          'id': 'product',
          'nameEn': 'Charger',
          'nameCn': '充电器',
          'nameAr': 'شاحن',
          'photoUrl': 'javascript:secret',
          'price': 'secret',
        },
      ],
      'password': 'secret',
    });
  }

  @override
  Future<ReceiptAcknowledgment> fetchOfficeReceipt(
    String scope,
    WorkerReview review,
  ) async {
    await beforeReceipt?.call();
    check();
    return ReceiptAcknowledgment.fromJson({
      'id': 'receipt',
      'receiptNo': 'RCPT-001',
      'orderId': 'order',
      'warehouseId': _warehouse,
      'orderStatus': 'received',
      'stockState': 'held',
      'findings': [],
      'lines': [line],
      'approvedLines': [
        {
          'id': 'pack',
          'cartons': 2,
          'product': {
            'nameEn': 'Charger',
            'photoUrl': 'javascript:secret',
            'cost': 'secret',
          },
        },
      ],
      'cost': 'secret',
    });
  }

  @override
  Future<ReviewJson> writeOfficeReview(
    String scope,
    String id, {
    required bool reply,
    required ReviewJson command,
  }) async {
    check();
    if (!reply) {
      if (viewFailure != null) throw viewFailure!;
      viewCommands.add(command);
      return {'id': id, 'revision': revision};
    }
    if (replyFailure != null) throw replyFailure!;
    final raw = jsonEncode(command);
    replyCommands.add(raw);
    final operation = command['clientOperationId'] as String;
    if (applied.contains(operation)) return {'id': id, 'revision': revision};
    if (command['expectedRevision'] != revision) {
      throw const ApiFailure(409, 'STALE_REVIEW');
    }
    applied.add(operation);
    accepted++;
    revision++;
    if (loseResponse) {
      loseResponse = false;
      throw const ApiFailure(503);
    }
    return {'id': id, 'revision': revision};
  }
}
