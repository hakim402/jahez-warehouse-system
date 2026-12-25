import '../../api/dispatch.dart';
import '../../api/stock_age.dart';
import '../../api/worker_api.dart';
import '../../app/session/session_controller.dart';
import '../../offline/dispatch_store.dart';

class DispatchRepository {
  DispatchRepository(this._session, this._store)
    : _scope = _session.receivingScope!,
      _owner = _session.receivingOwnerScope!,
      _warehouse = _session.config.warehouseId;

  final SessionController _session;
  final DispatchStore _store;
  final String _scope;
  final String _owner;
  final String _warehouse;

  bool get active => _session.receivingScope == _scope;

  Future<List<WorkerStock>?> cachedStock() async {
    final result = await _store.stock(_scope);
    return active ? result : null;
  }

  Future<List<WorkerStock>> refreshStock() async {
    final rows = await _session.fetchStock(_scope);
    await _store.cache(_scope, rows, () => active);
    if (!active) throw const ApiFailure(401);
    return rows;
  }

  Future<(List<StockAgeLot>, DateTime)?> cachedAge() async {
    final result = await _store.stockAge(_scope);
    return active ? result : null;
  }

  Future<(List<StockAgeLot>, DateTime)> refreshAge() async {
    final rows = await _session.fetchStockAge(_scope);
    await _store.cacheAge(_scope, rows, () => active);
    if (!active) throw const ApiFailure(401);
    final saved = await _store.stockAge(_scope);
    return saved ?? (rows, DateTime.now().toUtc());
  }

  Future<SavedDispatch?> draft() async {
    final result = await _store.read(_owner);
    return active ? result : null;
  }

  Future<void> save(DispatchDraft draft) =>
      _store.save(_owner, draft, () => active);

  Future<void> dismiss(DispatchPacking packing) =>
      _store.dismissPacking(_owner, packing.id, () => active);

  Future<DispatchPacking> confirm() async {
    final saved = await _store.reserve(_owner, _warehouse, () => active);
    final operation = saved.operation!;
    try {
      final result = await _session.confirmDispatch(_scope, saved.request!);
      if (!result.matches(_warehouse, saved.draft)) {
        throw const FormatException('Unexpected dispatch acknowledgment');
      }
      // An acknowledgment is safe to record for its original owner even if the session ended in flight.
      await _store.complete(_owner, operation, result);
      return result;
    } on DispatchShortage catch (shortage) {
      if (!shortage.matches(saved.draft)) {
        throw const FormatException('Unexpected dispatch shortage');
      }
      await _store.reject(_owner, operation);
      rethrow;
    } on ApiFailure catch (failure) {
      if (failure.status == 400 || failure.status == 422) {
        await _store.reject(_owner, operation);
      }
      rethrow;
    }
  }
}
