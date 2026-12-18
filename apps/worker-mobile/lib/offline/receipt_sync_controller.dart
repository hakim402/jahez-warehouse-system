import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/receipt_sync.dart';
import '../api/worker_api.dart';
import '../app/session/session_controller.dart';
import 'receiving_store.dart';

class ReceiptSyncController extends ChangeNotifier {
  ReceiptSyncController(this._session, this._store) {
    _session.addListener(_sessionChanged);
  }

  final SessionController _session;
  final ReceivingStore _store;
  Timer? _timer;
  Future<bool>? _running;
  String? _scope;
  var _foreground = true;
  var _disposed = false;
  var _runAgain = false;
  var _queueNeedsRefresh = true;
  bool? _lastCheckSucceeded;

  bool get canReplay =>
      !_disposed &&
      _foreground &&
      _scope != null &&
      _scope == _session.receivingScope;
  bool get busy => _running != null;
  bool? get lastCheckSucceeded => _lastCheckSucceeded;

  Future<List<LocalReceipt>> history() async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (owner == null) return [];
    final receipts = await _store.receiptHistory(owner);
    return _session.receivingScope == scope ? receipts : [];
  }

  Future<ReceiptAcknowledgment?> currentReceipt(
    ReceiptAcknowledgment ack,
  ) async {
    final scope = _session.receivingScope;
    if (scope == null) return null;
    final current = await _session.fetchReceipt(scope, ack.id);
    if (_session.receivingScope != scope ||
        current.id != ack.id ||
        current.warehouseId != ack.warehouseId ||
        current.orderId != ack.orderId) {
      return null;
    }
    return current;
  }

  Future<DateTime?> lastChecked() async {
    final scope = _session.receivingCursorScope;
    if (scope == null) return null;
    return (await _store.readCursor(scope))?.checkedAt;
  }

  void foreground(bool value) {
    _foreground = value;
    _sessionChanged();
  }

  void _sessionChanged() {
    final active = _foreground ? _session.receivingScope : null;
    if (_scope == active) return;
    _scope = active;
    _lastCheckSucceeded = null;
    _queueNeedsRefresh = true;
    _timer?.cancel();
    if (active == null) return;
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => kick());
    kick();
  }

  void kick() {
    if (_running != null) {
      _runAgain = true;
      return;
    }
    unawaited(sync());
  }

  Future<bool> sync({bool refreshQueue = false}) async {
    final running = _running;
    if (running != null) {
      final succeeded = await running;
      if (!refreshQueue || _disposed) return succeeded;
      return sync(refreshQueue: true);
    }
    final scope = _scope;
    final owner = _session.receivingOwnerScope;
    final cursorScope = _session.receivingCursorScope;
    if (_disposed || scope == null || owner == null || cursorScope == null) {
      return false;
    }
    if (refreshQueue) _queueNeedsRefresh = true;
    final work = _synchronize(scope, owner, cursorScope);
    _running = work;
    notifyListeners();
    try {
      final succeeded = await work;
      if (_scope == scope && _session.receivingScope == scope) {
        _lastCheckSucceeded = succeeded;
      }
      return succeeded;
    } finally {
      _running = null;
      if (!_disposed) {
        notifyListeners();
        if (_runAgain) {
          _runAgain = false;
          kick();
        }
      }
    }
  }

  Future<bool> _synchronize(
    String scope,
    String owner,
    String cursorScope,
  ) async {
    bool active() =>
        !_disposed && _scope == scope && _session.receivingScope == scope;
    try {
      final pending = await _store.pendingReceipts(owner);
      for (final receipt in pending) {
        if (!active()) return false;
        if (receipt.needsReview || !receipt.retryable) continue;
        final id = receipt.operationId;
        try {
          final result = await _session.pushReceipt(scope, receipt.payload);
          if (!active()) return false;
          if (result.receipt case final acknowledgment?) {
            _queueNeedsRefresh = true;
            await _store.acceptReceipt(
              scope,
              owner,
              id,
              acknowledgment,
              active,
            );
          } else {
            await _store.failReceipt(
              owner,
              id,
              result.status!,
              result.retryable,
              active,
            );
            if (result.retryable) break;
          }
        } catch (error) {
          final status = error is ApiFailure ? error.status : null;
          final retryable = status == null || status >= 500 || status == 429;
          await _store.failReceipt(owner, id, status ?? 0, retryable, active);
          if (retryable) break;
        }
      }

      var cursor = (await _store.readCursor(cursorScope))?.position ?? 0;
      while (active()) {
        final page = await _session.pullReceiving(scope, cursor);
        if (!active()) return false;
        final orders = _queueNeedsRefresh || page.hasChanges
            ? await _session.fetchReceivingQueue(scope)
            : null;
        if (!active()) return false;
        await _store.applyChangePage(
          scope,
          cursorScope,
          page.cursor,
          orders,
          active,
        );
        if (!active()) return false;
        if (orders != null) _queueNeedsRefresh = false;
        if (!page.hasChanges) return true;
        cursor = page.cursor;
      }
    } catch (_) {
      // A failed refresh leaves the cached queue and its cursor available to retry.
    }
    return false;
  }

  Future<void> approve(LocalReceipt receipt) async {
    final owner = _session.receivingOwnerScope;
    final scope = _scope;
    if (_disposed || owner == null || scope == null) return;
    await _store.approveReceipt(
      owner,
      receipt.operationId,
      () => !_disposed && _scope == scope && _session.receivingScope == scope,
    );
    kick();
  }

  @override
  void dispose() {
    _disposed = true;
    _session.removeListener(_sessionChanged);
    _timer?.cancel();
    super.dispose();
  }
}
