import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/worker_order.dart';
import '../api/receipt_sync.dart';
import 'receiving_receipt.dart';
import 'customer_delivery.dart';
import 'worker_database.dart';

export 'receiving_receipt.dart';

class CachedReceiving {
  const CachedReceiving(this.orders, this.drafts, {this.receipts = const {}});

  final List<WorkerOrder> orders;
  final Map<String, ReceiptDraft> drafts;
  final Map<String, LocalReceipt> receipts;
}

class ReceivingStore {
  ReceivingStore(this._database);

  final WorkerDatabase _database;

  Future<List<CustomerDelivery>> customerDrafts(String scope) async =>
      (await (_database.select(_database.receiptDrafts)..where(
                (r) => r.scope.equals(scope) & r.orderId.like('customer:%'),
              ))
              .get())
          .map(
            (r) => CustomerDelivery(
              jsonDecode(r.snapshot) as Map<String, Object?>,
            ),
          )
          .toList();

  Future<void> saveCustomerDraft(
    String scope,
    CustomerDelivery delivery,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    final pending = await (_database.select(
      _database.localReceipts,
    )..where((r) => r.operationId.equals(delivery.id))).getSingleOrNull();
    final synced = await (_database.select(
      _database.syncedReceipts,
    )..where((r) => r.operationId.equals(delivery.id))).getSingleOrNull();
    if (pending != null || synced != null || !active()) return;
    await _database
        .into(_database.receiptDrafts)
        .insertOnConflictUpdate(
          ReceiptDraftsCompanion.insert(
            scope: scope,
            orderId: 'customer:${delivery.id}',
            draftId: delivery.id,
            snapshot: jsonEncode(delivery.data),
            cartonEdits: '{}',
          ),
        );
  });

  Future<bool> deleteCustomerDraft(
    String scope,
    String ownerScope,
    String id,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return false;
    final draft =
        await (_database.select(_database.receiptDrafts)..where(
              (row) =>
                  row.scope.equals(scope) &
                  row.orderId.equals('customer:$id') &
                  row.draftId.equals(id),
            ))
            .getSingleOrNull();
    if (draft == null) return false;
    final pending = await (_database.select(
      _database.localReceipts,
    )..where((row) => row.operationId.equals(id))).getSingleOrNull();
    final synced = await (_database.select(
      _database.syncedReceipts,
    )..where((row) => row.operationId.equals(id))).getSingleOrNull();
    if (pending != null || synced != null || !active()) return false;
    final photos =
        await (_database.select(_database.receiptPhotos)..where(
              (row) =>
                  row.ownerScope.equals(ownerScope) &
                  row.operationId.equals(id),
            ))
            .get();
    for (final photo in photos) {
      await (_database.delete(
        _database.receiptPhotoBytes,
      )..where((row) => row.photoId.equals(photo.id))).go();
    }
    await (_database.delete(_database.receiptPhotos)..where(
          (row) =>
              row.ownerScope.equals(ownerScope) & row.operationId.equals(id),
        ))
        .go();
    await (_database.delete(_database.receiptDrafts)..where(
          (row) =>
              row.scope.equals(scope) &
              row.orderId.equals('customer:$id') &
              row.draftId.equals(id),
        ))
        .go();
    return true;
  });

  Future<({int orders, int receipts})> homeCounts(
    String scope,
    String ownerScope,
  ) => _database.transaction(() async {
    final orders = await _database.cachedOrders
        .count(where: (row) => row.scope.equals(scope))
        .getSingle();
    final receipts = await _database.localReceipts
        .count(where: (row) => row.ownerScope.equals(ownerScope))
        .getSingle();
    return (orders: orders, receipts: receipts);
  });

  Future<CachedReceiving> read(String scope, {String? ownerScope}) =>
      _database.transaction(() async {
        final queue =
            await (_database.select(_database.cachedOrders)
                  ..where((row) => row.scope.equals(scope))
                  ..orderBy([(row) => OrderingTerm.asc(row.position)]))
                .get();
        final drafts = await (_database.select(
          _database.receiptDrafts,
        )..where((row) => row.scope.equals(scope))).get();
        return CachedReceiving(
          queue.map((row) => _decodeOrder(row.snapshot)).toList(),
          {
            for (final row in drafts)
              if (!row.orderId.startsWith('customer:'))
                row.orderId: _decodeDraft(row),
          },
          receipts: ownerScope == null
              ? const {}
              : {
                  for (final row in await (_database.select(
                    _database.localReceipts,
                  )..where((row) => row.ownerScope.equals(ownerScope))).get())
                    if (!row.orderId.startsWith('customer:'))
                      row.orderId: _decodeReceipt(row),
                },
        );
      });

  Future<void> replaceQueue(
    String scope,
    List<WorkerOrder> orders,
    bool Function() active,
  ) {
    final ids = orders.map((order) => order.id).toSet();
    if (ids.length != orders.length) {
      throw const FormatException('Duplicate receiving order');
    }
    return _database.transaction(() async {
      if (!active()) return;
      await (_database.delete(
        _database.cachedOrders,
      )..where((row) => row.scope.equals(scope))).go();
      await _database.batch((batch) {
        batch.insertAll(_database.cachedOrders, [
          for (final (index, order) in orders.indexed)
            CachedOrdersCompanion.insert(
              scope: scope,
              orderId: order.id,
              snapshot: jsonEncode(order.toJson()),
              position: index,
            ),
        ]);
      });
    });
  }

  Future<List<LocalReceipt>> pendingReceipts(String ownerScope) async =>
      (await (_database.select(
            _database.localReceipts,
          )..where((row) => row.ownerScope.equals(ownerScope))).get())
          .map(_decodeReceipt)
          .toList();

  Future<List<LocalReceipt>> receiptHistory(String ownerScope) =>
      _database.transaction(() async {
        final rows = await (_database.select(
          _database.syncedReceipts,
        )..where((row) => row.ownerScope.equals(ownerScope))).get();
        final receipts = [
          ...await pendingReceipts(ownerScope),
          for (final row in rows)
            LocalReceipt(
              _decodeOrder(row.snapshot),
              jsonDecode(row.payload) as Map<String, Object?>,
              acknowledgment: ReceiptAcknowledgment.fromJson(
                jsonDecode(row.acknowledgment) as Map<String, Object?>,
              ),
            ),
        ];
        receipts.sort(
          (a, b) => (b.payload['receivedAt'] as String).compareTo(
            a.payload['receivedAt'] as String,
          ),
        );
        return receipts;
      });

  Future<void> approveReceipt(
    String owner,
    String operationId,
    bool Function() active,
  ) async {
    if (!active()) return;
    await (_database.update(_database.localReceipts)..where(
          (row) =>
              row.ownerScope.equals(owner) &
              row.operationId.equals(operationId),
        ))
        .write(const LocalReceiptsCompanion(needsReview: Value(false)));
  }

  Future<void> failReceipt(
    String owner,
    String operationId,
    int status,
    bool retryable,
    bool Function() active,
  ) async {
    if (!active()) return;
    await (_database.update(_database.localReceipts)..where(
          (row) =>
              row.ownerScope.equals(owner) &
              row.operationId.equals(operationId),
        ))
        .write(
          LocalReceiptsCompanion(
            failureStatus: Value(status),
            retryable: Value(retryable),
          ),
        );
  }

  Future<void> acceptReceipt(
    String scope,
    String owner,
    String operationId,
    ReceiptAcknowledgment acknowledgment,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    final row =
        await (_database.select(_database.localReceipts)..where(
              (row) =>
                  row.ownerScope.equals(owner) &
                  row.operationId.equals(operationId),
            ))
            .getSingleOrNull();
    if (row == null || !active()) return;
    await _database
        .into(_database.syncedReceipts)
        .insert(
          SyncedReceiptsCompanion.insert(
            operationId: row.operationId,
            ownerScope: row.ownerScope,
            snapshot: row.snapshot,
            payload: row.payload,
            acknowledgment: jsonEncode(acknowledgment.toJson()),
          ),
        );
    // A cached quantity from before acceptance must not start another receipt.
    await (_database.delete(_database.cachedOrders)..where(
          (cache) =>
              cache.scope.equals(scope) & cache.orderId.equals(row.orderId),
        ))
        .go();
    await (_database.delete(
      _database.localReceipts,
    )..where((pending) => pending.operationId.equals(operationId))).go();
  });

  Future<ReceivingCursor?> readCursor(String scope) => (_database.select(
    _database.receivingCursors,
  )..where((row) => row.scope.equals(scope))).getSingleOrNull();

  Future<void> applyChangePage(
    String scope,
    String cursorScope,
    int position,
    List<WorkerOrder>? orders,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    if (orders != null) await replaceQueue(scope, orders, active);
    if (!active()) return;
    await _database
        .into(_database.receivingCursors)
        .insertOnConflictUpdate(
          ReceivingCursorsCompanion.insert(
            scope: cursorScope,
            position: position,
            checkedAt: DateTime.now().toUtc(),
          ),
        );
  });

  Future<ReceiptDraft?> saveCartons(
    String scope,
    WorkerOrder order,
    WorkerOrderLine line,
    int cartons,
    bool Function() active, {
    String? ownerScope,
  }) {
    if (cartons < 0 || cartons > line.maximumReceiptCartons) {
      throw ArgumentError('Invalid carton draft update');
    }
    return _updateDraft(scope, ownerScope, order, line, active, (draft) {
      final previous = draft.details[line.id];
      var details = draft.details;
      if (previous != null && previous.packs.isNotEmpty) {
        final pack = previous.packs.single;
        details = {
          ...details,
          line.id: cartons == 0
              ? const ReceiptLineDetails()
              : ReceiptLineDetails(
                  packs: [
                    ReceiptPack(
                      cartons,
                      pack.pieces,
                      pack.actual,
                      countedUnits: pack.pieces == null
                          ? pack.countedUnits
                          : null,
                    ),
                  ],
                ),
        };
      }
      return ReceiptDraft(
        draft.id,
        draft.order,
        {...draft.cartons, line.id: cartons},
        details: details,
        workerNote: draft.workerNote,
        unexpected: draft.unexpected,
      );
    });
  }

  Future<ReceiptDraft?> saveDetails(
    String scope,
    String ownerScope,
    WorkerOrder order,
    WorkerOrderLine line,
    ReceiptLineDetails details,
    bool Function() active,
  ) => _updateDraft(
    scope,
    ownerScope,
    order,
    line,
    active,
    (draft) => ReceiptDraft(
      draft.id,
      draft.order,
      {
        ...draft.cartons,
        if (details.packs.isNotEmpty)
          line.id: details.packs.fold<int>(0, (sum, p) => sum + p.cartons),
      },
      workerNote: draft.workerNote,
      unexpected: draft.unexpected,
      details: {...draft.details, line.id: details},
    ),
  );

  Future<ReceiptDraft?> saveNote(
    String scope,
    String ownerScope,
    WorkerOrder order,
    String note,
    bool Function() active,
  ) => _updateDraft(
    scope,
    ownerScope,
    order,
    order.lines.first,
    active,
    (draft) => ReceiptDraft(
      draft.id,
      draft.order,
      draft.cartons,
      details: draft.details,
      workerNote: note.trim(),
      unexpected: draft.unexpected,
    ),
  );

  Future<ReceiptDraft?> saveUnexpected(
    String scope,
    String ownerScope,
    WorkerOrder order,
    List<UnexpectedReceiptItem> items,
    bool Function() active,
  ) {
    if (items.length > 250 ||
        items.any(
          (item) =>
              !item.valid ||
              item.orderLineId != null &&
                  !order.lines.any((line) => line.id == item.orderLineId),
        ) ||
        items.map((item) => item.id).toSet().length != items.length) {
      throw ArgumentError('Invalid unexpected products');
    }
    return _database.transaction(() async {
      final previous = await _draft(scope, order.id);
      final next = await _updateDraft(
        scope,
        ownerScope,
        order,
        order.lines.first,
        active,
        (draft) => ReceiptDraft(
          draft.id,
          draft.order,
          draft.cartons,
          details: draft.details,
          workerNote: draft.workerNote,
          unexpected: items,
        ),
      );
      if (next == null) return null;
      final removed =
          previous?.unexpected
              .where((item) => !items.any((v) => v.id == item.id))
              .map((item) => item.id)
              .toList() ??
          [];
      if (removed.isNotEmpty) {
        final photos =
            await (_database.select(_database.receiptPhotos)..where(
                  (row) =>
                      row.ownerScope.equals(ownerScope) &
                      row.operationId.equals(next.id) &
                      row.orderLineId.isIn(removed),
                ))
                .get();
        final ids = photos.map((photo) => photo.id).toList();
        await (_database.delete(
          _database.receiptPhotoBytes,
        )..where((row) => row.photoId.isIn(ids))).go();
        await (_database.delete(
          _database.receiptPhotos,
        )..where((row) => row.id.isIn(ids))).go();
      }
      return next;
    });
  }

  Future<ReceiptDraft?> _updateDraft(
    String scope,
    String? ownerScope,
    WorkerOrder order,
    WorkerOrderLine line,
    bool Function() active,
    ReceiptDraft Function(ReceiptDraft) update,
  ) => _database.transaction(() async {
    if (!active()) return null;
    if (!order.lines.any((item) => item.id == line.id)) {
      throw ArgumentError('Invalid receiving order line');
    }
    if (ownerScope != null && await _receipt(ownerScope, order.id) != null) {
      return null;
    }
    final draft = await _draft(scope, order.id);
    if (!active()) return null;
    final next = update(
      draft ?? ReceiptDraft(const Uuid().v4(), order, const {}),
    );
    await _database
        .into(_database.receiptDrafts)
        .insertOnConflictUpdate(
          ReceiptDraftsCompanion.insert(
            scope: scope,
            orderId: order.id,
            draftId: next.id,
            snapshot: jsonEncode(next.order.toJson()),
            cartonEdits: jsonEncode(next.cartons),
            lineDetails: Value(
              jsonEncode({
                if (next.workerNote.isNotEmpty) '_workerNote': next.workerNote,
                if (next.unexpected.isNotEmpty)
                  '_unexpected': [
                    for (final item in next.unexpected)
                      item.toJson(local: true),
                  ],
                ...next.details.map(
                  (id, details) => MapEntry(id, details.toJson()),
                ),
              }),
            ),
          ),
        );
    return next;
  });

  Future<LocalReceipt?> confirmCustomer(
    String scope,
    String owner,
    String warehouse,
    String id,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return null;
    final key = 'customer:$id';
    final existing = await _receipt(owner, key);
    if (existing != null) return _decodeReceipt(existing);
    final stored =
        await (_database.select(_database.receiptDrafts)..where(
              (r) =>
                  r.scope.equals(scope) &
                  r.orderId.equals(key) &
                  r.draftId.equals(id),
            ))
            .getSingleOrNull();
    if (stored == null || !active()) return null;
    final draft = CustomerDelivery(
      jsonDecode(stored.snapshot) as Map<String, Object?>,
    );
    if (!draft.valid) throw ArgumentError('Invalid customer delivery');
    final order = draft.historyOrder;
    final payload = draft.payload(warehouse);
    await _database
        .into(_database.localReceipts)
        .insert(
          LocalReceiptsCompanion.insert(
            ownerScope: owner,
            orderId: key,
            operationId: id,
            snapshot: jsonEncode(order.toJson()),
            payload: jsonEncode(payload),
          ),
        );
    await (_database.delete(
      _database.receiptDrafts,
    )..where((r) => r.scope.equals(scope) & r.orderId.equals(key))).go();
    return LocalReceipt(order, payload);
  });

  Future<LocalReceipt?> confirm(
    String scope,
    String ownerScope,
    String warehouseId,
    WorkerOrder order,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return null;
    final existing = await _receipt(ownerScope, order.id);
    if (existing != null) return _decodeReceipt(existing);
    final draft =
        await _draft(scope, order.id) ??
        ReceiptDraft(const Uuid().v4(), order, const {});
    if (!active()) return null;
    if (order.lines.any((line) => !draft.cartons.containsKey(line.id))) {
      throw StateError('Every product count must be checked');
    }
    final lines = draft.delivery;
    final delivered = lines.where((line) => line.cartons > 0).toList();
    if (delivered.isEmpty && draft.unexpected.isEmpty ||
        lines.any((line) => !line.isValid) ||
        draft.unexpected.any((item) => !item.valid)) {
      throw ArgumentError('Invalid receipt quantities or volume');
    }
    if (delivered.fold<int>(0, (sum, line) => sum + line.packs.length) +
            draft.unexpected.length >
        250) {
      throw ArgumentError('Too many receipt lines');
    }
    final payload = <String, Object?>{
      'clientOperationId': draft.id,
      'warehouseId': warehouseId,
      'orderId': order.id,
      'receivedAt': DateTime.now().toUtc().toIso8601String(),
      if (draft.workerNote.isNotEmpty) 'workerNote': draft.workerNote,
      'lines': [
        ...delivered.expand((line) => line.submissionLines),
        ...draft.unexpected.map((item) => item.toJson()),
      ],
    };
    await _database
        .into(_database.localReceipts)
        .insert(
          LocalReceiptsCompanion.insert(
            ownerScope: ownerScope,
            orderId: order.id,
            operationId: draft.id,
            snapshot: jsonEncode(draft.order.toJson()),
            payload: jsonEncode(payload),
          ),
        );
    await (_database.delete(_database.receiptDrafts)..where(
          (row) => row.scope.equals(scope) & row.orderId.equals(order.id),
        ))
        .go();
    return LocalReceipt(draft.order, payload);
  });

  Future<ReceiptDraft?> _draft(String scope, String orderId) async {
    final row =
        await (_database.select(_database.receiptDrafts)..where(
              (row) => row.scope.equals(scope) & row.orderId.equals(orderId),
            ))
            .getSingleOrNull();
    return row == null ? null : _decodeDraft(row);
  }

  Future<LocalReceiptRow?> _receipt(String ownerScope, String orderId) =>
      (_database.select(_database.localReceipts)..where(
            (row) =>
                row.ownerScope.equals(ownerScope) & row.orderId.equals(orderId),
          ))
          .getSingleOrNull();

  Future<int> countDrafts(String scope) async {
    final count = _database.receiptDrafts.orderId.count();
    final scopeRows =
        await (_database.selectOnly(_database.receiptDrafts)
              ..addColumns([count])
              ..where(_database.receiptDrafts.scope.equals(scope)))
            .getSingle();
    return scopeRows.read(count) ?? 0;
  }

  Future<void> purge() => _database.transaction(() async {
    // Confirmed receipts must remain available to the original worker for sync.
    final drafts = _database.selectOnly(_database.receiptDrafts)
      ..addColumns([_database.receiptDrafts.draftId]);
    final draftPhotos = _database.selectOnly(_database.receiptPhotos)
      ..addColumns([_database.receiptPhotos.id])
      ..where(_database.receiptPhotos.operationId.isInQuery(drafts));
    await (_database.delete(
      _database.receiptPhotoBytes,
    )..where((row) => row.photoId.isInQuery(draftPhotos))).go();
    await (_database.delete(
      _database.receiptPhotos,
    )..where((row) => row.operationId.isInQuery(drafts))).go();
    await _database.delete(_database.receiptDrafts).go();
    await _database.delete(_database.cachedOrders).go();
  });

  Future<void> close() => _database.close();

  WorkerOrder _decodeOrder(String stored) =>
      WorkerOrder.fromJson(jsonDecode(stored) as Map<String, Object?>);

  ReceiptDraft _decodeDraft(ReceiptDraftRow row) {
    final metadata =
        jsonDecode(row.lineDetails ?? '{}') as Map<String, Object?>;
    final note = metadata.remove('_workerNote') as String? ?? '';
    final unexpected = (metadata.remove('_unexpected') as List? ?? [])
        .map(
          (item) => UnexpectedReceiptItem.fromJson(
            (item as Map).cast<String, Object?>(),
          ),
        )
        .toList();
    return ReceiptDraft(
      row.draftId,
      _decodeOrder(row.snapshot),
      (jsonDecode(row.cartonEdits) as Map<String, Object?>).cast<String, int>(),
      workerNote: note,
      unexpected: unexpected,
      details: metadata.map(
        (id, data) => MapEntry(
          id,
          ReceiptLineDetails.fromJson(data as Map<String, Object?>),
        ),
      ),
    );
  }

  LocalReceipt _decodeReceipt(LocalReceiptRow row) => LocalReceipt(
    _decodeOrder(row.snapshot),
    jsonDecode(row.payload) as Map<String, Object?>,
    needsReview: row.needsReview,
    failureStatus: row.failureStatus,
    retryable: row.retryable,
  );
}
