import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pointycastle/api.dart' show InvalidCipherTextException;

import '../../api/dispatch.dart';
import '../../api/worker_api.dart';
import '../../api/delivery_note_status.dart';
import '../../api/receipt_sync.dart';
import '../../api/receipt_evidence.dart';
import '../../api/stock_age.dart';
import '../../api/stock_movement.dart';
import '../../api/worker_order.dart';
import '../../api/worker_review.dart';
import '../worker_config.dart';
import 'quick_pin_secret.dart';
import 'session_store.dart';

enum SessionPhase {
  starting,
  signedOut,
  signingIn,
  checking,
  blocked,
  ready,
  locked,
  expired,
  signingOut,
  storageBlocked,
}

enum SessionIssue {
  configuration,
  credentials,
  company,
  worker,
  warehouse,
  unavailable,
  unexpected,
  storage,
  privateData,
  serverSignOut,
}

enum PinUnlockResult { unlocked, incorrect, passwordRequired, unavailable }

class SessionController extends ChangeNotifier {
  SessionController({
    required this.config,
    required this._api,
    required this._store,
    this._purgePrivateData,
    this.onSessionEnded,
    this.idleLimit = sessionLifetime,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const sessionLifetime = Duration(days: 7);
  static const pinIdleLimit = Duration(minutes: 5);

  final WorkerConfig config;
  final WorkerApi _api;
  final SessionStore _store;
  final Future<void> Function()? onSessionEnded;
  final Duration idleLimit;
  final DateTime Function() _clock;
  final Future<void> Function()? _purgePrivateData;

  SessionPhase _phase = SessionPhase.starting;
  SessionIssue? _issue;
  Credentials? _credentials;
  String? _installationId;
  String? get pushInstallationId =>
      receivingScope == null ? null : _installationId;
  String? get inboxSocketToken =>
      receivingScope == null ? null : _credentials?.accessToken;
  Warehouse? _warehouse;
  DateTime? _lastActivity;
  DateTime? _expiresAt;
  DateTime? _lastSnapshot;
  Timer? _idleTimer;
  Timer? _pinTimer;
  String? _identifier;
  QuickPinSecret? _pinSecret;
  LockedSession? _lockedSession;
  ({String sessionId, DateTime expires, String identifier})? _pinVerification;
  bool _pinBusy = false;

  bool get hasQuickPin => _lockedSession != null;
  bool get needsPinIdentifier => _identifier == null;
  int get pinAttemptsRemaining =>
      QuickPinSecret.maxAttempts - (_lockedSession?.attempts ?? 0);
  Future<Credentials>? _refreshing;
  String? _verifyingSession;
  bool _disposed = false;
  bool _retryStartup = false;

  SessionPhase get phase => _phase;
  SessionIssue? get issue => _issue;
  Warehouse? get warehouse => _warehouse;
  String? get receivingWorkerName =>
      receivingScope == null ? null : _credentials?.name;
  String? get receivingScope {
    final credentials = _credentials;
    final owner = _receivingOwner;
    return owner == null
        ? null
        : jsonEncode([...owner, credentials!.sessionId]);
  }

  String? get receivingOwnerScope {
    final owner = _receivingOwner;
    return owner == null ? null : jsonEncode(owner);
  }

  String? get receivingCursorScope {
    final credentials = _credentials;
    if (_phase != SessionPhase.ready || credentials == null) return null;
    return jsonEncode([
      config.sessionScope,
      credentials.tenantId,
      config.warehouseId,
    ]);
  }

  List<String>? get _receivingOwner {
    final credentials = _credentials;
    if (_phase != SessionPhase.ready ||
        credentials == null ||
        _remainingSession <= Duration.zero) {
      return null;
    }
    return [
      config.sessionScope,
      credentials.tenantId,
      credentials.userId,
      config.warehouseId,
    ];
  }

  Future<void> start() async {
    _retryStartup = false;
    try {
      final (session: stored, :locked) = await _store.readForStartup();
      if (_disposed) return;
      if (locked != null) {
        if (locked.scope != config.sessionScope) {
          await _end(SessionPhase.signedOut);
          return;
        }
        _installationId = await _store.deviceId();
        if (_disposed) return;
        _lockedSession = locked;
        _lastActivity = _clock();
        _expiresAt = locked.expiresAt;
        if (_remainingSession <= Duration.zero) {
          await _end(SessionPhase.expired);
          return;
        }
        _scheduleIdle();
        _show(SessionPhase.locked);
        return;
      }
      if (stored == null) {
        // A previous process may have ended after clearing credentials and before deleting drafts.
        if (!await _purgeLocalData()) {
          _blockStartup(SessionIssue.privateData);
          return;
        }
        _show(
          SessionPhase.signedOut,
          config.apiUri == null ? SessionIssue.configuration : null,
        );
        return;
      }

      if (stored.scope != config.sessionScope ||
          !_allowedWorker(stored.credentials)) {
        await _end(SessionPhase.signedOut);
        return;
      }
      _credentials = stored.credentials;
      _identifier = stored.identifier;
      _installationId = stored.installationId;
      final warehouse = stored.warehouse;
      if (warehouse != null &&
          _matchesWarehouse(warehouse, stored.credentials)) {
        _warehouse = warehouse;
      }
      _lastActivity = stored.lastActivity;
      _expiresAt = stored.expiresAt ?? stored.lastActivity.add(sessionLifetime);
      _limitExpiry(stored.credentials);
      if (_remainingSession <= Duration.zero) {
        await _end(SessionPhase.expired, revoke: true);
        return;
      }
      _scheduleIdle();
      await _verifyWarehouse();
    } on PlatformException {
      _blockStartup(SessionIssue.storage);
    }
  }

  void _blockStartup(SessionIssue issue) {
    _retryStartup = true;
    _show(SessionPhase.storageBlocked, issue);
  }

  Future<void> signIn(
    String identifier,
    String password, {
    VoidCallback? onAuthenticated,
  }) async {
    if (_phase != SessionPhase.signedOut) return;
    if (config.apiUri == null) {
      _show(SessionPhase.signedOut, SessionIssue.configuration);
      return;
    }

    _show(SessionPhase.signingIn);
    try {
      final installationId = await _store.deviceId();
      final login = identifier.trim();
      final credentials = await _login(login, password, installationId);
      if (_disposed) return;
      _credentials = credentials;
      _identifier = login;
      _installationId = installationId;
      if (!_allowedWorker(credentials)) {
        await _end(
          SessionPhase.signedOut,
          issue: SessionIssue.worker,
          revoke: true,
        );
        return;
      }
      _lastActivity = _clock();
      _expiresAt = _lastActivity!.add(sessionLifetime);
      _limitExpiry(credentials);
      _scheduleIdle();
      await _verifyWarehouse(onAuthenticated: onAuthenticated);
    } on ApiFailure catch (failure) {
      _show(SessionPhase.signedOut, switch (failure) {
        ApiFailure(status: 401) => SessionIssue.credentials,
        ApiFailure(code: 'companyRequired') => SessionIssue.company,
        ApiFailure(unavailable: true) => SessionIssue.unavailable,
        _ => SessionIssue.unexpected,
      });
    } on PlatformException {
      _show(SessionPhase.signedOut, SessionIssue.storage);
    } on FormatException {
      _show(SessionPhase.signedOut, SessionIssue.unexpected);
    } on TypeError {
      _show(SessionPhase.signedOut, SessionIssue.unexpected);
    }
  }

  Future<Credentials> _login(
    String identifier,
    String password,
    String installationId, {
    String? tenantId,
  }) => identifier.contains('@')
      ? _api.signInWithEmail(
          email: identifier,
          password: password,
          deviceId: installationId,
          tenantId: tenantId ?? config.tenantId,
        )
      : _api.signIn(
          phone: identifier,
          password: password,
          deviceId: installationId,
          tenantId: tenantId ?? config.tenantId,
        );

  Future<bool> verifyQuickPinPassword(
    String identifier,
    String password,
  ) async {
    final current = _credentials;
    final installationId = _installationId;
    if (current == null ||
        installationId == null ||
        _phase != SessionPhase.ready ||
        _remainingSession <= Duration.zero ||
        _pinBusy) {
      return false;
    }
    _pinBusy = true;
    _pinVerification = null;
    final login = _identifier ?? identifier.trim();
    try {
      // The existing worker login enforces the server's sign-in budget. The
      // temporary session is revoked without replacing the current token pair.
      final verified = await _login(
        login,
        password,
        installationId,
        tenantId: current.tenantId,
      );
      if (verified.sessionId == current.sessionId) return false;
      await _api.signOut(verified.accessToken);
      if (!_isCurrent(current.sessionId) ||
          _phase != SessionPhase.ready ||
          _remainingSession <= Duration.zero ||
          verified.userId != current.userId ||
          verified.tenantId != current.tenantId ||
          !_allowedWorker(verified)) {
        return false;
      }
      _pinVerification = (
        sessionId: current.sessionId,
        expires: _clock().add(const Duration(minutes: 2)),
        identifier: login,
      );
      return true;
    } on ApiFailure {
      return false;
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    } finally {
      _pinBusy = false;
    }
  }

  Future<bool> updateQuickPin(String? pin) async {
    final verified = _pinVerification;
    if (verified == null ||
        !_isCurrent(verified.sessionId) ||
        !_clock().isBefore(verified.expires) ||
        _phase != SessionPhase.ready ||
        _remainingSession <= Duration.zero ||
        _pinBusy ||
        (pin != null && !QuickPinSecret.isValidPin(pin))) {
      return false;
    }
    _pinBusy = true;
    _pinVerification = null;
    try {
      final secret = pin == null ? null : await QuickPinSecret.derive(pin);
      if (!_isCurrent(verified.sessionId) ||
          _phase != SessionPhase.ready ||
          _remainingSession <= Duration.zero ||
          !_clock().isBefore(verified.expires)) {
        return false;
      }
      _identifier = verified.identifier;
      final stored = _sessionSnapshot();
      final locked = secret == null ? null : LockedSession.seal(stored, secret);
      final previousSecret = _pinSecret;
      final previousRecord = _lockedSession;
      _pinSecret = secret;
      _lockedSession = locked;
      try {
        await (locked == null
            ? _store.save(stored)
            : _store.saveLocked(locked));
      } on PlatformException {
        if (_isCurrent(verified.sessionId)) {
          _pinSecret = previousSecret;
          _lockedSession = previousRecord;
        }
        return false;
      }
      if (!_isCurrent(verified.sessionId) || _phase != SessionPhase.ready) {
        return false;
      }
      markActivity();
      notifyListeners();
      return true;
    } on PlatformException {
      return false;
    } finally {
      _pinBusy = false;
    }
  }

  void lockQuickPin() {
    if (!hasQuickPin || _phase != SessionPhase.ready) return;
    _pinVerification = null;
    _pinTimer?.cancel();
    _show(SessionPhase.locked);
  }

  Future<PinUnlockResult> unlockQuickPin(String pin) async {
    final locked = _lockedSession;
    final installationId = _installationId;
    if (_phase != SessionPhase.locked ||
        locked == null ||
        installationId == null ||
        _pinBusy ||
        !QuickPinSecret.isValidPin(pin)) {
      return PinUnlockResult.unavailable;
    }
    if (_remainingSession <= Duration.zero) {
      await _end(SessionPhase.expired, revoke: true);
      return PinUnlockResult.unavailable;
    }
    if (pinAttemptsRemaining == 0) return PinUnlockResult.passwordRequired;
    _pinBusy = true;
    try {
      // Reserve the attempt durably before doing any PIN verification.
      final attempted = locked.reserveAttempt();
      _lockedSession = attempted;
      await _store.saveLocked(attempted);
      final secret = await attempted.derive(pin);
      final stored = attempted.open(secret, installationId);
      if (_disposed || _phase != SessionPhase.locked || !hasQuickPin) {
        return PinUnlockResult.unavailable;
      }
      if (_remainingSession <= Duration.zero ||
          !_allowedWorker(stored.credentials) ||
          stored.installationId != installationId ||
          stored.scope != config.sessionScope) {
        await _end(SessionPhase.expired, revoke: true);
        return PinUnlockResult.unavailable;
      }
      _credentials ??= stored.credentials;
      _warehouse ??= stored.warehouse;
      _identifier ??= stored.identifier;
      _lastActivity = _clock();
      _pinSecret = secret;
      _limitExpiry(_credentials!);
      _scheduleIdle();
      await _saveSession(resetPinAttempts: true);
      if (_phase != SessionPhase.locked) return PinUnlockResult.unavailable;
      _show(SessionPhase.checking);
      await _verifyWarehouse();
      return PinUnlockResult.unlocked;
    } on InvalidCipherTextException {
      return pinAttemptsRemaining == 0
          ? PinUnlockResult.passwordRequired
          : PinUnlockResult.incorrect;
    } on PlatformException {
      return PinUnlockResult.unavailable;
    } on FormatException {
      return PinUnlockResult.unavailable;
    } on TypeError {
      return PinUnlockResult.unavailable;
    } finally {
      _pinBusy = false;
    }
  }

  bool _allowedWorker(Credentials credentials) =>
      credentials.role == 'worker' &&
      (config.tenantId.isEmpty || credentials.tenantId == config.tenantId);

  bool _matchesWarehouse(Warehouse warehouse, Credentials credentials) =>
      warehouse.id == config.warehouseId &&
      warehouse.tenantId == credentials.tenantId;

  Future<void> _verifyWarehouse({VoidCallback? onAuthenticated}) async {
    final credentials = _credentials;
    if (credentials == null || _verifyingSession == credentials.sessionId) {
      return;
    }
    final sessionId = credentials.sessionId;
    _verifyingSession = sessionId;
    if (_phase != SessionPhase.ready && _phase != SessionPhase.signingIn) {
      _show(SessionPhase.checking);
    }
    try {
      final result = await _authorized(
        credentials,
        (token) => _api.getWarehouse(config.warehouseId, token),
      );
      if (!_isCurrent(sessionId)) return;
      if (!_matchesWarehouse(result, credentials)) {
        await _end(
          SessionPhase.signedOut,
          issue: SessionIssue.warehouse,
          revoke: true,
        );
        return;
      }
      _warehouse = result;
      await _saveSession();
      if (!_isCurrent(sessionId)) return;
      onAuthenticated?.call();
      if (_phase != SessionPhase.locked) _show(SessionPhase.ready);
    } on ApiFailure catch (failure) {
      if (!_isCurrent(sessionId)) return;
      switch (failure.status) {
        case 401:
          await _end(SessionPhase.expired);
        case 403 || 404:
          await _end(
            SessionPhase.signedOut,
            issue: SessionIssue.warehouse,
            revoke: true,
          );
        default:
          if (_phase == SessionPhase.locked) return;
          if (failure.unavailable && _warehouse != null) {
            _show(SessionPhase.ready);
            return;
          }
          _show(
            SessionPhase.blocked,
            failure.unavailable
                ? SessionIssue.unavailable
                : SessionIssue.unexpected,
          );
      }
    } on PlatformException {
      if (_isCurrent(sessionId) && _phase != SessionPhase.locked) {
        _show(SessionPhase.blocked, SessionIssue.storage);
      }
    } on FormatException {
      if (_isCurrent(sessionId) && _phase != SessionPhase.locked) {
        _show(SessionPhase.blocked, SessionIssue.unexpected);
      }
    } on TypeError {
      if (_isCurrent(sessionId) && _phase != SessionPhase.locked) {
        _show(SessionPhase.blocked, SessionIssue.unexpected);
      }
    } finally {
      if (_verifyingSession == sessionId) _verifyingSession = null;
    }
  }

  Future<List<Map<String, Object?>>> fetchReceivingCatalog(
    String scope,
    String query,
  ) => _warehouseRequest(
    scope,
    (token) => _api.getReceivingCatalog(config.warehouseId, token, query),
  );

  Future<List<Map<String, Object?>>> fetchReceivingCustomers(
    String scope,
    String query,
  ) => _warehouseRequest(
    scope,
    (token) => _api.getReceivingCustomers(config.warehouseId, token, query),
  );

  Future<List<WorkerOrder>> fetchReceivingQueue(String scope) =>
      _warehouseRequest(
        scope,
        (token) => _api.getReceivingQueue(config.warehouseId, token),
      );

  Future<List<WorkerStock>> fetchStock(String scope) => _warehouseRequest(
    scope,
    (token) => _api.getStock(config.warehouseId, token),
  );

  Future<List<StockAgeLot>> fetchStockAge(String scope) => _warehouseRequest(
    scope,
    (token) => _api.getStockAge(config.warehouseId, token),
  );

  Future<StockMovementPage> fetchStockMovements(
    String scope, {
    required int limit,
    String? cursor,
  }) => _warehouseRequest(
    scope,
    (token) => _api.getStockMovements(
      config.warehouseId,
      token,
      limit: limit,
      cursor: cursor,
    ),
  );

  Future<DispatchPacking> confirmDispatch(
    String scope,
    Map<String, Object?> payload,
  ) =>
      _warehouseRequest(scope, (token) => _api.confirmDispatch(payload, token));

  Future<ReceiptPushResult> pushReceipt(
    String scope,
    Map<String, Object?> payload,
  ) => _warehouseRequest(scope, (token) => _api.pushReceipt(payload, token));

  Future<ReceivingChangePage> pullReceiving(String scope, int cursor) =>
      _warehouseRequest(
        scope,
        (token) => _api.pullReceiving(config.warehouseId, cursor, token),
      );

  Future<bool> pushAvailable(String scope, String provider) =>
      _warehouseRequest(
        scope,
        (token) => _api.pushAvailable(provider, token),
        revokeWarehouse: false,
      );

  Future<void> updatePush(
    String scope,
    String provider,
    String? target, {
    bool sound = true,
  }) {
    final installation = pushInstallationId;
    if (installation == null) throw const ApiFailure(409);
    return _warehouseRequest(
      scope,
      (token) =>
          _api.updatePush(provider, installation, target, token, sound: sound),
      revokeWarehouse: false,
    );
  }

  Future<WorkerInboxItem> inboxItem(String scope, String id) =>
      _warehouseRequest(
        scope,
        (token) => _api.inboxItem(id, token),
        revokeWarehouse: false,
      );

  Future<WorkerInboxPage> fetchOfficeInbox(String scope, {String? after}) =>
      _warehouseRequest(
        scope,
        (token) => _api.getOfficeInbox(token, after: after),
        revokeWarehouse: false,
      );

  Future<WorkerInboxItem> openOfficeRequest(String scope, String id) =>
      _warehouseRequest(
        scope,
        (token) => _api.openOfficeRequest(id, token),
        revokeWarehouse: false,
      );

  Future<WorkerReview> fetchOfficeReview(String scope, String id) async {
    final review = await _warehouseRequest(
      scope,
      (token) => _api.getOfficeReview(config.warehouseId, id, token),
      revokeWarehouse: false,
    );
    if (receivingScope != scope ||
        review.id != id ||
        review.warehouseId != config.warehouseId ||
        review.workerId != _credentials?.userId) {
      throw const ApiFailure(404);
    }
    return review;
  }

  Future<void> writeOfficeReview(
    String scope,
    String id, {
    required bool reply,
    required ReviewJson command,
  }) => _warehouseRequest(
    scope,
    (token) => _api.writeOfficeReview(
      config.warehouseId,
      id,
      token,
      reply: reply,
      command: command,
    ),
    revokeWarehouse: false,
  );

  Future<ReceiptAcknowledgment> fetchOfficeReceipt(
    String scope,
    WorkerReview review,
  ) async {
    final receipt = await _warehouseRequest(
      scope,
      (token) => _api.getReceipt(review.receiptId, token),
      revokeWarehouse: false,
    );
    if (receivingScope != scope ||
        receipt.id != review.receiptId ||
        receipt.orderId != review.orderId ||
        receipt.warehouseId != config.warehouseId) {
      throw const ApiFailure(404);
    }
    return receipt;
  }

  Future<ReceiptAcknowledgment> fetchReceipt(String scope, String receiptId) =>
      _warehouseRequest(
        scope,
        (token) => _api.getReceipt(receiptId, token),
        revokeWarehouse: false,
      );

  Future<Uint8List> catalogPhotoContent(
    String scope,
    String digest, {
    bool catalog = false,
  }) => _warehouseRequest(
    scope,
    (token) => _api.catalogPhotoContent(
      config.warehouseId,
      digest,
      token,
      catalog: catalog,
    ),
    revokeWarehouse: false,
  );

  Future<Uint8List> receiptPhotoContent(String scope, String fileId) =>
      _warehouseRequest(
        scope,
        (token) => _api.receiptPhotoContent(fileId, token),
        revokeWarehouse: false,
      );

  Future<ReceiptEvidenceManifest> fetchReceiptEvidence(
    String scope,
    String receiptId,
  ) => _warehouseRequest(scope, (token) async {
    final manifest = ReceiptEvidenceManifest.fromJson(
      await _api.getReceiptEvidence(receiptId, token),
      receiptId: receiptId,
      syncedAt: DateTime.now().toUtc(),
    );
    if (manifest == null) throw const ApiFailure(409);
    return manifest;
  }, revokeWarehouse: false);

  Future<List<ReceiptEvidenceRequest>> fetchReceiptEvidenceRequests(
    String scope,
    ReceiptAcknowledgment receipt,
  ) {
    if (receipt.warehouseId != config.warehouseId) throw const ApiFailure(403);
    return _warehouseRequest(
      scope,
      (token) => _api.getReceiptEvidenceRequests(receipt, token),
      revokeWarehouse: false,
    );
  }

  Future<String> uploadReceiptPhoto(String scope, EvidenceUpload photo) =>
      _warehouseRequest(
        scope,
        (token) => _api.uploadReceiptPhoto(config.warehouseId, photo, token),
        revokeWarehouse: false,
      );

  Future<String> uploadDeliveryNote(
    String scope, {
    required String uploadId,
    required List<int> jpeg,
    required DateTime takenAt,
  }) => _warehouseRequest(
    scope,
    (token) => _api.uploadDeliveryNote(
      config.warehouseId,
      token,
      uploadId: uploadId,
      jpeg: jpeg,
      takenAt: takenAt,
    ),
    revokeWarehouse: false,
  );

  Future<DeliveryNoteStatus> fetchDeliveryNoteStatus(
    String scope,
    String fileId, {
    bool extract = false,
  }) => _warehouseRequest(
    scope,
    (token) => _api.getDeliveryNoteStatus(
      config.warehouseId,
      fileId,
      token,
      extract: extract,
    ),
    revokeWarehouse: false,
  );

  Future<T> _warehouseRequest<T>(
    String scope,
    Future<T> Function(String) fetch, {
    bool revokeWarehouse = true,
  }) async {
    final credentials = _credentials;
    if (receivingScope != scope || credentials == null) {
      throw const ApiFailure(401);
    }
    try {
      final result = await _authorized(credentials, fetch);
      // The device may have switched accounts while a response was in flight.
      if (receivingScope != scope) throw const ApiFailure(401);
      return result;
    } on ApiFailure catch (failure) {
      if (_isCurrent(credentials.sessionId)) {
        if (failure.status == 401) {
          await _end(SessionPhase.expired);
        } else if (failure.status == 403 && revokeWarehouse) {
          await _end(
            SessionPhase.signedOut,
            issue: SessionIssue.warehouse,
            revoke: true,
          );
        }
      }
      rethrow;
    }
  }

  Future<T> _authorized<T>(
    Credentials credentials,
    Future<T> Function(String) fetch,
  ) async {
    try {
      return await fetch(credentials.accessToken);
    } on ApiFailure catch (failure) {
      if (failure.status != 401 || !_isCurrent(credentials.sessionId)) rethrow;
    }
    final current = _credentials!;
    if (current.accessToken != credentials.accessToken) {
      return fetch(current.accessToken);
    }
    final refreshed = await _refresh(credentials);
    if (!_isCurrent(credentials.sessionId)) throw const ApiFailure(401);
    _credentials = refreshed;
    _limitExpiry(refreshed);
    if (_remainingSession <= Duration.zero) throw const ApiFailure(401);
    _scheduleIdle();
    // Store the new pair before retrying the request. The old refresh token is now invalid.
    await _saveSession();
    if (!_isCurrent(credentials.sessionId)) throw const ApiFailure(401);
    return fetch(refreshed.accessToken);
  }

  Future<Credentials> _refresh(Credentials credentials) async {
    final existing = _refreshing;
    if (existing != null) return existing;
    final request = _api.refresh(credentials.refreshToken).then((updated) {
      if (!_allowedWorker(updated) ||
          updated.sessionId != credentials.sessionId ||
          updated.userId != credentials.userId ||
          updated.tenantId != credentials.tenantId) {
        throw const ApiFailure(401);
      }
      return updated;
    });
    _refreshing = request;
    try {
      return await request;
    } finally {
      _refreshing = null;
    }
  }

  bool _isCurrent(String sessionId) =>
      !_disposed && _credentials?.sessionId == sessionId;

  Future<void> retry() async {
    if (_phase == SessionPhase.blocked) await _verifyWarehouse();
    if (_phase != SessionPhase.storageBlocked) return;
    if (_retryStartup) {
      _show(SessionPhase.starting);
      await start();
    } else {
      await signOut();
    }
  }

  void dismissExpired() {
    if (_phase == SessionPhase.expired) _show(SessionPhase.signedOut, _issue);
  }

  Future<void> signOut() => _end(SessionPhase.signedOut, revoke: true);

  Future<void> _end(
    SessionPhase destination, {
    SessionIssue? issue,
    bool revoke = false,
  }) async {
    if (_disposed || _phase == SessionPhase.signingOut) return;
    final credentials = _credentials;
    final refresh = _refreshing;
    _credentials = null;
    _installationId = null;
    _warehouse = null;
    _lastActivity = null;
    _expiresAt = null;
    _lastSnapshot = null;
    _identifier = null;
    final wasColdLocked = credentials == null && _lockedSession != null;
    _lockedSession = null;
    _pinSecret = null;
    _pinVerification = null;
    _pinTimer?.cancel();
    _idleTimer?.cancel();
    _show(SessionPhase.signingOut);

    SessionIssue? cleanupIssue;
    try {
      await _store.clear();
    } on PlatformException {
      cleanupIssue = SessionIssue.storage;
    }
    try {
      await onSessionEnded?.call().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Server session revocation still invalidates its push bindings.
    }
    if (cleanupIssue == null && !await _purgeLocalData()) {
      cleanupIssue = SessionIssue.privateData;
    }
    if (revoke && wasColdLocked && destination == SessionPhase.signedOut) {
      issue ??= SessionIssue.serverSignOut;
    }
    if (revoke && credentials != null) {
      final revoked = await _revoke(credentials, refresh);
      if (!revoked) issue ??= SessionIssue.serverSignOut;
    }
    _show(
      cleanupIssue == null ? destination : SessionPhase.storageBlocked,
      cleanupIssue ?? issue,
    );
  }

  Future<bool> _purgeLocalData() async {
    try {
      await _purgePrivateData?.call().timeout(const Duration(seconds: 12));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _revoke(
    Credentials credentials,
    Future<Credentials>? inProgress,
  ) async {
    try {
      final current = inProgress == null ? credentials : await inProgress;
      try {
        await _api.signOut(current.accessToken);
      } on ApiFailure catch (failure) {
        if (failure.status != 401) rethrow;
        final renewed = await _refresh(current);
        await _api.signOut(renewed.accessToken);
      }
      return true;
    } on ApiFailure catch (failure) {
      return failure.status == 401;
    } on FormatException {
      return false;
    } on TypeError {
      return false;
    }
  }

  Duration get _remainingIdle {
    final lastActivity = _lastActivity;
    if (lastActivity == null) return Duration.zero;
    final elapsed = _clock().difference(lastActivity);
    return elapsed.isNegative ? Duration.zero : idleLimit - elapsed;
  }

  void _limitExpiry(Credentials credentials) {
    final serverExpiry = credentials.sessionExpiresAt;
    if (serverExpiry != null &&
        (_expiresAt == null || serverExpiry.isBefore(_expiresAt!))) {
      _expiresAt = serverExpiry;
    }
  }

  Duration get _remainingSession {
    final expiry = _expiresAt;
    if (expiry == null) return Duration.zero;
    final absolute = expiry.difference(_clock());
    final idle = _remainingIdle;
    return absolute < idle ? absolute : idle;
  }

  void markActivity() {
    if (_phase != SessionPhase.ready) return;
    if (_remainingSession <= Duration.zero) {
      unawaited(_end(SessionPhase.expired, revoke: true));
      return;
    }
    final now = _clock();
    _lastActivity = now;
    _scheduleIdle();
    _schedulePin();
    final lastSnapshot = _lastSnapshot;
    if (lastSnapshot == null ||
        now.difference(lastSnapshot) >= const Duration(seconds: 30)) {
      unawaited(_snapshotActivity());
    }
  }

  void backgrounded() {
    if (_phase == SessionPhase.ready) unawaited(_snapshotActivity());
  }

  Future<void> resumed() async {
    if (_credentials == null && !hasQuickPin) return;
    if (_remainingSession <= Duration.zero) {
      await _end(SessionPhase.expired, revoke: true);
    } else if (_phase == SessionPhase.ready &&
        hasQuickPin &&
        _clock().difference(_lastActivity!) >= pinIdleLimit) {
      lockQuickPin();
    } else if (_phase == SessionPhase.ready || _phase == SessionPhase.blocked) {
      await _verifyWarehouse();
    }
  }

  void _scheduleIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(
      _remainingSession,
      () => unawaited(_end(SessionPhase.expired, revoke: true)),
    );
  }

  Future<void> _snapshotActivity() async {
    try {
      await _saveSession();
    } on PlatformException {
      // A previous snapshot expires earlier if the app is killed before another write.
    }
  }

  StoredSession _sessionSnapshot() => StoredSession(
    config.sessionScope,
    _credentials!,
    _lastActivity!,
    warehouse: _warehouse,
    installationId: _installationId,
    expiresAt: _expiresAt,
    identifier: _identifier,
  );

  Future<void> _saveSession({bool resetPinAttempts = false}) {
    _lastSnapshot = _clock();
    final snapshot = _sessionSnapshot();
    final secret = _pinSecret;
    if (secret == null) return _store.save(snapshot);
    final sealed = LockedSession.seal(snapshot, secret);
    final attempts = resetPinAttempts ? 0 : _lockedSession?.attempts ?? 0;
    _lockedSession = LockedSession({...sealed.data, 'attempts': attempts});
    return _store.saveLocked(_lockedSession!);
  }

  void _schedulePin() {
    _pinTimer?.cancel();
    if (!hasQuickPin || _phase != SessionPhase.ready) return;
    final elapsed = _clock().difference(_lastActivity!);
    _pinTimer = Timer(pinIdleLimit - elapsed, lockQuickPin);
  }

  void _show(SessionPhase phase, [SessionIssue? issue]) {
    if (_disposed) return;
    _phase = phase;
    _issue = issue;
    if (phase == SessionPhase.ready) _schedulePin();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _pinTimer?.cancel();
    _idleTimer?.cancel();
    super.dispose();
  }
}
