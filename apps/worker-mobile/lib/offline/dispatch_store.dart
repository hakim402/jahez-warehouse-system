import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/dispatch.dart';
import '../api/stock_age.dart';
import 'worker_database.dart';

typedef SavedDispatch = ({
  DispatchDraft draft,
  String? operation,
  Map<String, Object?>? request,
  DispatchPacking? packing,
});

class DispatchStore {
  DispatchStore(this._database);

  final WorkerDatabase _database;

  Future<List<WorkerStock>?> stock(String scope) async {
    final table = _database.dispatchStocks;
    final row = await (_database.select(
      table,
    )..where((row) => row.scope.equals(scope))).getSingleOrNull();
    return row == null
        ? null
        : (jsonDecode(row.snapshot) as List)
              .cast<Map<String, Object?>>()
              .map(WorkerStock.fromJson)
              .toList();
  }

  Future<void> cache(
    String scope,
    List<WorkerStock> rows,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    await _database
        .into(_database.dispatchStocks)
        .insertOnConflictUpdate(
          DispatchStocksCompanion.insert(
            scope: scope,
            snapshot: jsonEncode(rows.map((row) => row.toJson()).toList()),
          ),
        );
  });

  /// Cached age snapshot; rows older than [maxAge] are dropped instead of shown.
  Future<(List<StockAgeLot>, DateTime)?> stockAge(
    String scope, {
    Duration maxAge = const Duration(days: 7),
  }) async {
    final table = _database.stockAgeCache;
    final row = await (_database.select(
      table,
    )..where((row) => row.scope.equals(scope))).getSingleOrNull();
    if (row == null) return null;
    if (DateTime.now().toUtc().difference(row.checkedAt.toUtc()) > maxAge) {
      await (_database.delete(table)..where((row) => row.scope.equals(scope)))
          .go();
      return null;
    }
    return (
      (jsonDecode(row.snapshot) as List)
          .cast<Map<String, Object?>>()
          .map(StockAgeLot.fromJson)
          .toList(),
      row.checkedAt.toUtc(),
    );
  }

  Future<void> cacheAge(
    String scope,
    List<StockAgeLot> rows,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    await _database.into(_database.stockAgeCache).insertOnConflictUpdate(
      StockAgeCacheCompanion.insert(
        scope: scope,
        snapshot: jsonEncode(rows.map((row) => row.toJson()).toList()),
        checkedAt: DateTime.now().toUtc(),
      ),
    );
  });

  Future<SavedDispatch?> read(String owner) async {
    final row = await _row(owner);
    if (row == null) return null;
    return (
      draft: DispatchDraft.fromJson(
        jsonDecode(row.snapshot) as Map<String, Object?>,
      ),
      operation: row.operationId,
      request: row.request == null
          ? null
          : jsonDecode(row.request!) as Map<String, Object?>,
      packing: row.acknowledgment == null
          ? null
          : DispatchPacking.fromJson(
              jsonDecode(row.acknowledgment!) as Map<String, Object?>,
            ),
    );
  }

  Future<void> save(
    String owner,
    DispatchDraft draft,
    bool Function() active,
  ) => _database.transaction(() async {
    final current = await _row(owner);
    if (!active() || current?.operationId != null) {
      throw StateError('The dispatch is locked');
    }
    await _database
        .into(_database.dispatchDrafts)
        .insertOnConflictUpdate(
          DispatchDraftsCompanion.insert(
            ownerScope: owner,
            snapshot: jsonEncode(draft.toJson()),
          ),
        );
  });

  Future<SavedDispatch> reserve(
    String owner,
    String warehouse,
    bool Function() active,
  ) => _database.transaction(() async {
    final saved = await read(owner);
    if (!active() ||
        saved == null ||
        saved.draft.cartons <= 0 ||
        saved.packing != null) {
      throw StateError('The dispatch is no longer ready');
    }
    if (saved.operation != null) return saved;
    final operation = const Uuid().v4();
    final request = saved.draft.request(warehouse, operation);
    final table = _database.dispatchDrafts;
    await (_database.update(
      table,
    )..where((row) => row.ownerScope.equals(owner))).write(
      DispatchDraftsCompanion(
        operationId: Value(operation),
        request: Value(jsonEncode(request)),
      ),
    );
    return (
      draft: saved.draft,
      operation: operation,
      request: request,
      packing: null,
    );
  });

  Future<void> reject(String owner, String operation) => _writeResult(
    owner,
    operation,
    const DispatchDraftsCompanion(
      operationId: Value(null),
      request: Value(null),
    ),
  );

  Future<void> complete(
    String owner,
    String operation,
    DispatchPacking packed,
  ) => _writeResult(
    owner,
    operation,
    DispatchDraftsCompanion(acknowledgment: Value(jsonEncode(packed.toJson()))),
  );

  Future<void> _writeResult(
    String owner,
    String operation,
    DispatchDraftsCompanion update,
  ) async {
    final table = _database.dispatchDrafts;
    final changed =
        await (_database.update(table)..where(
              (row) =>
                  row.ownerScope.equals(owner) &
                  row.operationId.equals(operation) &
                  row.acknowledgment.isNull(),
            ))
            .write(update);
    if (changed != 1) throw StateError('The dispatch request changed');
  }

  Future<void> dismissPacking(
    String owner,
    String packingId,
    bool Function() active,
  ) => _database.transaction(() async {
    final saved = await read(owner);
    if (!active() || saved?.packing?.id != packingId) return;
    final table = _database.dispatchDrafts;
    await (_database.delete(
      table,
    )..where((row) => row.ownerScope.equals(owner))).go();
  });

  Future<void> purge() => _database.transaction(() async {
    await _database.delete(_database.dispatchStocks).go();
    await _database.delete(_database.stockAgeCache).go();
    final table = _database.dispatchDrafts;
    // Only unresolved requests need to survive sign-out for safe replay by the original worker.
    await (_database.delete(table)..where(
          (row) => row.operationId.isNull() | row.acknowledgment.isNotNull(),
        ))
        .go();
  });

  Future<DispatchDraftRow?> _row(String owner) {
    final table = _database.dispatchDrafts;
    return (_database.select(
      table,
    )..where((row) => row.ownerScope.equals(owner))).getSingleOrNull();
  }
}
