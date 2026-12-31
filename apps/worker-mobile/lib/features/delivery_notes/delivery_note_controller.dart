import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/delivery_note_status.dart';
import '../../api/worker_api.dart';
import '../../app/session/session_controller.dart';
import '../../offline/delivery_note_store.dart';
import '../../offline/worker_database.dart';
import '../photos/photo_capture.dart';

class DeliveryNoteController extends ChangeNotifier {
  DeliveryNoteController(this._session, this._store) {
    _session.addListener(_sessionChanged);
  }

  final SessionController _session;
  final DeliveryNoteStore _store;
  final _picker = ImagePicker();
  Timer? _timer;
  bool _foreground = false;
  bool _disposed = false;
  bool _running = false;
  bool _rerun = false;
  String? _scope;
  String? _uploadingId;

  String? get uploadingId => _uploadingId;

  void foreground(bool value) {
    _foreground = value;
    _sessionChanged();
  }

  void _sessionChanged() {
    final scope = _foreground ? _session.receivingScope : null;
    if (_scope == scope) return;
    _scope = scope;
    _timer?.cancel();
    if (scope != null) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => retry());
      retry();
    }
  }

  bool _active(String scope) => !_disposed && _session.receivingScope == scope;

  Future<Uint8List?> capture(ImageSource source) async {
    final scope = _session.receivingScope;
    if (scope == null) return null;
    return captureWorkerPhoto(_picker, source, () => _active(scope));
  }

  Future<String?> save(Uint8List jpeg, DateTime capturedAt) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return null;
    final id = await _store.save(
      owner: owner,
      jpeg: jpeg,
      capturedAt: capturedAt,
      active: () => _active(scope),
    );
    if (_active(scope) && id != null) {
      notifyListeners();
      retry();
      return id;
    }
    return null;
  }

  Future<List<DeliveryNote>> list() async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return [];
    final notes = await _store.list(owner);
    return _active(scope) ? notes : [];
  }

  Future<Uint8List?> preview(DeliveryNote note) async {
    final scope = _session.receivingScope;
    final owner = _session.receivingOwnerScope;
    if (scope == null ||
        owner == null ||
        !_active(scope) ||
        note.ownerScope != owner) {
      return null;
    }
    final fileId = note.fileId;
    final bytes = fileId == null
        ? await _store.bytes(owner, note.id)
        : await _session.receiptPhotoContent(scope, fileId);
    return _active(scope) && _session.receivingOwnerScope == owner
        ? bytes
        : null;
  }

  Future<DeliveryNoteStatus?> status(
    DeliveryNote note, {
    bool extract = false,
  }) async {
    final fileId = note.fileId;
    final scope = _scope;
    if (fileId == null ||
        scope == null ||
        note.ownerScope != _session.receivingOwnerScope) {
      return null;
    }
    final status = await _session.fetchDeliveryNoteStatus(
      scope,
      fileId,
      extract: extract,
    );
    return _scope == scope && _active(scope) ? status : null;
  }

  void retry() {
    final scope = _scope;
    final owner = _session.receivingOwnerScope;
    if (scope == null || owner == null) return;
    if (_running) {
      _rerun = true;
      return;
    }
    unawaited(_upload(scope, owner));
  }

  Future<void> _upload(String scope, String owner) async {
    bool active() => _scope == scope && _active(scope);
    _running = true;
    try {
      final notes = await _store.list(owner);
      for (final note in notes.reversed) {
        if (!active()) break;
        if (note.fileId != null || !note.retryable) continue;
        _uploadingId = note.id;
        notifyListeners();
        try {
          final jpeg = await _store.bytes(owner, note.id);
          if (!active()) break;
          if (jpeg == null) throw const ApiFailure(422);
          final fileId = await _session.uploadDeliveryNote(
            scope,
            uploadId: note.id,
            jpeg: jpeg,
            takenAt: note.capturedAt,
          );
          await _store.complete(owner, note.id, fileId, active);
        } catch (error) {
          final status = error is ApiFailure ? error.status : null;
          final temporary = status == null || status >= 500 || status == 429;
          await _store.fail(owner, note.id, status ?? 0, temporary, active);
          if (temporary) break;
        }
      }
    } catch (_) {
      // Keep the original file and operation ID if local storage is temporarily unavailable.
    } finally {
      _running = false;
      if (_uploadingId != null) {
        _uploadingId = null;
        if (!_disposed) notifyListeners();
      }
      if (_rerun && !_disposed) {
        _rerun = false;
        retry();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _session.removeListener(_sessionChanged);
    super.dispose();
  }
}
