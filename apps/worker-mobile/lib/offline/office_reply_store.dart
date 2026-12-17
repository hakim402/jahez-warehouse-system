import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/worker_review.dart';
import 'worker_database.dart';

typedef OfficeReplyKey = ({String owner, String review, String issue});

class OfficeReplyStore {
  OfficeReplyStore(this._database);

  final WorkerDatabase _database;

  Expression<bool> _matches(OfficeReplies row, OfficeReplyKey key) =>
      row.ownerScope.equals(key.owner) &
      row.reviewId.equals(key.review) &
      row.issueId.equals(key.issue);

  Future<OfficeReplyRow?> read(OfficeReplyKey key) => (_database.select(
    _database.officeReplies,
  )..where((row) => _matches(row, key))).getSingleOrNull();

  Future<void> save(
    OfficeReplyKey key,
    int revision,
    ReviewJson draft, {
    bool rebase = false,
  }) => _database.transaction(() async {
    final previous = await read(key);
    if (previous?.outgoing != null) return;
    await _database
        .into(_database.officeReplies)
        .insertOnConflictUpdate(
          OfficeRepliesCompanion.insert(
            ownerScope: key.owner,
            reviewId: key.review,
            issueId: key.issue,
            revision: rebase ? revision : previous?.revision ?? revision,
            draft: jsonEncode(draft),
            needsRebase: Value(!rebase && (previous?.needsRebase ?? false)),
          ),
        );
  });

  Future<String> freeze(
    OfficeReplyKey key,
    int revision,
    String note,
    List<ReviewJson> lines,
  ) => _database.transaction(() async {
    final row = await read(key);
    if (row == null) throw StateError('Missing reply draft');
    if (row.outgoing case final String command) return command;
    if (row.needsRebase || row.revision != revision) {
      throw StateError(
        'Reply draft must be reviewed against the current revision',
      );
    }
    final command = jsonEncode({
      'clientOperationId': const Uuid().v4(),
      'expectedRevision': revision,
      'issueId': key.issue,
      'note': note,
      if (lines.isNotEmpty) 'lines': lines,
    });
    await (_database.update(_database.officeReplies)
          ..where((row) => _matches(row, key)))
        .write(OfficeRepliesCompanion(outgoing: Value(command)));
    return command;
  });

  Future<void> finish(
    OfficeReplyKey key,
    String command, {
    required bool success,
    bool stale = false,
  }) async {
    final rows = _database.officeReplies;
    Expression<bool> known(OfficeReplies row) =>
        _matches(row, key) & row.outgoing.equals(command);
    if (success) {
      await (_database.delete(rows)..where(known)).go();
    } else {
      await (_database.update(rows)..where(known)).write(
        OfficeRepliesCompanion(
          outgoing: const Value(null),
          needsRebase: Value(stale),
        ),
      );
    }
  }

  Future<void> purgeEditable() async {
    await (_database.delete(
      _database.officeReplies,
    )..where((row) => row.outgoing.isNull())).go();
  }
}
