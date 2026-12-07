import '../../api/stock_movement.dart';
import '../../api/worker_api.dart';
import '../../app/session/session_controller.dart';

class ActivityRepository {
  ActivityRepository(SessionController session)
    : _session = session,
      _scope = session.receivingScope!;

  static const pageSize = 25;

  final SessionController _session;
  final String _scope;

  bool get active => _session.receivingScope == _scope;

  Future<StockMovementPage> movements({String? cursor}) async {
    final page = await _session.fetchStockMovements(
      _scope,
      limit: pageSize,
      cursor: cursor,
    );
    if (!active) throw const ApiFailure(401);
    return page;
  }
}
