import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/receipt_evidence.dart';
import '../api/worker_order.dart';
import 'worker_database.dart';

class ReceiptPhotoStore {
  ReceiptPhotoStore(this._database);

  final WorkerDatabase _database;

  Future<List<ReceiptPhoto>> list(String owner, {String? operationId}) =>
      (_database.select(_database.receiptPhotos)
            ..where(
              (row) => operationId == null
                  ? row.ownerScope.equals(owner)
                  : row.ownerScope.equals(owner) &
                        row.operationId.equals(operationId),
            )
            ..orderBy([(row) => OrderingTerm.asc(row.capturedAt)]))
          .get();

  Future<List<ReceiptPhoto>> forDraft(
    String owner,
    String scope,
    String orderId,
  ) async {
    final draft = await _draft(scope, orderId);
    return draft == null ? [] : list(owner, operationId: draft.draftId);
  }

  Future<({String manifest, DateTime checkedAt})?> evidenceCache(
    String owner,
    String receiptId,
  ) async {
    final row =
        await (_database.select(_database.receiptEvidenceCache)..where(
              (row) =>
                  row.ownerScope.equals(owner) &
                  row.receiptId.equals(receiptId),
            ))
            .getSingleOrNull();
    return row == null
        ? null
        : (manifest: row.manifest, checkedAt: row.checkedAt);
  }

  Future<void> saveEvidenceCache(
    String owner,
    String receiptId,
    String manifest,
    DateTime checkedAt,
  ) => _database
      .into(_database.receiptEvidenceCache)
      .insertOnConflictUpdate(
        ReceiptEvidenceCacheCompanion.insert(
          ownerScope: owner,
          receiptId: receiptId,
          manifest: manifest,
          checkedAt: checkedAt,
        ),
      );

  Future<void> removeEvidenceCache(String owner, String receiptId) =>
      (_database.delete(_database.receiptEvidenceCache)..where(
            (row) =>
                row.ownerScope.equals(owner) & row.receiptId.equals(receiptId),
          ))
          .go();

  Future<Uint8List?> bytes(String owner, String id) async {
    final photos = _database.receiptPhotos;
    final data = _database.receiptPhotoBytes;
    final result =
        await (_database.select(data).join([
              innerJoin(photos, photos.id.equalsExp(data.photoId)),
            ])..where(photos.ownerScope.equals(owner) & photos.id.equals(id)))
            .getSingleOrNull();
    return result?.readTable(data).jpeg;
  }

  Future<void> add({
    required String scope,
    required String owner,
    required WorkerOrder order,
    required ReceiptPhotoKind kind,
    required Uint8List jpeg,
    required DateTime capturedAt,
    required bool Function() active,
    String? operationId,
    String? orderLineId,
    String? receiptLineId,
  }) => _database.transaction(() async {
    if (!active()) return;
    final draftTarget = await _draft(scope, order.id);
    final unexpected =
        (jsonDecode(draftTarget?.lineDetails ?? '{}') as Map)['_unexpected']
            as List? ??
        [];
    final unexpectedTarget = unexpected.any(
      (item) => item['receiptLineId'] == orderLineId,
    );
    final receiptLevelRequest =
        operationId != null &&
        (kind == ReceiptPhotoKind.piece || kind == ReceiptPhotoKind.damage);
    if ((kind.receiptLevel && (orderLineId != null || receiptLineId != null)) ||
        (!kind.receiptLevel && orderLineId == null && !receiptLevelRequest) ||
        (receiptLineId != null &&
            (orderLineId == null || operationId == null)) ||
        (orderLineId != null &&
            !order.lines.any((line) => line.id == orderLineId) &&
            !unexpectedTarget)) {
      throw ArgumentError('Invalid photo target');
    }
    if (operationId == null) {
      final confirmed =
          await (_database.select(_database.localReceipts)..where(
                (row) =>
                    row.ownerScope.equals(owner) & row.orderId.equals(order.id),
              ))
              .getSingleOrNull();
      if (confirmed != null) throw StateError('Receipt is already confirmed');
      final draft = await _draft(scope, order.id);
      if (!active()) return;
      operationId = draft?.draftId ?? const Uuid().v4();
      if (draft == null) {
        await _database
            .into(_database.receiptDrafts)
            .insert(
              ReceiptDraftsCompanion.insert(
                scope: scope,
                orderId: order.id,
                draftId: operationId!,
                snapshot: jsonEncode(order.toJson()),
                cartonEdits: '{}',
              ),
            );
      }
    } else {
      final pending =
          await (_database.select(_database.localReceipts)..where(
                (row) =>
                    row.ownerScope.equals(owner) &
                    row.operationId.equals(operationId!) &
                    row.orderId.equals(order.id),
              ))
              .getSingleOrNull();
      final synced = pending == null
          ? await (_database.select(_database.syncedReceipts)..where(
                  (row) =>
                      row.ownerScope.equals(owner) &
                      row.operationId.equals(operationId!),
                ))
                .getSingleOrNull()
          : null;
      if (pending == null &&
          (synced == null ||
              (jsonDecode(synced.payload) as Map)['orderId'] != order.id)) {
        throw StateError('Receipt is unavailable');
      }
      if (receiptLineId != null) {
        final ack = synced == null
            ? null
            : jsonDecode(synced.acknowledgment) as Map;
        if (ack == null ||
            !(ack['lines'] as List).any(
              (line) =>
                  line['id'] == receiptLineId &&
                  line['orderLineId'] == orderLineId,
            )) {
          throw StateError('Requested evidence line is unavailable');
        }
      }
    }
    if (!active()) return;
    final id = const Uuid().v4();
    await _database
        .into(_database.receiptPhotos)
        .insert(
          ReceiptPhotosCompanion.insert(
            id: id,
            ownerScope: owner,
            operationId: operationId!,
            orderLineId: Value(orderLineId),
            entityId: Value(receiptLineId),
            kind: kind.name,
            capturedAt: capturedAt,
          ),
        );
    await _database
        .into(_database.receiptPhotoBytes)
        .insert(ReceiptPhotoBytesCompanion.insert(photoId: id, jpeg: jpeg));
  });

