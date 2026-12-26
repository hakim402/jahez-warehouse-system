import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/session_store.dart';
import 'package:worker_mobile/app/worker_config.dart';

const config = WorkerConfig(apiBaseUrl: 'https://test.invalid/api/v1');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const keyChannel = MethodChannel('online.jahez.worker/quick-pin');
  late _PinApi api;
  late SessionStore store;
  late SessionController session;
  late DateTime now;
  var purgeCount = 0;

  SessionController controller() => SessionController(
    config: config,
    api: api,
    store: store,
    clock: () => now,
    purgePrivateData: () async {
      purgeCount++;
    },
  );

  Future<void> restart() async {
    session.dispose();
    session = controller();
    await session.start();
  }

  Future<void> enroll() async {
    await session.start();
    await session.signIn('worker@example.test', 'fixture-password');
    expect(await session.updateQuickPin('246810'), isFalse);
    expect(
      await session.verifyQuickPinPassword('', 'fixture-password'),
      isTrue,
    );
    expect(await session.updateQuickPin('246810'), isTrue);
    expect(api.revokedTokens, ['token-2']);
  }

  setUp(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(keyChannel, (
      call,
    ) async {
      expect(call.method, 'derive');
      final arguments = call.arguments as Map<Object?, Object?>;
      expect(arguments['rounds'], 600000);
      final salt = arguments['salt'] as Uint8List;
      expect(salt, hasLength(16));
      // Test the session transitions with a deterministic platform-channel double.
      return SHA256Digest().process(
        Uint8List.fromList([
          ...salt,
          ...utf8.encode(arguments['pin'] as String),
        ]),
      );
    });
    FlutterSecureStorage.setMockInitialValues({});
    api = _PinApi();
    store = SessionStore();
    now = DateTime.utc(2026, 12, 26);
    purgeCount = 0;
    session = controller();
  });

  tearDown(() {
    session.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(keyChannel, null);
  });

  test(
    'Quick PIN seals credentials and preserves the scope and original deadline',
    () async {
      await enroll();
      final scope = session.receivingScope;
      final deadline = now.add(SessionController.sessionLifetime);
      final raw = await const FlutterSecureStorage().read(
        key: 'worker.session.v1',
      );
      expect(raw, isNot(contains('token-1')));
      expect(raw, isNot(contains('246810')));
      expect(raw, isNot(contains('fixture-password')));
      now = now.add(SessionController.pinIdleLimit);
      await session.resumed();
      expect(session.phase, SessionPhase.locked);
      expect(session.receivingScope, isNull);
      expect(purgeCount, 1);
      await restart();
      expect(session.phase, SessionPhase.locked);
      api.offline = true;
      expect(await session.unlockQuickPin('246810'), PinUnlockResult.unlocked);
      expect(session.phase, SessionPhase.ready);
      expect(session.receivingScope, scope);
      expect((await store.readForStartup()).locked!.expiresAt, deadline);
      now = deadline;
      await restart();
      expect(session.phase, SessionPhase.expired);
      expect((await store.readForStartup()).locked, isNull);
    },
  );

  test('the five-attempt PIN budget survives a process restart', () async {
    await enroll();
    session.lockQuickPin();

    for (var attempt = 1; attempt <= 5; attempt++) {
      expect(
        await session.unlockQuickPin('135790'),
        attempt == 5
            ? PinUnlockResult.passwordRequired
            : PinUnlockResult.incorrect,
      );
      expect(session.pinAttemptsRemaining, 5 - attempt);
      if (attempt == 2) await restart();
    }
    await restart();
    expect(
      await session.unlockQuickPin('246810'),
      PinUnlockResult.passwordRequired,
    );
    expect(session.receivingScope, isNull);
    await session.signOut();
    expect(session.phase, SessionPhase.signedOut);
    expect((await store.readForStartup()).locked, isNull);
  });

  test('server revocation rejects an otherwise correct PIN', () async {
    await enroll();
    await restart();
    api.revoked = true;
    await session.unlockQuickPin('246810');
    expect(session.phase, SessionPhase.expired);
    expect(session.receivingScope, isNull);
    expect((await store.readForStartup()).locked, isNull);
  });

  test('turning Quick PIN off requires fresh password verification', () async {
    await enroll();
    expect(await session.updateQuickPin(null), isFalse);
    expect(await session.verifyQuickPinPassword('', 'wrong'), isFalse);
    expect(
      await session.verifyQuickPinPassword('', 'fixture-password'),
      isTrue,
    );
    expect(await session.updateQuickPin(null), isTrue);
    await restart();
    expect(session.phase, SessionPhase.ready);
    expect(session.hasQuickPin, isFalse);
  });
}

class _PinApi extends WorkerApi {
  _PinApi() : super(config.apiUri);

  int loginCount = 0;
  bool offline = false;
  bool revoked = false;
  final revokedTokens = <String>[];

  @override
  Future<Credentials> signInWithEmail({
    required String email,
    required String password,
    required String deviceId,
    required String tenantId,
  }) async {
    if (password != 'fixture-password') throw const ApiFailure(401);
    final id = ++loginCount;
    return Credentials.fromJson({
      'accessToken': 'token-$id',
      'refreshToken': 'refresh-$id',
      'sessionId': 'session-$id',
      'user': {'id': 'worker', 'role': 'worker', 'tenantId': 'tenant'},
    });
  }

  @override
  Future<void> signOut(String accessToken) async {
    revokedTokens.add(accessToken);
  }

  @override
  Future<Credentials> refresh(String refreshToken) async {
    throw const ApiFailure(401);
  }

  @override
  Future<Warehouse> getWarehouse(String id, String accessToken) async {
    if (revoked) throw const ApiFailure(401);
    if (offline) throw const ApiFailure(503);
    return Warehouse.fromJson({
      'id': id,
      'tenantId': 'tenant',
      'name': 'Fixture',
    });
  }
}
