import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/session_store.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/features/office_requests/office_inbox_screen.dart';
import 'package:worker_mobile/features/office_requests/office_requests.dart';
import 'package:worker_mobile/features/office_requests/worker_alerts.dart';
import 'package:worker_mobile/features/office_requests/office_request_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/office_reply_store.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/dispatch_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('New lasts until exactly 24 hours after the first view', () {
    final viewed = DateTime.utc(2026, 12, 30, 10);
    final item = WorkerInboxItem({
      'id': 'new-window',
      'warehouseId': 'warehouse',
      'kind': 'message',
      'createdAt': '2026-01-01T00:00:00Z',
      'openedAt': viewed.toIso8601String(),
    });
    expect(
      item.isNewAt(viewed.add(const Duration(hours: 23, minutes: 59))),
      isTrue,
    );
    expect(item.isNewAt(viewed.add(const Duration(hours: 24))), isFalse);
    expect(item.isNewAt(viewed.add(const Duration(days: 2))), isFalse);
    final restored = WorkerInboxItem(item.toJson());
    expect(restored.newUntil, item.newUntil);
    expect(restored.isNewAt(viewed.add(const Duration(hours: 24))), isFalse);
    final unopened = WorkerInboxItem({...item.toJson(), 'openedAt': null});
    expect(unopened.isNewAt(viewed.add(const Duration(days: 365))), isTrue);
  });

  testWidgets('opens and marks a direct message read in the narrow inbox', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = _MessageSession();
    final db = WorkerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final requests = OfficeRequests(session, OfficeReplyStore(db));
    addTearDown(requests.dispose);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        locale: const Locale('ar'),
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: OfficeInboxScreen(requests: requests),
      ),
    );
    await tester.pumpAndSettle();
    final inboxStrings = WorkerStrings.of(
      tester.element(find.byType(OfficeInboxScreen)),
    );
    await tester.tap(find.text(inboxStrings.officeAll));
    await tester.pumpAndSettle();
    expect(find.text('Warehouse message'), findsOneWidget);
    expect(find.text('Please confirm the delivery time.'), findsNothing);
    await tester.tap(find.text('Warehouse message'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Please confirm the delivery time.'), findsOneWidget);
    expect(requests.items['direct']!.opened, isTrue);
    expect(tester.takeException(), isNull);
    final strings = WorkerStrings.of(
      tester.element(find.byType(OfficeInboxScreen)),
    );
    await tester.tap(
      find.text(
        MaterialLocalizations.of(
          tester.element(find.byType(BottomSheet)),
        ).closeButtonLabel,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.officeUnread));
    await tester.pumpAndSettle();
    expect(find.text('Warehouse message'), findsNothing);
    expect(find.text(strings.workflowInboxCaughtUp), findsOneWidget);
    await tester.ensureVisible(find.text(strings.workflowInboxShowAll));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.workflowInboxShowAll));
    await tester.pumpAndSettle();
    expect(find.text('Warehouse message'), findsOneWidget);
  });

  testWidgets('returning from a receipt refreshes its inbox preview', (
    tester,
  ) async {
    final session = _ReviewScreenSession();
    final db = WorkerDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final requests = OfficeRequests(session, OfficeReplyStore(db));
    addTearDown(requests.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: OfficeInboxScreen(requests: requests),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm carton packing'));
    await tester.pumpAndSettle();
    expect(find.byType(OfficeRequestScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OfficeInboxScreen), findsOneWidget);
    expect(find.text('Confirm carton packing'), findsOneWidget);
    expect(session.opened, isTrue);
    expect(tester.takeException(), isNull);
  });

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
      DROP TABLE office_inbox_cache;
      DROP TABLE office_inbox_states;
      DROP TABLE office_review_cache;
      DROP TABLE office_acknowledgments;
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

      final (review, receipt) = await requests.detail(item.reviewId!);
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
      await requests.replayPending(() => false);
      expect(fixture.replies, hasLength(2));
      await Future.wait([
        requests.replayPending(() => true),
        requests.send(key, command),
      ]);
      expect(fixture.replies, hasLength(3));
      expect(await drafts.read(key), isNull);
      expect(fixture.replies[1], fixture.replies[2]);
      expect(fixture.accepted, 1);
      expect((await requests.detail(review.id)).$1.status, 'under_review');

      final direct = (await requests.resolveAlert('direct-message'))!;
      expect(direct.isMessage, isTrue);
      expect(direct.reviewId, isNull);
      expect(direct.subject, 'Check the arriving cartons');
      expect(direct.message, 'Please report the arrival time.');
      expect(direct.senderName, 'Sara');
      final history = [...fixture.actions];
      await requests.open(direct);
      expect(requests.items[direct.id]!.opened, isTrue);
      expect(fixture.actions, [...history, 'message-open']);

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
  for (final provider in ['apns', 'xiaomi']) {
    test(
      '$provider rotation, denial, authenticated taps and reconnect catch-up',
      () => HttpOverrides.runWithHttpOverrides(() async {
        FlutterSecureStorage.setMockInitialValues({
          'worker.device.v1': 'legacy-device',
        });
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final fixture = _OfficeFixture();
        final sockets = <WebSocket>[];
        server.listen((request) async {
          if (request.uri.path != '/socket.io/') return fixture.route(request);
          final socket = await WebSocketTransformer.upgrade(request);
          sockets.add(socket);
          socket.add(
            '0{"sid":"synthetic","upgrades":[],"pingInterval":30000,"pingTimeout":20000}',
          );
          socket.listen((packet) {
            if (packet is String && packet.startsWith('40')) {
              expect(jsonDecode(packet.substring(2)), {
                'token': 'access-${fixture.user}',
              });
              socket.add('40{"sid":"worker"}');
            }
          });
        });
        final base = Uri.parse('http://127.0.0.1:${server.port}');
        final api = WorkerApi(base);
        addTearDown(api.close);
        final session = SessionController(
          config: _LoopbackConfig(base),
          api: api,
          store: SessionStore(),
          onSessionEnded: WorkerAlerts.clearDevice,
        );
        addTearDown(session.dispose);
        final db = WorkerDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final drafts = OfficeReplyStore(db);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var permission = 'unasked';
        var token = 'token-a';
        String? tap = _notificationId;
        var clears = 0;
        final presented = <Map>[];
        var soundPreference = true;
        messenger.setMockMethodCallHandler(WorkerAlerts.channel, (call) async {
          if (call.method == 'takeTap') {
            final id = tap;
            tap = null;
            return id;
          }
          if (call.method == 'clear') {
            clears++;
            return null;
          }
          if (call.method == 'configure') return {'sound': soundPreference};
          if (call.method == 'sound') {
            soundPreference = (call.arguments as Map)['enabled'] as bool;
            return null;
          }
          if (call.method == 'present') {
            presented.add(call.arguments as Map);
            return null;
          }
          expect(call.method, 'register');
          if ((call.arguments as Map)['ask'] == true &&
              permission == 'unasked') {
            permission = 'allowed';
          }
          return {
            'permission': permission,
            if (permission == 'allowed') 'token': token,
          };
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(WorkerAlerts.channel, null),
        );
        Future<void> signal(String name) async {
          final done = Completer<void>();
          await messenger.handlePlatformMessage(
            WorkerAlerts.channel.name,
            const StandardMethodCodec().encodeMethodCall(MethodCall(name)),
            (_) => done.complete(),
          );
          await done.future;
        }

        await session.start();
        await session.signIn('worker-a', 'test');
        final installation = fixture.installations.single;
        expect(
          installation,
          matches(
            RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
            ),
          ),
        );
        final requests = OfficeRequests(session, drafts);
        addTearDown(requests.dispose);
        final taps = <String?>[];
        final receivingTaps = <String>[];
        final alerts = WorkerAlerts(
          requests,
          taps.add,
          provider: provider,
          onReceiving: (id) async => receivingTaps.add(id),
        );
        alerts.start();
        await _until(
          () => alerts.permission == 'allowed' && fixture.inboxReads > 0,
        );
        expect(taps, [_notificationId]);
        final item = await requests.resolveAlert(taps.single!);
        expect([item?.reviewId, item?.issueId], ['review', 'issue']);
        expect(fixture.actions, isEmpty);
        expect(await requests.resolveAlert('another-warehouse'), isNull);
        await expectLater(
          requests.resolveAlert('expired'),
          throwsA(isA<ApiFailure>()),
        );
        await alerts.refresh(ask: true);
        expect(fixture.bindings.single, {
          'provider': provider,
          'installationId': installation,
          'target': {'token': 'token-a', 'sound': true},
        });
        await alerts.refresh();
        expect(fixture.bindings, hasLength(1));
        token = 'token-b';
        await signal('tokenChanged');
        expect(fixture.bindings.last['target'], {
          'token': 'token-b',
          'sound': true,
        });
        expect(presented, isEmpty); // Historical inbox restoration is silent.
        await alerts.setSound(false);
        expect(alerts.sound, isFalse);
        expect((fixture.bindings.last['target'] as Map)['sound'], isFalse);
        await alerts.setSound(true);
        expect(alerts.sound, isTrue);
        final newItem = WorkerInboxItem({
          'id': 'new-office',
          'kind': 'returned',
          'warehouseId': _warehouse,
          'reviewId': 'review',
          'createdAt':
              '2026-12-18T08:32:01Z', // Server clock can lag the phone.
        });
        requests.items[newItem.id] = newItem;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        requests.notifyListeners();
        await _until(() => presented.length == 1);
        expect(presented.single['sound'], isTrue);
        expect(presented.single['owner'], requests.owner);
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        requests.notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(presented, hasLength(1));
        permission = 'denied';
        await alerts.refresh();
        expect(fixture.unbinds.last, provider);
        final before = fixture.inboxReads;
        sockets.last.add(
          '42["staff.inbox",{"notificationId":"$_notificationId"}]',
        );
        await _until(() => fixture.inboxReads > before);
        expect(requests.items.keys, contains('notification'));
        final reads = fixture.inboxReads;
        await sockets.last.close();
        await _until(() => sockets.length == 2 && fixture.inboxReads > reads);
        alerts.foreground(false);
        final onResume = fixture.inboxReads;
        alerts.foreground(true);
        await _until(
          () => fixture.inboxReads > onResume && sockets.length == 3,
        );
        tap = 'order:$_notificationId';
        await signal('tap');
        expect(receivingTaps, [_notificationId]);
        tap = 'invalid';
        await signal('tap');
        expect(taps.last, isNull);
        fixture.revoked = true;
        await alerts.refresh();
        await _until(() => session.phase == SessionPhase.expired);
        expect(clears, 1);
        expect(requests.active, isFalse);
        alerts.dispose();
        fixture.revoked = false;
        session.dismissExpired();
        await session.signIn('worker-b', 'test');
        expect(fixture.installations, [installation, installation]);
        expect(session.pushInstallationId, installation);
        expect(
          (await session.fetchOfficeInbox(session.receivingScope!)).items,
          isNotEmpty,
        );
        await session.signOut();
        expect(clears, 2);
      }, _LocalHttpOverrides()),
    );
  }

  test(
    'revocation during automatic replay quarantines pending work until the same worker signs in',
    () => HttpOverrides.runWithHttpOverrides(() async {
      FlutterSecureStorage.setMockInitialValues({});
      final directory = await Directory.systemTemp.createTemp('reply-session');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final fixture = _OfficeFixture();
      server.listen(fixture.route);
      final api = WorkerApi(Uri.parse('http://127.0.0.1:${server.port}'));
      addTearDown(api.close);
      var db = WorkerDatabase(NativeDatabase(file));
      var drafts = OfficeReplyStore(db);
      SessionController controller() => SessionController(
        config: _config,
        api: api,
        store: SessionStore(),
        purgePrivateData: () async {
          await ReceivingStore(db).purge();
          await DispatchStore(db).purge();
          await drafts.purgeEditable();
        },
      );
      var session = controller();
      await session.start();
      await session.signIn('worker-a', 'test');
      var requests = OfficeRequests(session, drafts);
      final key = requests.key('review', 'issue');
      final editable = requests.key('review', 'editable');
      final photoStore = ReceiptPhotoStore(db);
      await photoStore.addReviewEvidence(
        owner: key.owner,
        receiptId: 'receipt',
        entityId: 'pack-b',
        orderLineId: 'line',
        kind: ReceiptPhotoKind.damage,
        jpeg: Uint8List.fromList([1, 2, 3]),
        active: () => true,
      );
      final photoId = (await photoStore.list(key.owner)).single.id;
      const draft = <String, Object?>{'note': 'counted', 'edits': {}};
      await drafts.save(editable, 5, draft);
      await drafts.save(key, 5, draft);
      final command = await drafts.freeze(key, 5, 'counted', []);
      expect(await drafts.countEditable(key.owner), 1);
      await requests.replayPending(() => true);
      expect((await drafts.read(key))?.outgoing, command);
      expect(fixture.accepted, 1);

      requests.dispose();
      session.dispose();
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      addTearDown(db.close);
      drafts = OfficeReplyStore(db);
      session = controller();
      addTearDown(session.dispose);
      await session.start();
      requests = OfficeRequests(session, drafts);
      addTearDown(requests.dispose);
      expect(requests.owner, key.owner);
      expect((await drafts.read(editable))?.draft, jsonEncode(draft));
      fixture.revoked = true;
      await requests.replayPending(() => true);
      expect(session.phase, SessionPhase.expired);
      expect(await drafts.read(editable), isNull);
      expect((await drafts.read(key))?.outgoing, command);
      fixture.revoked = false;
      session.dismissExpired();
      await session.signIn('worker-b', 'test');
      final peer = OfficeRequests(session, drafts);
      addTearDown(peer.dispose);
      expect(await drafts.pending(peer.owner), isEmpty);
      final photos = ReceiptPhotoStore(db);
      expect(await photos.list(peer.owner), isEmpty);
      expect(await photos.bytes(peer.owner, photoId), isNull);
      await peer.replayPending(() => true);
      await expectLater(peer.send(key, command), throwsA(isA<ApiFailure>()));
      expect(fixture.replies, hasLength(1));
      await session.signOut();
      await session.signIn('worker-a', 'test');
      final original = OfficeRequests(session, drafts);
      addTearDown(original.dispose);
      await original.replayPending(() => true);
      expect(fixture.replies, [command, command]);
      expect(fixture.accepted, 1);
      expect(await drafts.read(key), isNull);
      expect(await photos.bytes(original.owner, photoId), [1, 2, 3]);
      final pendingEvidence = (await photos.list(original.owner)).single;
      expect(pendingEvidence.entityId, 'pack-b');
      expect(pendingEvidence.reviewReceiptId, 'receipt');

      final oldScope = session.receivingScope!;
      final started = Completer<void>();
      final resume = Completer<void>();
      fixture.beforeInboxResponse = () async {
        started.complete();
        await resume.future;
      };
      final lateResponse = session.fetchOfficeInbox(oldScope);
      await started.future;
      await session.signOut();
      await session.signIn('worker-b', 'test');
      final denied = expectLater(lateResponse, throwsA(isA<ApiFailure>()));
      resume.complete();
      await denied;
      expect(session.phase, SessionPhase.ready);
      expect(session.receivingOwnerScope, peer.owner);
    }, _LocalHttpOverrides()),
  );
}

