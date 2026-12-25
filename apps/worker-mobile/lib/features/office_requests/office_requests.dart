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
  final detailSync = <String, DateTime>{};
  final cachedDetails = <String>{};
  final _cursors = <String>{};
  final _inFlight = <(OfficeReplyKey, String), Future<void>>{};
  final _acknowledging = <String, Future<void>>{};
  String get warehouseId => session.config.warehouseId;
  String? cursor;
  DateTime? lastSynced;
  bool offline = false;
  bool partial = false;
  bool busy = false;
  bool failed = false;
  bool _restored = false;
  bool _disposed = false;
  bool _refreshQueued = false;
  bool _draining = false;

  bool get active =>
      !_disposed &&
      scope == session.receivingScope &&
      owner == session.receivingOwnerScope;
  void requireActive() {
    if (!active) throw const ApiFailure(401);
  }

  void _notify() {
    if (active) notifyListeners();
  }

  Future<void> _restore() async {
    if (_restored) return;
    final (saved, state) = await drafts.requests.inbox(owner, () => active);
    requireActive();
    for (final item in saved.where((item) => item.warehouseId == warehouseId)) {
      items.putIfAbsent(item.id, () => item);
    }
    cursor = state?.cursor;
    lastSynced = state?.checkedAt;
    partial = state?.partial ?? false;
    _restored = true;
    _notify();
  }

  Future<void> _removeItem(String id) async {
    await drafts.requests.removeItem(owner, id, () => active);
    requireActive();
    items.remove(id);
    _notify();
  }

  Future<void> _removeReview(String id) async {
    await drafts.requests.removeReview(owner, id, () => active);
    requireActive();
    items.removeWhere((_, item) => item.reviewId == id);
    detailSync.remove(id);
    cachedDetails.remove(id);
    _notify();
  }

  Future<void> load({bool more = false}) async {
    if (!active) return;
    if (busy) {
      if (!more) _refreshQueued = true;
      return;
    }
    busy = true;
    failed = false;
    _notify();
    try {
      await _restore();
      if (more && cursor == null) return;
      final after = more ? cursor : null;
      final page = await session.fetchOfficeInbox(scope, after: after);
      requireActive();
      if (!more) _cursors.clear();
      final next = page.nextCursor;
      final repeated =
          next != null && (next == after || _cursors.contains(next));
      if (after != null) _cursors.add(after);
      final fetched = {for (final item in page.items) item.id};
      if (!more) {
        for (final old in items.values.toList()) {
          if (!active) return;
          if (fetched.contains(old.id)) continue;
          if (next == null) {
            await _removeItem(old.id);
          } else {
            try {
              final current = await session.inboxItem(scope, old.id);
              requireActive();
              if (current.id != old.id || current.warehouseId != warehouseId) {
                await _removeItem(old.id);
              } else {
                items[current.id] = current;
              }
            } on ApiFailure catch (error) {
              if (!active) rethrow;
              if (error.status == 403 || error.status == 404) {
                await _removeItem(old.id);
                if (old.reviewId case final id?) await _removeReview(id);
              } else if (!error.unavailable) {
                rethrow;
              }
            }
          }
        }
      }
      for (final item in page.items) {
        if (item.warehouseId == warehouseId) {
          final old = items[item.id];
          items[item.id] = old?.opened == true && !item.opened ? old! : item;
        } else if (items.containsKey(item.id)) {
          await _removeItem(item.id);
        }
      }
      cursor = repeated ? null : next;
      partial = next != null;
      final checkedAt = DateTime.now().toUtc();
      await drafts.requests.saveInbox(
        owner,
        items.values,
        () => active,
        checkedAt: checkedAt,
        cursor: cursor,
        partial: partial,
      );
      requireActive();
      lastSynced = checkedAt;
      offline = false;
      failed = repeated;
    } on ApiFailure catch (error) {
      if (!active) return;
      offline = error.unavailable;
      failed = !error.unavailable;
      if (error.status == 401 || error.status == 403 || error.status == 404) {
        await drafts.requests.purge(owner: owner);
        requireActive();
        items.clear();
        detailSync.clear();
        cachedDetails.clear();
        lastSynced = null;
        cursor = null;
      } else if (more && error.status == 400) {
        cursor = null;
        _refreshQueued = true;
      }
    } catch (_) {
      if (active) failed = true;
    } finally {
      busy = false;
      _notify();
      if (active && _refreshQueued) {
        _refreshQueued = false;
        await load();
      }
    }
  }

  Future<(WorkerReview, ReceiptAcknowledgment)> detail(
    String id, {
    bool requireOnline = false,
  }) async {
    requireActive();
    final saved = await drafts.requests.detail(owner, id, () => active);
    requireActive();
    if (offline && saved != null && !requireOnline) {
      detailSync[id] = saved.checkedAt;
      cachedDetails.add(id);
      _notify();
      return (saved.review, saved.receipt);
    }
    try {
      final review = await session.fetchOfficeReview(scope, id);
      final receipt = await session.fetchOfficeReceipt(scope, review);
      requireActive();
      if (review.id != id ||
          review.warehouseId != warehouseId ||
          receipt.id != review.receiptId ||
          receipt.orderId != review.orderId ||
          receipt.warehouseId != warehouseId) {
        throw const ApiFailure(404);
      }
      final checkedAt = DateTime.now().toUtc();
      await drafts.requests.saveDetail(owner, (
        review: review,
        receipt: receipt,
        checkedAt: checkedAt,
      ), () => active);
      requireActive();
      detailSync[id] = checkedAt;
      cachedDetails.remove(id);
      offline = false;
      _notify();
      return (review, receipt);
    } on ApiFailure catch (error) {
      if (!active) rethrow;
      if (error.status == 403 || error.status == 404) await _removeReview(id);
      if (!error.unavailable) rethrow;
      offline = true;
      if (saved != null && !requireOnline) {
        detailSync[id] = saved.checkedAt;
        cachedDetails.add(id);
        _notify();
        return (saved.review, saved.receipt);
      }
      _notify();
      rethrow;
    }
  }

  Future<WorkerInboxItem?> resolveAlert(String notificationId) async {
    requireActive();
    await _restore();
    try {
      final item = await session.inboxItem(scope, notificationId);
      requireActive();
      if (item.id != notificationId || item.warehouseId != warehouseId) {
        return null;
      }
      await drafts.requests.saveInbox(owner, [item], () => active);
      requireActive();
      items[item.id] = item;
      _notify();
      return item;
    } on ApiFailure catch (error) {
      if (!active) rethrow;
      if (error.status == 403 || error.status == 404) {
        await _removeItem(notificationId);
      }
      if (!error.unavailable) rethrow;
      offline = true;
      _notify();
      return items[notificationId];
    }
  }

  Future<void> open(WorkerInboxItem item) async {
    requireActive();
    if (item.warehouseId != warehouseId || !items.containsKey(item.id)) {
      throw const ApiFailure(404);
    }
    if (items[item.id]!.opened) return;
    final target = 'open:${item.id}';
    final command = await drafts.requests.queue(
      owner,
      target,
      jsonEncode({'kind': 'open', 'id': item.id}),
      () => active,
    );
    await _ack(target, command);
  }

  Future<void> view(WorkerReview review, String? issueId) async {
    requireActive();
    if (review.warehouseId != warehouseId ||
        (issueId != null && review.issue(issueId) == null)) {
      throw const ApiFailure(404);
    }
    final target = 'view:${review.id}:${review.revision}:${issueId ?? ''}';
    final command = await drafts.requests.queue(
      owner,
      target,
      jsonEncode({
        'kind': 'view',
        'id': review.id,
        'expectedRevision': review.revision,
        'clientOperationId': const Uuid().v4(),
        'issueId': ?issueId,
      }),
      () => active,
    );
    await _ack(target, command);
  }

  Future<void> _ack(String target, String command) async {
    requireActive();
    final existing = _acknowledging[target];
    if (existing != null) return existing;
    final attempt = _deliverAck(target, command);
    _acknowledging[target] = attempt;
    try {
      await attempt;
    } finally {
      _acknowledging.remove(target);
    }
  }

  Future<void> _deliverAck(String target, String command) async {
    final data = jsonDecode(command) as ReviewJson;
    final id = data['id'] as String;
    try {
      if (data['kind'] == 'open') {
        final item = items[id];
        if (item == null) throw const ApiFailure(404);
        final opened = await session.openOfficeRequest(scope, id);
        requireActive();
        if (opened.id != id ||
            opened.warehouseId != warehouseId ||
            opened.reviewId != item.reviewId ||
            opened.issueId != item.issueId) {
          throw const ApiFailure(404);
        }
        await drafts.requests.saveInbox(owner, [opened], () => active);
        requireActive();
        items[id] = opened;
      } else {
        await session.writeOfficeReview(
          scope,
          id,
          reply: false,
          command: {
            'expectedRevision': data['expectedRevision'],
            'clientOperationId': data['clientOperationId'],
            'issueId': ?data['issueId'],
          },
        );
        requireActive();
      }
      offline = false;
      await drafts.requests.finish(owner, target, command, () => active);
      _notify();
    } on ApiFailure catch (error) {
      if (!active) rethrow;
      if (error.unavailable) {
        offline = true;
        _notify();
        return;
      }
      if (error.status == 403 || error.status == 404) {
        if (data['kind'] == 'open') {
          final reviewId = items[id]?.reviewId;
          await _removeItem(id);
          if (reviewId != null) await _removeReview(reviewId);
        } else {
          await _removeReview(id);
        }
      } else if (const {400, 409, 422}.contains(error.status)) {
        await drafts.requests.finish(owner, target, command, () => active);
      }
      rethrow;
    }
  }

  OfficeReplyKey key(String reviewId, String issueId) =>
      (owner: owner, review: reviewId, issue: issueId);

  Future<void> replayPending(bool Function() foreground) async {
    if (_draining || !active || !foreground()) return;
    _draining = true;
    try {
      await _restore();
      final changed = <String>{};
      for (final row in await drafts.requests.pending(owner, () => active)) {
        if (!active || !foreground()) break;
        final data = jsonDecode(row.command) as ReviewJson;
        try {
          await _ack(row.target, row.command);
          if (data['kind'] == 'view' && !offline) {
            changed.add(data['id'] as String);
          }
        } on ApiFailure catch (error) {
          if (data['kind'] == 'view' && error.code == 'STALE_REVIEW') {
            changed.add(data['id'] as String);
          }
        } catch (_) {}
      }
      for (final row in await drafts.pending(owner)) {
        if (!active || !foreground()) break;
        try {
          await send(
            key(row.reviewId, row.issueId),
            row.outgoing!,
            foreground: foreground,
          );
        } catch (_) {}
      }
      for (final id in changed) {
        if (!active || !foreground()) break;
        try {
          await detail(id, requireOnline: true);
        } catch (_) {}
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
    if (row == null) return;
    if (foreground?.call() == false) throw const ApiFailure();
    if (row.outgoing != command) throw const ApiFailure(409, 'STALE_REVIEW');
    try {
      await detail(key.review, requireOnline: true);
      requireActive();
      if (foreground?.call() == false) throw const ApiFailure();
      // An advanced revision may be the result of this exact lost-response command.
      await session.writeOfficeReview(
        scope,
        key.review,
        reply: true,
        command: jsonDecode(command) as ReviewJson,
      );
    } on ApiFailure catch (error) {
      if (active && (error.status == 403 || error.status == 404)) {
        await _removeReview(key.review);
      } else if (active && const {400, 409, 422}.contains(error.status)) {
        await drafts.finish(
          key,
          command,
          success: false,
          stale: error.code == 'STALE_REVIEW',
        );
      }
      if (active && error.unavailable) {
        offline = true;
        _notify();
      }
      rethrow;
    }
    requireActive();
    await drafts.finish(key, command, success: true);
    if (!active) return;
    try {
      await detail(key.review, requireOnline: true);
    } catch (_) {}
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    items.clear();
    detailSync.clear();
    cachedDetails.clear();
    super.dispose();
  }
}
