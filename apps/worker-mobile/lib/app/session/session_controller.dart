import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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
import 'session_store.dart';

enum SessionPhase {
  starting,
  signedOut,
  signingIn,
  checking,
  blocked,
  ready,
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
  Future<Credentials>? _refreshing;
  String? _verifyingSession;
  bool _disposed = false;
  bool _retryStartup = false;

  SessionPhase get phase => _phase;
  SessionIssue? get issue => _issue;
  Warehouse? get warehouse => _warehouse;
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
      final stored = await _store.read();
      if (_disposed) return;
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
      final credentials = login.contains('@')
          ? await _api.signInWithEmail(
              email: login,
              password: password,
              deviceId: installationId,
              tenantId: config.tenantId,
            )
          : await _api.signIn(
              phone: login,
              password: password,
              deviceId: installationId,
              tenantId: config.tenantId,
            );
      if (_disposed) return;
      _credentials = credentials;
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
      _show(SessionPhase.ready);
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
      if (_isCurrent(sessionId)) {
        _show(SessionPhase.blocked, SessionIssue.storage);
      }
    } on FormatException {
      if (_isCurrent(sessionId)) {
        _show(SessionPhase.blocked, SessionIssue.unexpected);
      }
    } on TypeError {
      if (_isCurrent(sessionId)) {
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

  Future<void> updatePush(String scope, String provider, String? target) {
    final installation = pushInstallationId;
    if (installation == null) throw const ApiFailure(409);
    return _warehouseRequest(
      scope,
      (token) => _api.updatePush(provider, installation, target, token),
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
    if (_credentials == null) return;
    if (_remainingSession <= Duration.zero) {
      await _end(SessionPhase.expired, revoke: true);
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

  Future<void> _saveSession() {
    _lastSnapshot = _clock();
    return _store.save(
      StoredSession(
        config.sessionScope,
        _credentials!,
        _lastActivity!,
        warehouse: _warehouse,
        installationId: _installationId,
        expiresAt: _expiresAt,
      ),
    );
  }

  void _show(SessionPhase phase, [SessionIssue? issue]) {
    if (_disposed) return;
    _phase = phase;
    _issue = issue;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _idleTimer?.cancel();
    super.dispose();
  }
}