const _notificationId = '2df0ec6b-a1eb-4aac-997f-07c88adc6ff1';

class _LoopbackConfig extends WorkerConfig {
  _LoopbackConfig(this.base);
  final Uri base;
  @override
  Uri get apiUri => base;
}

Future<void> _until(bool Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) fail('Expected event did not arrive');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

const _config = WorkerConfig(apiBaseUrl: 'https://test.invalid');
const _warehouse = WorkerConfig.yiwuWarehouseId;

class _MessageSession extends Fake implements SessionController {
  bool opened = false;
  @override
  String get receivingScope => 'session';
  @override
  String get receivingOwnerScope => 'owner';
  @override
  WorkerConfig get config => _config;
  @override
  Warehouse? get warehouse => null;

  ReviewJson get message => {
    'id': 'direct',
    'warehouseId': _warehouse,
    'kind': 'message',
    'subject': 'Warehouse message',
    'message': 'Please confirm the delivery time.',
    'senderName': 'Sara',
    'createdAt': '2026-12-18T08:32:00Z',
    if (opened) 'openedAt': '2026-12-18T08:33:00Z',
  };

  @override
  Future<WorkerInboxPage> fetchOfficeInbox(
    String scope, {
    String? after,
  }) async => WorkerInboxPage({
    'items': [message],
    'nextCursor': null,
  });

