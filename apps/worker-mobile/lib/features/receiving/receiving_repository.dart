import '../../api/worker_order.dart';
import '../../offline/customer_delivery.dart';
import '../../app/session/session_controller.dart';
import '../../offline/receiving_store.dart';
import '../../offline/receipt_sync_controller.dart';

class ReceivingRepository {
  ReceivingRepository(this._session, this._store, this._scope, this.sync)
    : _ownerScope = _session.receivingOwnerScope!;

  final SessionController _session;
  final ReceivingStore _store;
  final String _scope;
  final String _ownerScope;
  final ReceiptSyncController sync;

  String? get warehouseName => active ? _session.warehouse?.name : null;
  String? get workerName => active ? _session.receivingWorkerName : null;

  bool get active => _session.receivingScope == _scope;

  Future<CachedReceiving> read() =>
      _store.read(_scope, ownerScope: _ownerScope);

  Future<({int orders, int receipts})> homeCounts() =>
      _store.homeCounts(_scope, _ownerScope);

  Future<WorkerOrder?> readyOrder(String orderId) async {
    final orders = await _session.fetchReceivingQueue(_scope);
    if (!active) return null;
    return orders.where((order) => order.id == orderId).firstOrNull;
  }

  Future<void> refresh(bool Function() isOpen) async {
    if (active && isOpen() && !await sync.sync(refreshQueue: true)) {
      throw StateError('Could not refresh receiving queue');
    }
  }

  Future<ReceiptDraft?> saveCartons(
    WorkerOrder order,
    WorkerOrderLine line,
    int cartons,
  ) => _store.saveCartons(
    _scope,
    order,
    line,
    cartons,
    () => active,
    ownerScope: _ownerScope,
  );

  Future<ReceiptDraft?> saveDetails(
    WorkerOrder order,
    WorkerOrderLine line,
    ReceiptLineDetails details,
  ) => _store.saveDetails(
    _scope,
    _ownerScope,
    order,
    line,
    details,
    () => active,
  );

  Future<ReceiptDraft?> saveNote(WorkerOrder order, String note) =>
      _store.saveNote(_scope, _ownerScope, order, note, () => active);

  Future<List<Map<String, Object?>>> catalog(String query) =>
      _session.fetchReceivingCatalog(_scope, query);

  Future<ReceiptDraft?> saveUnexpected(
    WorkerOrder order,
    List<UnexpectedReceiptItem> items,
  ) => _store.saveUnexpected(_scope, _ownerScope, order, items, () => active);

  Future<List<CustomerDelivery>> customerDrafts() =>
      _store.customerDrafts(_scope);
  Future<void> saveCustomerDraft(CustomerDelivery draft) =>
      _store.saveCustomerDraft(_scope, draft, () => active);
  Future<bool> deleteCustomerDraft(String id) =>
      _store.deleteCustomerDraft(_scope, _ownerScope, id, () => active);
  Future<List<Map<String, Object?>>> customers(String query) =>
      _session.fetchReceivingCustomers(_scope, query);

  Future<LocalReceipt?> confirmCustomer(CustomerDelivery draft) async {
    final receipt = await _store.confirmCustomer(
      _scope,
      _ownerScope,
      _session.config.warehouseId,
      draft.id,
      () => active,
    );
    if (receipt != null && active) sync.kick();
    return receipt;
  }

  Future<LocalReceipt?> confirm(WorkerOrder order) async {
    final receipt = await _store.confirm(
      _scope,
      _ownerScope,
      _session.config.warehouseId,
      order,
      () => active,
    );
    if (receipt != null && active) sync.kick();
    return receipt;
  }
}
