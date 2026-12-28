import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/receipt_evidence.dart';
import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_order.dart';
import '../../app/session/session_controller.dart';
import '../../offline/receipt_photo_store.dart';
import '../../offline/receipt_sync_controller.dart';
import '../../offline/receiving_receipt.dart';
import '../../offline/worker_database.dart';
import 'photo_capture.dart';

class ReceiptPhotoController extends ChangeNotifier {
  ReceiptPhotoController(this._session, this._store, this._receiptSync) {
    _receiptSync.addListener(_receiptChanged);
  }

  final SessionController _session;
  final ReceiptPhotoStore _store;
  final ReceiptSyncController _receiptSync;
  final _picker = ImagePicker();
  bool _foreground = true;
  bool _running = false;
  bool _rerun = false;
  bool _disposed = false;
  String? _retryId;
  String? uploadingId;

  bool _active(String scope) =>
      !_disposed && _foreground && _session.receivingScope == scope;

  void foreground(bool value) {
    _foreground = value;
    if (value) kick();
  }

  void _receiptChanged() {
    if (!_receiptSync.busy) kick();
  }

  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return [];
    final photos = orderId == null
        ? await _store.list(owner, operationId: operationId)
        : await _store.forDraft(owner, scope, orderId);
    return _session.receivingScope == scope ? photos : [];
  }

  Future<Uint8List?> bytes(String id) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return null;
    final bytes = await _store.bytes(owner, id);
    return _session.receivingScope == scope ? bytes : null;
  }

  Future<List<ReceiptEvidenceRequest>> requests(
    ReceiptAcknowledgment receipt,
  ) async {
    final scope = _session.receivingScope;
    if (scope == null) return [];
    final requests = await _session.fetchReceiptEvidenceRequests(
      scope,
      receipt,
    );
    return _session.receivingScope == scope ? requests : [];
  }

  Future<ReceiptEvidenceManifest?> evidence(String receiptId) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return null;
    try {
      final manifest = await _session.fetchReceiptEvidence(scope, receiptId);
      if (_session.receivingScope != scope) return null;
      await _store.saveEvidenceCache(
        owner,
        receiptId,
        jsonEncode(manifest.toJson()),
        manifest.syncedAt,
      );
      return manifest;
    } on ApiFailure catch (error) {
      if (_session.receivingScope != scope) return null;
      if (error.status == 403 || error.status == 404) {
        await _store.removeEvidenceCache(owner, receiptId);
        rethrow;
      }
      final cached = await _store.evidenceCache(owner, receiptId);
      if (cached == null || _session.receivingScope != scope) rethrow;
      return ReceiptEvidenceManifest.fromJson(
        jsonDecode(cached.manifest),
        receiptId: receiptId,
        fromCache: true,
        syncedAt: cached.checkedAt,
      );
    }
  }

  Future<Uint8List?> previewRemote(RemoteEvidenceEntry entry) async {
    final scope = _session.receivingScope;
    if (scope == null) return null;
    final jpeg = await _session.receiptPhotoContent(scope, entry.id);
    return _session.receivingScope == scope ? jpeg : null;
  }

  Future<Uint8List?> preview(ReceiptPhoto photo) async {
    final fileId = photo.fileId;
    if (fileId == null) return bytes(photo.id);
    if (ReceiptPhotoKind.values.byName(photo.kind).isPaperwork) return null;
    final scope = _session.receivingScope;
    if (scope == null || _session.receivingOwnerScope != photo.ownerScope) {
      return null;
    }
    final jpeg = await _session.receiptPhotoContent(scope, fileId);
    return _session.receivingScope == scope ? jpeg : null;
  }

  Future<void> capture({
    required ImageSource source,
    required WorkerOrder order,
    required ReceiptPhotoKind kind,
    String? operationId,
    String? orderLineId,
    String? receiptLineId,
  }) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return;
    bool active() => !_disposed && _session.receivingScope == scope;
    final jpeg = await captureWorkerPhoto(_picker, source, active);
    if (jpeg == null) return;
    await _store.add(
      scope: scope,
      owner: owner,
      order: order,
      kind: kind,
      jpeg: jpeg,
      capturedAt: DateTime.now().toUtc(),
      active: active,
      operationId: operationId,
      orderLineId: orderLineId,
      receiptLineId: receiptLineId,
    );
    if (!_disposed) {
      notifyListeners();
      kick();
    }
  }

  Future<void> captureCustomerEvidence({
    required ImageSource source,
    required String operationId,
    required String? lineId,
    required ReceiptPhotoKind kind,
  }) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return;
    bool active() => !_disposed && _session.receivingScope == scope;
    final jpeg = await captureWorkerPhoto(_picker, source, active);
    if (jpeg == null) return;
    await _store.addCustomerEvidence(
      scope: scope,
      owner: owner,
      operationId: operationId,
      lineId: lineId,
      kind: kind,
      jpeg: jpeg,
      active: active,
    );
    if (active()) notifyListeners();
  }

  Future<void> captureReviewEvidence({
    required String scope,
    required ImageSource source,
    required ReceiptAcknowledgment receipt,
    required ReceiptEvidenceRequest request,
  }) async {
    final owner = _session.receivingOwnerScope;
    bool active() => !_disposed && _session.receivingScope == scope;
    if (owner == null ||
        !active() ||
        receipt.warehouseId != _session.config.warehouseId) {
      return;
    }
    final lineId = request.receiptLineId;
    final line = receipt.lines
        .where((line) => line['id'] == lineId)
        .firstOrNull;
    if (lineId != null && (line == null || request.kind.receiptLevel)) {
      throw const ApiFailure(422);
    }
    final jpeg = await captureWorkerPhoto(_picker, source, active);
    if (jpeg == null) return;
    await _store.addReviewEvidence(
      owner: owner,
      receiptId: receipt.id,
      entityId: lineId ?? receipt.id,
      orderLineId: line?['orderLineId'] as String? ?? lineId,
      kind: request.kind,
      jpeg: jpeg,
      active: active,
    );
    if (active()) {
      notifyListeners();
      kick();
    }
  }

  Future<void> removeDraft(String id) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return;
    await _store.removeDraft(owner, scope, id, () => _active(scope));
    if (!_disposed) notifyListeners();
  }

  void kick() {
    if (_running) {
      _rerun = true;
    } else {
      unawaited(_upload());
    }
  }

  void retryPhoto(String id) {
    _retryId = id;
    kick();
  }

  Future<void> _upload() async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null || !_active(scope)) return;
    _running = true;
    final retryId = _retryId;
    _retryId = null;
    bool active() => _active(scope);
    try {
      final photos = await _store.list(owner);
      // Already linked evidence can retry even if receipt history is unavailable.
      Map<String, LocalReceipt>? receipts;
      for (final photo in photos) {
        if (!active()) break;
        if (photo.fileId != null ||
            !photo.retryable ||
            retryId != null && photo.id != retryId) {
          continue;
        }
        try {
          var entityId = photo.entityId;
          if (entityId == null) {
            receipts ??= {
              for (final receipt in await _receiptSync.history())
                if (receipt.acknowledgment != null)
                  receipt.operationId: receipt,
            };
            final receipt = receipts[photo.operationId];
            if (receipt == null) continue;
            entityId = await _resolve(scope, photo, receipt);
          }
          if (!active()) break;
          uploadingId = photo.id;
          notifyListeners();
          final jpeg = await _store.bytes(owner, photo.id);
          if (!active()) break;
          if (jpeg == null) throw const ApiFailure(422);
          await _store.reserveTarget(owner, photo.id, entityId, active);
          if (!active()) break;
          final fileId = await _session.uploadReceiptPhoto(
            scope,
            EvidenceUpload(
              id: photo.id,
              kind: ReceiptPhotoKind.values.byName(photo.kind),
              entityId: entityId,
              receiptLevel: photo.orderLineId == null,
              takenAt: photo.capturedAt,
              jpeg: jpeg,
            ),
          );
          await _store.complete(owner, photo.id, fileId, active);
        } catch (error) {
          final status = error is ApiFailure ? error.status : null;
          final retryable = status == null || status >= 500 || status == 429;
          await _store.fail(owner, photo.id, status ?? 0, retryable, active);
        }
      }
    } catch (_) {
      // A storage failure leaves the queued bytes and identifiers for the next pass.
    } finally {
      uploadingId = null;
      _running = false;
      if (!_disposed) {
        notifyListeners();
        if (_rerun) {
          _rerun = false;
          kick();
        }
      }
    }
  }

  Future<String> _resolve(
    String scope,
    ReceiptPhoto photo,
    LocalReceipt receipt,
  ) async {
    final saved = receipt.acknowledgment!;
    final lineId = photo.orderLineId;
    if (lineId == null) return saved.id;
    final linked = receiptEvidenceLineId(
      saved,
      lineId,
      damage: photo.kind == ReceiptPhotoKind.damage.name,
    );
    if (linked != null) return linked;
    final latest = await _session.fetchReceipt(scope, saved.id);
    if (latest.id != saved.id ||
        latest.warehouseId != saved.warehouseId ||
        latest.orderId != saved.orderId) {
      throw const ApiFailure(409);
    }
    final target = receiptEvidenceLineId(
      latest,
      lineId,
      damage: photo.kind == ReceiptPhotoKind.damage.name,
    );
    if (target == null) throw const ApiFailure(422);
    return target;
  }

  @override
  void dispose() {
    _disposed = true;
    _receiptSync.removeListener(_receiptChanged);
    super.dispose();
  }
}

String? receiptEvidenceLineId(
  ReceiptAcknowledgment receipt,
  String orderLineId, {
  bool damage = false,
}) {
  final matches = receipt.lines.where(
    (line) => receipt.customerDelivery || line['unexpectedKind'] != null
        ? line['id'] == orderLineId
        : line['orderLineId'] == orderLineId,
  );
  // Photos are grouped by ordered item. Reserve one stable target among its packs.
  final damaged = matches.where((line) => line['condition'] == 'damaged');
  final candidates = damage && damaged.isNotEmpty ? damaged : matches;
  final ids = candidates.map((line) => line['id']).whereType<String>().toList()
    ..sort();
  return ids.firstOrNull;
}