  @override
  Future<WorkerInboxItem> openOfficeRequest(String scope, String id) async {
    expect(id, 'direct');
    opened = true;
    return WorkerInboxItem(message);
  }
}

class _ReviewScreenSession extends _MessageSession {
  ReviewJson get item => {
    'id': 'review-notice',
    'warehouseId': _warehouse,
    'reviewId': 'review',
    'issueId': 'packing',
    'kind': 'returned',
    'createdAt': '2026-12-18T08:32:00Z',
    if (opened) 'openedAt': '2026-12-18T08:33:00Z',
  };

  @override
  Future<WorkerInboxPage> fetchOfficeInbox(
    String scope, {
    String? after,
  }) async => WorkerInboxPage({
    'items': [item],
    'nextCursor': null,
  });

  @override
  Future<WorkerInboxItem> openOfficeRequest(String scope, String id) async {
    expect(id, 'review-notice');
    opened = true;
    return WorkerInboxItem(item);
  }

  @override
  Future<WorkerReview> fetchOfficeReview(String scope, String id) async =>
      WorkerReview({
        'id': 'review',
        'warehouseId': _warehouse,
        'receiptId': 'receipt',
        'orderId': 'order',
        'workerId': 'worker-a',
        'revision': 2,
        'status': 'returned',
        'viewedAt': '2026-12-18T08:33:00Z',
        'expectedLines': [
          {
            'orderLineId': 'line',
            'cartons': 10,
            'unitsPerCarton': 40,
            'totalUnits': 400,
          },
        ],
        'actualRevisions': [
          {'revision': 2, 'lines': _OfficeFixture._lines},
        ],
        'issues': [
          {
            'id': 'packing',
            'kind': 'packing',
            'status': 'returned',
            'viewedAt': '2026-12-18T08:33:00Z',
          },
        ],
        'history': [],
      });