  Future<void> addCustomerEvidence({
    required String scope,
    required String owner,
    required String operationId,
    required String? lineId,
    required ReceiptPhotoKind kind,
    required Uint8List jpeg,
    required bool Function() active,
  }) => _database.transaction(() async {
    if (!active()) return;
    final draft = await _draft(scope, 'customer:$operationId');
    if (draft == null || draft.draftId != operationId) {
      throw StateError('Delivery draft unavailable');
    }
    final lines = (jsonDecode(draft.snapshot) as Map)['lines'] as List;
    if (lineId != null &&
            (!lines.any((r) => r['receiptLineId'] == lineId) ||
                kind.receiptLevel) ||
        lineId == null &&
            !kind.receiptLevel &&
            kind != ReceiptPhotoKind.customerMark) {
      throw ArgumentError('Invalid delivery evidence target');
    }
    final id = const Uuid().v4();
    await _database
        .into(_database.receiptPhotos)
        .insert(
          ReceiptPhotosCompanion.insert(
            id: id,
            ownerScope: owner,
            operationId: operationId,
            orderLineId: Value(lineId),
            kind: kind.name,
            capturedAt: DateTime.now().toUtc(),
          ),
        );
    await _database
        .into(_database.receiptPhotoBytes)
        .insert(ReceiptPhotoBytesCompanion.insert(photoId: id, jpeg: jpeg));
  });

  Future<void> addReviewEvidence({
    required String owner,
    required String receiptId,
    required String entityId,
    required String? orderLineId,
    required ReceiptPhotoKind kind,
    required Uint8List jpeg,
    required bool Function() active,
  }) => _database.transaction(() async {
    if (!active()) return;
    final id = const Uuid().v4();
    await _database
        .into(_database.receiptPhotos)
        .insert(
          ReceiptPhotosCompanion.insert(
            id: id,
            ownerScope: owner,
            operationId: id,
            reviewReceiptId: Value(receiptId),
            entityId: Value(entityId),
            orderLineId: Value(orderLineId),
            kind: kind.name,
            capturedAt: DateTime.now().toUtc(),
          ),
        );
    await _database
        .into(_database.receiptPhotoBytes)
        .insert(ReceiptPhotoBytesCompanion.insert(photoId: id, jpeg: jpeg));
  });

  Future<void> removeDraft(
    String owner,
    String scope,
    String id,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    final draftIds = _database.selectOnly(_database.receiptDrafts)
      ..addColumns([_database.receiptDrafts.draftId])
      ..where(_database.receiptDrafts.scope.equals(scope));
    final count =
        await (_database.delete(_database.receiptPhotos)..where(
              (row) =>
                  row.ownerScope.equals(owner) &
                  row.id.equals(id) &
                  row.operationId.isInQuery(draftIds),
            ))
            .go();
    if (count == 1) {
      await (_database.delete(
        _database.receiptPhotoBytes,
      )..where((row) => row.photoId.equals(id))).go();
    }
  });

  Future<void> complete(
    String owner,
    String id,
    String fileId,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    final count =
        await (_database.update(
              _database.receiptPhotos,
            )..where((row) => row.ownerScope.equals(owner) & row.id.equals(id)))
            .write(
              ReceiptPhotosCompanion(
                fileId: Value(fileId),
                failureStatus: const Value(null),
              ),
            );
    if (count == 1) {
      await (_database.delete(
        _database.receiptPhotoBytes,
      )..where((row) => row.photoId.equals(id))).go();
    }
  });

  Future<void> reserveTarget(
    String owner,
    String id,
    String entityId,
    bool Function() active,
  ) async {
    if (!active()) return;
    await (_database.update(_database.receiptPhotos)..where(
          (row) =>
              row.ownerScope.equals(owner) &
              row.id.equals(id) &
              row.entityId.isNull(),
        ))
        .write(ReceiptPhotosCompanion(entityId: Value(entityId)));
  }

  Future<void> fail(
    String owner,
    String id,
    int status,
    bool retryable,
    bool Function() active,
  ) async {
    if (!active()) return;
    await (_database.update(_database.receiptPhotos)..where(
          (row) =>
              row.ownerScope.equals(owner) &
              row.id.equals(id) &
              row.fileId.isNull(),
        ))
        .write(
          ReceiptPhotosCompanion(
            failureStatus: Value(status),
            retryable: Value(retryable),
          ),
        );
  }

  Future<ReceiptDraftRow?> _draft(String scope, String orderId) =>
      (_database.select(_database.receiptDrafts)..where(
            (row) => row.scope.equals(scope) & row.orderId.equals(orderId),
          ))
          .getSingleOrNull();
}
