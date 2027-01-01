import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/offline/office_reply_store.dart';
import 'package:drift/native.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/session_store.dart';
import 'package:worker_mobile/app/worker_app.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/features/settings/settings_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

const _config = WorkerConfig(apiBaseUrl: 'https://test.invalid/api/v1');

void main() {
  late _TestApi api;
  late SessionStore store;
  late SessionController session;
  late DateTime clock;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    api = _TestApi();
    store = SessionStore();
    clock = DateTime.utc(2026, 11, 28, 12);
    session = SessionController(
      config: _config,
      api: api,
      store: store,
      clock: () => clock,
    );
  });

  test(
    'activity and token rotation cannot extend the seven-day deadline',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      final deadline = clock.add(const Duration(days: 7));
      expect((await store.read())!.expiresAt, deadline);
      clock = clock.add(const Duration(days: 6));
      session.markActivity();
      api.expired = true;
      await session.resumed();
      expect(session.phase, SessionPhase.ready);
      expect((await store.read())!.expiresAt, deadline);
      clock = deadline;
      await session.resumed();
      expect(session.phase, SessionPhase.expired);
      expect(await store.read(), isNull);
    },
  );

  test(
    'seven-day deadline blocks cached reads before the timer and expiry purges private requests',
    () async {
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final replies = OfficeReplyStore(db);
      session.dispose();
      session = SessionController(
        config: _config,
        api: api,
        store: store,
        clock: () => clock,
        purgePrivateData: replies.purgeEditable,
      );
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      final owner = session.receivingOwnerScope!;
      await replies.requests.saveInbox(owner, [
        WorkerInboxItem({
          'id': 'message',
          'warehouseId': _config.warehouseId,
          'kind': 'message',
          'message': 'Private Office request',
          'createdAt': clock.toIso8601String(),
        }),
      ], () => session.receivingOwnerScope == owner);
      expect(await db.select(db.officeInboxCache).get(), hasLength(1));
      clock = clock.add(const Duration(days: 7));
      expect(session.receivingScope, isNull);
      expect(session.receivingOwnerScope, isNull);
      await expectLater(
        replies.requests.inbox(
          owner,
          () => session.receivingOwnerScope == owner,
        ),
        throwsA(isA<ApiFailure>()),
      );
      await session.resumed();
      expect(session.phase, SessionPhase.expired);
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
    },
  );

  test('email sign-in keeps the worker identity and installation ID', () async {
    await session.start();
    final installation = await store.deviceId();
    await session.signIn('  worker@example.test  ', 'fixture-password');
    expect(api.receivedEmail, 'worker@example.test');
    expect(api.deviceId, installation);
    expect(session.phase, SessionPhase.ready);
    expect(session.receivingOwnerScope, contains('fixture-worker'));
    expect(session.receivingOwnerScope, isNot(contains('@')));
  });

  test(
    'holds migrated receipts, replays an exact payload and applies its cursor only after refresh',
    () async {
      final receiving = _WidgetReceivingStore();
      final sync = ReceiptSyncController(session, receiving);
      addTearDown(sync.dispose);
      final order = fixtureOrder();
      final payload = <String, Object?>{
        'clientOperationId': 'stable-operation',
        'orderId': order.id,
        'warehouseId': _config.warehouseId,
        'receivedAt': '2026-11-28T10:00:00Z',
        'lines': [
          {
            'orderLineId': order.lines.single.id,
            'cartons': 2,
            'condition': 'ok',
          },
        ],
      };
      final legacy = LocalReceipt(order, payload, needsReview: true);
      receiving.pending.add(legacy);
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      await sync.sync();
      expect(api.sentReceipts, isEmpty);
      expect(receiving.cursor?.position, 0);
      api.loseFirstReceiptResponse = true;
      api.queueOffline = true;

      await sync.approve(legacy);
      await sync.sync();
      expect(receiving.pending.single.failureStatus, 0);
      expect(receiving.cursor?.position, 0);

      api.queueOffline = false;
      expect(await sync.sync(), isTrue);
      expect(api.sentReceipts, [payload, payload]);
      expect(receiving.pending, isEmpty);
      expect(receiving.synced.single.reference, 'RCPT-000001');
      expect(receiving.cursor?.position, 1);
    },
  );

  tearDown(() {
    session.dispose();
    api.close();
  });

  test(
    'refreshes an expired token once and persists the rotated pair',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      expect(session.phase, SessionPhase.ready);
      final original = (await store.read())!.credentials;
      api.expired = true;

      final verification = session.resumed();
      await session.resumed();
      await verification;

      expect(api.refreshCount, 1);
      expect(api.receivedRefreshToken, original.refreshToken);
      expect((await store.read())!.credentials.refreshToken, 'rotated-refresh');
      expect(session.warehouse?.name, 'Test Warehouse');
    },
  );

  test(
    'keeps a verified warehouse during an outage and clears a revoked session',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      api.unavailable = true;
      await session.resumed();
      expect(session.phase, SessionPhase.ready);
      expect(session.warehouse?.name, 'Test Warehouse');
      expect(await store.read(), isNotNull);

      api.unavailable = false;
      api.revoked = true;
      await session.resumed();
      expect(session.phase, SessionPhase.expired);
      expect(await store.read(), isNull);
      expect(session.warehouse, isNull);
    },
  );

  test('requires a worker and server-verified warehouse membership', () async {
    await session.start();
    api.role = 'owner';
    await session.signIn('fixture-owner', 'fixture-password');
    expect(session.issue, SessionIssue.worker);
    expect(api.warehouseChecks, 0);

    api.role = 'worker';
    api.warehouseDenied = true;
    await session.signIn('fixture-worker', 'fixture-password');
    expect(session.issue, SessionIssue.warehouse);
    expect(api.signOutCount, 2);
    expect(await store.read(), isNull);
  });

  testWidgets('shows recovery when the device secure store stops responding', (
    tester,
  ) async {
    final plugin = _StalledStorage();
    final stalled = SessionController(
      config: _config,
      api: api,
      store: SessionStore(plugin),
    );
    addTearDown(stalled.dispose);
    final restoring = stalled.start();

    await tester.pump(const Duration(seconds: 12));
    await restoring;
    expect(stalled.phase, SessionPhase.storageBlocked);
    expect(stalled.issue, SessionIssue.storage);
    expect(api.warehouseChecks, 0);

    plugin.available = true;
    await stalled.retry();
    expect(stalled.phase, SessionPhase.signedOut);
    expect(plugin.reads, 2);
  });

  test(
    'ends a seven-day session on return and keeps identity scoped to the next worker',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      final device = api.deviceId;
      session.backgrounded();
      clock = clock.add(const Duration(days: 7));
      await session.resumed();
      expect(session.phase, SessionPhase.expired);
      expect(await store.read(), isNull);
      expect(api.signOutCount, 1);

      session.dismissExpired();
      await session.signIn('second-worker', 'fixture-password');
      expect((await store.read())!.credentials.userId, 'second-worker');
      expect(api.deviceId, device);
    },
  );

  test(
    'restores a valid session and expires a stale session after restart',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');

      final restarted = SessionController(
        config: _config,
        api: api,
        store: store,
        clock: () => clock,
      );
      addTearDown(restarted.dispose);
      await restarted.start();
      expect(restarted.phase, SessionPhase.ready);

      clock = clock.add(const Duration(days: 7, minutes: 1));
      final stale = SessionController(
        config: _config,
        api: api,
        store: store,
        clock: () => clock,
      );
      addTearDown(stale.dispose);
      await stale.start();
      expect(stale.phase, SessionPhase.expired);
      expect(await store.read(), isNull);
    },
  );

  test(
    'does not restore credentials if sign-out races a token refresh',
    () async {
      await session.start();
      await session.signIn('fixture-worker', 'fixture-password');
      api.expired = true;
      api.refreshGate = Completer<void>();
      final verifying = session.resumed();
      await api.refreshStarted.future;
      final signingOut = session.signOut();
      api.refreshGate!.complete();
      await Future.wait([verifying, signingOut]);

      expect(api.refreshCount, 1);
      expect(api.signOutCount, 1);
      expect(session.phase, SessionPhase.signedOut);
      expect(await store.read(), isNull);
    },
  );

  for (final size in [const Size(320, 568), const Size(820, 1180)]) {
    testWidgets(
      'localizes the shell, signs out and remembers the language at ${size.width}px',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures();
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final receivingStore = _WidgetReceivingStore();
        await tester.pumpWidget(
          WorkerApp(config: _config, api: api, receivingStore: receivingStore),
        );
        await tester.pumpAndSettle();

        Future<void> tap(Finder target) async {
          await Scrollable.ensureVisible(
            tester.element(target),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(target);
        }

        await tap(find.text('العربية'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilledButton, 'تسجيل الدخول'),
          findsOneWidget,
        );
        expect(
          Directionality.of(
            tester.element(find.text('الهاتف أو البريد الإلكتروني')),
          ),
          TextDirection.rtl,
        );

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'fixture-worker');
        await tester.enterText(fields.at(1), 'fixture-password');
        final submit = find.widgetWithText(FilledButton, 'تسجيل الدخول');
        await tester.ensureVisible(submit);
        await tap(submit);
        await tester.pumpAndSettle();
        expect(find.text('Test Warehouse'), findsNothing);

        await tap(find.text('الاستلام'));
        await tester.pumpAndSettle();
        api.queueOffline = true;
        await tap(find.byTooltip('حاول مجددًا'));
        await tester.pumpAndSettle();
        expect(
          find.text('تُعرض الطلبات المحفوظة على هذا الجهاز.'),
          findsOneWidget,
        );
        if (size.width < 700) {
          await tester.scrollUntilVisible(
            find.text('Synthetic Supplier'),
            140,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is Scrollable &&
                        widget.axisDirection == AxisDirection.down,
                  ),
                )
                .first,
          );
          await tester.pumpAndSettle();
        }
        await tap(find.text('Synthetic Supplier'));
        await tester.pumpAndSettle();
        await tap(
          find.descendant(
            of: find.byType(ReceiptDraftScreen),
            matching: find.text('Paper boxes'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, '5');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        final receivingStrings = WorkerStrings.of(
          tester.element(find.byType(ReceiptDraftScreen)),
        );
        await tap(
          find.widgetWithText(
            FilledButton,
            receivingStrings.receivingSaveProduct,
          ),
        );
        await tester.pumpAndSettle();
        expect(receivingStore.drafts.values.single.cartons, {'line-one': 5});
        if (size.width < 700) {
          await tap(find.byType(BackButton));
          await tester.pumpAndSettle();
        }
        await tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tap(find.text('الإعدادات'));
        await tester.pumpAndSettle();
        await tap(find.text('简体中文'));
        await tester.pumpAndSettle();
        final settings = tester.element(find.byType(SettingsScreen));
        expect(Localizations.localeOf(settings).languageCode, 'zh');
        expect(Directionality.of(settings), TextDirection.ltr);

        final signOut = find.text('退出登录');
        if (signOut.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            signOut,
            130,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
        }
        await tap(signOut);
        await tester.pumpAndSettle();
        expect(find.text('将删除 1 份草稿'), findsOneWidget);
        await tap(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('退出登录'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TextFormField), findsNWidgets(2));
        expect(api.signOutCount, 1);
        expect(receivingStore.drafts, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          WorkerApp(config: _config, api: api, receivingStore: receivingStore),
        );
        await tester.pumpAndSettle();
        expect(find.text('手机号或邮箱'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

class _WidgetReceivingStore implements ReceivingStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  List<WorkerOrder> orders = [];
  final drafts = <String, ReceiptDraft>{};
  final pending = <LocalReceipt>[];
  final synced = <LocalReceipt>[];
  ReceivingCursor? cursor;
  @override
  Future<({int orders, int receipts})> homeCounts(
    String scope,
    String ownerScope,
  ) async => (orders: orders.length, receipts: pending.length);
  @override
  Future<ReceiptDraft?> saveNote(
    String scope,
    String ownerScope,
    WorkerOrder order,
    String note,
    bool Function() active,
  ) async {
    if (!active()) return null;
    final previous = drafts[order.id];
    return drafts[order.id] = ReceiptDraft(
      previous?.id ?? 'draft',
      order,
      previous?.cartons ?? {},
      details: previous?.details ?? {},
      workerNote: note,
    );
  }

  @override
  Future<ReceiptDraft?> saveUnexpected(
    String scope,
    String ownerScope,
    WorkerOrder order,
    List<UnexpectedReceiptItem> items,
    bool Function() active,
  ) async {
    if (!active()) return null;
    final previous = drafts[order.id];
    return drafts[order.id] = ReceiptDraft(
      previous?.id ?? 'draft',
      order,
      previous?.cartons ?? {},
      details: previous?.details ?? {},
      workerNote: previous?.workerNote ?? '',
      unexpected: items,
    );
  }

  @override
  Future<List<LocalReceipt>> pendingReceipts(String ownerScope) async =>
      List.of(pending);

  @override
  Future<List<LocalReceipt>> receiptHistory(String ownerScope) async => [
    ...pending,
    ...synced,
  ];

  @override
  Future<ReceivingCursor?> readCursor(String scope) async => cursor;

  @override
  Future<void> applyChangePage(
    String scope,
    String cursorScope,
    int position,
    List<WorkerOrder>? orders,
    bool Function() active,
  ) async {
    if (!active()) return;
    if (orders != null) await replaceQueue(scope, orders, active);
    cursor = ReceivingCursor(
      scope: cursorScope,
      position: position,
      checkedAt: DateTime.now(),
    );
  }

  @override
  Future<void> approveReceipt(
    String owner,
    String operationId,
    bool Function() active,
  ) async {
    if (!active()) return;
    final index = pending.indexWhere((row) => row.operationId == operationId);
    if (index < 0) return;
    final row = pending[index];
    pending[index] = LocalReceipt(row.order, row.payload);
  }

  @override
  Future<void> failReceipt(
    String owner,
    String operationId,
    int status,
    bool retryable,
    bool Function() active,
  ) async {
    if (!active()) return;
    final index = pending.indexWhere((row) => row.operationId == operationId);
    final row = pending[index];
    pending[index] = LocalReceipt(
      row.order,
      row.payload,
      failureStatus: status,
      retryable: retryable,
    );
  }

  @override
  Future<void> acceptReceipt(
    String scope,
    String owner,
    String operationId,
    ReceiptAcknowledgment acknowledgment,
    bool Function() active,
  ) async {
    if (!active()) return;
    final index = pending.indexWhere((row) => row.operationId == operationId);
    final row = pending.removeAt(index);
    synced.add(
      LocalReceipt(row.order, row.payload, acknowledgment: acknowledgment),
    );
  }

  @override
  Future<void> close() async {}

  @override
  Future<int> countDrafts(String scope) async => drafts.length;

  @override
  Future<void> purge() async {
    orders = [];
    drafts.clear();
  }

  @override
  Future<CachedReceiving> read(String scope, {String? ownerScope}) async =>
      CachedReceiving(orders, Map.of(drafts));

  @override
  Future<void> replaceQueue(
    String scope,
    List<WorkerOrder> orders,
    bool Function() active,
  ) async {
    if (active()) this.orders = orders;
  }

  @override
  Future<ReceiptDraft?> saveCartons(
    String scope,
    WorkerOrder order,
    WorkerOrderLine line,
    int cartons,
    bool Function() active, {
    String? ownerScope,
  }) async {
    if (!active()) return null;
    final draft = ReceiptDraft('draft', order, {line.id: cartons});
    drafts[order.id] = draft;
    return draft;
  }

  @override
  Future<ReceiptDraft?> saveDetails(
    String scope,
    String ownerScope,
    WorkerOrder order,
    WorkerOrderLine line,
    ReceiptLineDetails details,
    bool Function() active,
  ) async => drafts[order.id] = ReceiptDraft(
    'draft',
    order,
    {
      ...?drafts[order.id]?.cartons,
      line.id: details.packs.fold<int>(0, (sum, pack) => sum + pack.cartons),
    },
    details: {...?drafts[order.id]?.details, line.id: details},
    workerNote: drafts[order.id]?.workerNote ?? '',
    unexpected: drafts[order.id]?.unexpected ?? const [],
  );

  @override
  Future<LocalReceipt?> confirm(
    String scope,
    String ownerScope,
    String warehouseId,
    WorkerOrder order,
    bool Function() active,
  ) async => throw UnimplementedError();
}

class _StalledStorage extends FlutterSecureStorage {
  bool available = false;
  int reads = 0;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) {
    reads++;
    return available ? Future.value(null) : Completer<String?>().future;
  }
}

class _TestApi extends WorkerApi {
  _TestApi() : super(_config.apiUri);

  bool expired = false;
  bool unavailable = false;
  bool queueOffline = false;
  bool revoked = false;
  bool warehouseDenied = false;
  bool loseFirstReceiptResponse = false;
  bool hasReceiptChange = false;
  final sentReceipts = <Map<String, Object?>>[];
  String role = 'worker';
  String? deviceId;
  String? receivedEmail;
  String? receivedRefreshToken;
  int refreshCount = 0;
  int signOutCount = 0;
  int warehouseChecks = 0;
  Completer<void>? refreshGate;
  final refreshStarted = Completer<void>();
  String _id = 'fixture-worker';

  Credentials _credentials(String prefix) => Credentials.fromJson({
    'accessToken': '$prefix-access',
    'refreshToken': '$prefix-refresh',
    'sessionId': 'session-$_id',
    'user': {'id': _id, 'role': role, 'tenantId': 'fixture-tenant'},
  });

  @override
  Future<Credentials> signIn({
    required String phone,
    required String password,
    required String deviceId,
    required String tenantId,
  }) async {
    this.deviceId = deviceId;
    _id = phone;
    return _credentials('initial');
  }

  @override
  Future<Credentials> signInWithEmail({
    required String email,
    required String password,
    required String deviceId,
    required String tenantId,
  }) async {
    receivedEmail = email;
    return signIn(
      phone: 'fixture-worker',
      password: password,
      deviceId: deviceId,
      tenantId: tenantId,
    );
  }

  @override
  Future<Credentials> refresh(String refreshToken) async {
    receivedRefreshToken = refreshToken;
    refreshCount++;
    if (!refreshStarted.isCompleted) refreshStarted.complete();
    if (refreshGate != null) await refreshGate!.future;
    if (revoked) throw const ApiFailure(401);
    expired = false;
    return _credentials('rotated');
  }

  @override
  Future<Warehouse> getWarehouse(String id, String accessToken) async {
    warehouseChecks++;
    if (unavailable) throw const ApiFailure(503);
    if (expired || revoked) throw const ApiFailure(401);
    if (warehouseDenied) throw const ApiFailure(403);
    return Warehouse.fromJson({
      'id': id,
      'tenantId': 'fixture-tenant',
      'name': 'Test Warehouse',
    });
  }

  @override
  Future<ReceivingChangePage> pullReceiving(
    String warehouseId,
    int cursor,
    String accessToken,
  ) async => ReceivingChangePage.fromJson({
    'cursor': hasReceiptChange ? 1 : cursor,
    'changes': hasReceiptChange && cursor == 0
        ? [
            {'seq': 1},
          ]
        : [],
  }, cursor);

  @override
  Future<ReceiptPushResult> pushReceipt(
    Map<String, Object?> payload,
    String accessToken,
  ) async {
    sentReceipts.add(payload);
    hasReceiptChange = true;
    if (loseFirstReceiptResponse && sentReceipts.length == 1) {
      throw const ApiFailure();
    }
    return ReceiptPushResult.accepted(
      ReceiptAcknowledgment.fromJson({
        'id': 'server-receipt',
        'receiptNo': 'RCPT-000001',
        'orderId': payload['orderId'],
        'warehouseId': payload['warehouseId'],
        'orderStatus': 'partly_received',
        'findings': [],
        'lines': payload['lines'],
      }),
    );
  }

  @override
  Future<List<WorkerOrder>> getReceivingQueue(
    String warehouseId,
    String accessToken,
  ) async {
    if (queueOffline) throw const ApiFailure();
    return [fixtureOrder()];
  }

  @override
  Future<void> signOut(String accessToken) async {
    signOutCount++;
  }
}