  @override
  Future<ReceiptAcknowledgment> fetchOfficeReceipt(
    String scope,
    WorkerReview review,
  ) async => ReceiptAcknowledgment.fromJson({
    'id': 'receipt',
    'receiptNo': 'RCPT-000001',
    'orderId': 'order',
    'warehouseId': _warehouse,
    'orderStatus': 'received',
    'stockState': 'held',
    'findings': [],
    'lines': _OfficeFixture._lines,
  });
}

class _OfficeFixture {
  final actions = <String>[];
  final replies = <String>[];
  Future<void> Function()? beforeInboxResponse;
  var revoked = false;
  var user = 'worker-a';
  var logins = 0;
  var inboxReads = 0;
  final installations = <String>[];
  final bindings = <Map>[];
  final unbinds = <String>[];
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
    if (path != '/auth/login' && path != '/auth/refresh') {
      expect(request.headers.value('authorization'), 'Bearer access-$user');
    }
    Object? body;
    if (path == '/auth/login') {
      final login = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      user = login['phone'] as String;
      installations.add(login['deviceId'] as String);
      body = {
        'user': {'id': user, 'tenantId': 'tenant', 'role': 'worker'},
        'sessionId': 'session-${++logins}',
        'accessToken': 'access-$user',
        'refreshToken': 'refresh',
      };
    } else if (revoked) {
      await request.drain<void>();
      response.statusCode = 401;
    } else if (path == '/auth/logout') {
      await request.drain<void>();
      response.statusCode = 204;
    } else if (path == '/warehouses/$_warehouse') {
      body = {'id': _warehouse, 'tenantId': 'tenant', 'name': 'Yiwu Warehouse'};
    } else if (path == '/staff/push' && request.method == 'GET') {
      body = {'apns': true, 'xiaomi': true};
    } else if (path == '/staff/push' && request.method == 'PUT') {
      final binding =
          jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      bindings.add(binding);
      body = {
        'provider': binding['provider'],
        'installationId': binding['installationId'],
      };
    } else if (path.startsWith('/staff/push/') && request.method == 'DELETE') {
      unbinds.add(request.uri.pathSegments.last);
      response.statusCode = 204;
    } else if (path == '/staff/inbox/direct-message' ||
        path == '/staff/inbox/direct-message/open') {
      expect(request.uri.queryParameters['includeMessages'], '1');
      if (request.method == 'PATCH') actions.add('message-open');
      body = {
        'id': 'direct-message',
        'kind': 'message',
        'warehouseId': _warehouse,
        'reviewId': null,
        'subject': 'Check the arriving cartons',
        'message': 'Please report the arrival time.',
        'senderName': 'Sara',
        'createdAt': '2026-12-18T08:32:00Z',
        if (actions.contains('message-open'))
          'openedAt': '2026-12-18T08:41:00Z',
      };
    } else if (path == '/staff/inbox/$_notificationId') {
      body = _item(_notificationId);
    } else if (path == '/staff/inbox/another-warehouse') {
      body = _item('another-warehouse', warehouse: 'another');
    } else if (path == '/staff/inbox') {
      inboxReads++;
      await beforeInboxResponse?.call();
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
