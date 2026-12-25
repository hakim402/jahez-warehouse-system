import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/worker_review.dart';
import '../api/worker_api.dart';
import 'worker_database.dart';
import 'office_request_store.dart';

typedef OfficeReplyKey = ({String owner, String review, String issue});

class OfficeReplyStore {
  OfficeReplyStore(this._database);

  final WorkerDatabase _database;
  late final requests = OfficeRequestStore(_database);

  Expression<bool> _matches(OfficeReplies row, OfficeReplyKey key) =>
      row.ownerScope.equals(key.owner) &
      row.reviewId.equals(key.review) &
      row.issueId.equals(key.issue);

  Future<OfficeReplyRow?> read(OfficeReplyKey key) => (_database.select(
    _database.officeReplies,
  )..where((row) => _matches(row, key))).getSingleOrNull();

  SimpleSelectStatement<$OfficeRepliesTable, OfficeReplyRow> _pending(
    String owner,
  ) => _database.select(_database.officeReplies)
    ..where((row) => row.ownerScope.equals(owner) & row.outgoing.isNotNull());

  Future<List<OfficeReplyRow>> pending(String owner) => _pending(owner).get();

  Stream<List<OfficeReplyRow>> watchPending(String owner) =>
      _pending(owner).watch();

  Future<int> countEditable(String owner) {
    final table = _database.officeReplies;
    final count = table.issueId.count();
    return (_database.selectOnly(table)
          ..addColumns([count])
          ..where(table.ownerScope.equals(owner) & table.outgoing.isNull()))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Stream<OfficeReplyRow?> watch(OfficeReplyKey key) => (_database.select(
    _database.officeReplies,
  )..where((row) => _matches(row, key))).watchSingleOrNull();

  Future<void> save(
    OfficeReplyKey key,
    int revision,
    ReviewJson draft, {
    bool rebase = false,
    bool Function()? active,
  }) => _database.transaction(() async {
    final previous = await read(key);
    if (previous?.outgoing != null || active?.call() == false) return;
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
    if (active?.call() == false) throw const ApiFailure(401);
  });

  Future<String> freeze(
    OfficeReplyKey key,
    int revision,
    String note,
    List<ReviewJson> lines, {
    bool Function()? active,
  }) => _database.transaction(() async {
    if (active?.call() == false) throw const ApiFailure(401);
    final row = await read(key);
    if (active?.call() == false) throw const ApiFailure(401);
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
    if (active?.call() == false) throw const ApiFailure(401);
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

  Future<void> purgeEditable() => _database.transaction(() async {
    await requests.purge();
    await (_database.delete(
      _database.officeReplies,
    )..where((row) => row.outgoing.isNull())).go();
  });
}
