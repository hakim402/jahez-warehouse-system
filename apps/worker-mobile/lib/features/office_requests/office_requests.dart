import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_review.dart';
import '../../app/session/session_controller.dart';
import '../../offline/office_reply_store.dart';

class OfficeRequests extends ChangeNotifier {
  OfficeRequests(this.session, this.drafts)
    : scope = session.receivingScope!,
      owner = session.receivingOwnerScope!;

  final SessionController session;
  final OfficeReplyStore drafts;
  final String scope;
  final String owner;
  final items = <String, WorkerInboxItem>{};
  final _views = <(String, int, String?), String>{};
  String get warehouseId => session.config.warehouseId;
  String? cursor;
  bool busy = false;
  bool failed = false;
  bool _disposed = false;
  bool _refreshQueued = false;
  bool _draining = false;
  final _inFlight = <(OfficeReplyKey, String), Future<void>>{};

  bool get active => !_disposed && scope == session.receivingScope;

  void requireActive() {
    if (!active) throw const ApiFailure(401);
  }

  Future<void> load({bool more = false}) async {
    if (!active || (more && cursor == null)) return;
    if (busy) {
      if (!more) _refreshQueued = true;
      return;
    }
    busy = true;
    failed = false;
    notifyListeners();
    try {
      final page = await session.fetchOfficeInbox(
        scope,
        after: more ? cursor : null,
      );
      if (!active) return;
      for (final item in page.items) {
        if (item.warehouseId == warehouseId &&
            (items[item.id]?.opened != true || item.opened)) {
          items[item.id] = item;
        }
      }
      cursor = page.nextCursor;
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      if (active) {
        notifyListeners();
        if (_refreshQueued) {
          _refreshQueued = false;
          await load();
        }
      }
    }
  }

  Future<(WorkerReview, ReceiptAcknowledgment)> detail(String id) async {
    requireActive();
    final review = await session.fetchOfficeReview(scope, id);
    final receipt = await session.fetchOfficeReceipt(scope, review);
    requireActive();
    return (review, receipt);
  }

  Future<WorkerInboxItem?> resolveAlert(String notificationId) async {
    requireActive();
    final item = await session.inboxItem(scope, notificationId);
    requireActive();
    if (item.id != notificationId || item.warehouseId != warehouseId) {
      return null;
    }
    items[item.id] = item;
    notifyListeners();
    return item;
  }

  Future<void> open(WorkerInboxItem item) async {
    requireActive();
    if (item.warehouseId != warehouseId || !items.containsKey(item.id)) {
      throw const ApiFailure(404);
    }
    final opened = await session.openOfficeRequest(scope, item.id);
    requireActive();
    if (opened.id != item.id ||
        opened.warehouseId != warehouseId ||
        opened.reviewId != item.reviewId ||
        opened.issueId != item.issueId) {
      throw const ApiFailure(404);
    }
    items[item.id] = opened;
    notifyListeners();
  }

  Future<void> view(WorkerReview review, String? issueId) async {
    requireActive();
    final key = (review.id, review.revision, issueId);
    final id = _views.putIfAbsent(key, () => const Uuid().v4());
    await session.writeOfficeReview(
      scope,
      review.id,
      reply: false,
      command: {
        'expectedRevision': review.revision,
        'clientOperationId': id,
        'issueId': ?issueId,
      },
    );
    _views.remove(key);
  }

  OfficeReplyKey key(String reviewId, String issueId) =>
      (owner: owner, review: reviewId, issue: issueId);

  /// Each saved operation keeps its original issue, revision and payload.
  /// A failure on one issue must not block unrelated replies or evidence.
  Future<void> replayPending(bool Function() foreground) async {
    if (_draining || !active || !foreground()) return;
    _draining = true;
    try {
      for (final row in await drafts.pending(owner)) {
        if (!active || !foreground()) break;
        try {
          await send(
            key(row.reviewId, row.issueId),
            row.outgoing!,
            foreground: foreground,
          );
        } catch (_) {
          // send settles definitive responses. Uncertain writes stay frozen.
        }
      }
    } finally {
      _draining = false;
    }
  }

  Future<void> send(
    OfficeReplyKey key,
    String command, {
    bool Function()? foreground,
  }) async {
    requireActive();
    if (key.owner != owner) throw const ApiFailure(403);
    final attempt = (key, command);
    final existing = _inFlight[attempt];
    if (existing != null) return existing;
    final delivery = _deliver(key, command, foreground);
    _inFlight[attempt] = delivery;
    try {
      await delivery;
    } finally {
      _inFlight.remove(attempt);
    }
  }

  Future<void> _deliver(
    OfficeReplyKey key,
    String command,
    bool Function()? foreground,
  ) async {
    final row = await drafts.read(key);
    requireActive();
    if (row == null) return; // Already acknowledged by a concurrent replay.
    if (foreground?.call() == false) throw const ApiFailure();
    if (row.outgoing != command) {
      throw const ApiFailure(409, 'STALE_REVIEW');
    }
    try {
      await session.writeOfficeReview(
        scope,
        key.review,
        reply: true,
        command: jsonDecode(command) as ReviewJson,
      );
    } on ApiFailure catch (error) {
      // An unknown outcome preserves the frozen command, even if the issue
      // has already advanced on the server.
      if (active && const {400, 403, 404, 409, 422}.contains(error.status)) {
        await drafts.finish(
          key,
          command,
          success: false,
          stale: error.code == 'STALE_REVIEW',
        );
      }
      rethrow;
    }
    requireActive();
    await drafts.finish(key, command, success: true);
  }

  @override
  void dispose() {
    _disposed = true;
    items.clear();
    _views.clear();
    super.dispose();
  }
}
