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

  Future<void> send(OfficeReplyKey key, String command) async {
    requireActive();
    if (key.owner != owner) throw const ApiFailure(403);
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
      if (error.code == 'STALE_REVIEW' ||
          error.status == 400 ||
          error.status == 422 ||
          error.code == 'REVIEW_OPERATION_REUSED') {
        await drafts.finish(
          key,
          command,
          success: false,
          stale: error.code == 'STALE_REVIEW',
        );
      }
      rethrow;
    }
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
