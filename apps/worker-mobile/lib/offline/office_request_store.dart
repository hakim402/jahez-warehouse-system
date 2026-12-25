import 'dart:convert';

import 'package:drift/drift.dart';

import '../api/receipt_sync.dart';
import '../api/worker_api.dart';
import '../api/worker_review.dart';
import 'worker_database.dart';

typedef OfficeSnapshot = ({
  WorkerReview review,
  ReceiptAcknowledgment receipt,
  DateTime checkedAt,
});

class OfficeRequestStore {
  OfficeRequestStore(this.database);
  final WorkerDatabase database;

  Future<T> guarded<T>(bool Function() active, Future<T> Function() action) =>
      database.transaction(() async {
        if (!active()) throw const ApiFailure(401);
        final result = await action();
        if (!active()) throw const ApiFailure(401);
        return result;
      });

  Future<(List<WorkerInboxItem>, OfficeInboxState?)> inbox(
    String owner,
    bool Function() active,
  ) => guarded(active, () async {
    final rows = await (database.select(
      database.officeInboxCache,
    )..where((row) => row.ownerScope.equals(owner))).get();
    final state = await (database.select(
      database.officeInboxStates,
    )..where((row) => row.ownerScope.equals(owner))).getSingleOrNull();
    return (
      rows
          .map((row) => WorkerInboxItem(jsonDecode(row.snapshot) as ReviewJson))
          .toList(),
      state,
    );
  });

  Future<void> saveInbox(
    String owner,
    Iterable<WorkerInboxItem> items,
    bool Function() active, {
    DateTime? checkedAt,
    String? cursor,
    bool partial = false,
  }) => guarded(active, () async {
    for (final item in items) {
      await database
          .into(database.officeInboxCache)
          .insertOnConflictUpdate(
            OfficeInboxCacheCompanion.insert(
              ownerScope: owner,
              itemId: item.id,
              snapshot: jsonEncode(item.toJson()),
            ),
          );
    }
    if (checkedAt != null) {
      await database
          .into(database.officeInboxStates)
          .insertOnConflictUpdate(
            OfficeInboxStatesCompanion.insert(
              ownerScope: owner,
              checkedAt: checkedAt,
              cursor: Value(cursor),
              partial: Value(partial),
            ),
          );
    }
  });

  Future<OfficeSnapshot?> detail(
    String owner,
    String id,
    bool Function() active,
  ) => guarded(active, () async {
    final row =
        await (database.select(database.officeReviewCache)..where(
              (row) => row.ownerScope.equals(owner) & row.reviewId.equals(id),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    return (
      review: WorkerReview(jsonDecode(row.review) as ReviewJson),
      receipt: ReceiptAcknowledgment.fromJson(
        jsonDecode(row.receipt) as ReviewJson,
      ),
      checkedAt: row.checkedAt,
    );
  });

  Future<void> saveDetail(
    String owner,
    OfficeSnapshot snapshot,
    bool Function() active,
  ) => guarded(active, () async {
    await database
        .into(database.officeReviewCache)
        .insertOnConflictUpdate(
          OfficeReviewCacheCompanion.insert(
            ownerScope: owner,
            reviewId: snapshot.review.id,
            review: jsonEncode(snapshot.review.toJson()),
            receipt: jsonEncode(snapshot.receipt.toJson()),
            checkedAt: snapshot.checkedAt,
          ),
        );
  });

  Future<String> queue(
    String owner,
    String target,
    String command,
    bool Function() active,
  ) => guarded(active, () async {
    final previous =
        await (database.select(database.officeAcknowledgments)..where(
              (row) => row.ownerScope.equals(owner) & row.target.equals(target),
            ))
            .getSingleOrNull();
    if (previous != null) return previous.command;
    await database
        .into(database.officeAcknowledgments)
        .insert(
          OfficeAcknowledgmentsCompanion.insert(
            ownerScope: owner,
            target: target,
            command: command,
          ),
        );
    return command;
  });

  Future<List<OfficeAcknowledgment>> pending(
    String owner,
    bool Function() active,
  ) => guarded(
    active,
    () => (database.select(
      database.officeAcknowledgments,
    )..where((row) => row.ownerScope.equals(owner))).get(),
  );

  Future<void> finish(
    String owner,
    String target,
    String command,
    bool Function() active,
  ) => guarded(active, () async {
    await (database.delete(database.officeAcknowledgments)..where(
          (row) =>
              row.ownerScope.equals(owner) &
              row.target.equals(target) &
              row.command.equals(command),
        ))
        .go();
  });

  Future<void> removeItem(String owner, String id, bool Function() active) =>
      guarded(active, () async {
        await (database.delete(database.officeInboxCache)..where(
              (row) => row.ownerScope.equals(owner) & row.itemId.equals(id),
            ))
            .go();
        await (database.delete(database.officeAcknowledgments)..where(
              (row) =>
                  row.ownerScope.equals(owner) & row.target.equals('open:$id'),
            ))
            .go();
      });

  Future<void> removeReview(String owner, String id, bool Function() active) =>
      guarded(active, () async {
        final (items, _) = await inbox(owner, active);
        for (final item in items.where((item) => item.reviewId == id)) {
          await removeItem(owner, item.id, active);
        }
        final cached =
            await (database.select(database.officeReviewCache)..where(
                  (row) =>
                      row.ownerScope.equals(owner) & row.reviewId.equals(id),
                ))
                .getSingleOrNull();
        final receiptId =
            (jsonDecode(cached?.review ?? '{}')
                as Map<String, Object?>)['receiptId'];
        if (receiptId is String) {
          await (database.delete(database.receiptEvidenceCache)..where(
                (row) =>
                    row.ownerScope.equals(owner) &
                    row.receiptId.equals(receiptId),
              ))
              .go();
        }
        await (database.delete(database.officeReviewCache)..where(
              (row) => row.ownerScope.equals(owner) & row.reviewId.equals(id),
            ))
            .go();
        await (database.delete(database.officeAcknowledgments)..where(
              (row) =>
                  row.ownerScope.equals(owner) & row.target.like('view:$id:%'),
            ))
            .go();
        await (database.delete(database.officeReplies)..where(
              (row) => row.ownerScope.equals(owner) & row.reviewId.equals(id),
            ))
            .go();
      });

  Future<void> purge({String? owner}) => database.transaction(() async {
    if (owner != null) {
      await (database.delete(
        database.officeReplies,
      )..where((row) => row.ownerScope.equals(owner))).go();
    }
    for (final table in [
      'office_inbox_cache',
      'office_inbox_states',
      'office_review_cache',
      'office_acknowledgments',
      'receipt_evidence_cache',
    ]) {
      await database.customStatement(
        'DELETE FROM $table${owner == null ? '' : ' WHERE owner_scope = ?'}',
        owner == null ? [] : [owner],
      );
    }
  });
}
