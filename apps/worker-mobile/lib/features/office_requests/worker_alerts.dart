import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:uuid/uuid.dart';

import 'office_requests.dart';
import '../../api/worker_review.dart';

/// Native callbacks are wakeups. Only authenticated inbox data can select a task.
class WorkerAlerts extends ChangeNotifier {
  WorkerAlerts(
    this.requests,
    this.openInbox, {
    required this.provider,
    this.onReceiving,
    this.onQueueChanged,
    this.title = 'Jahez',
    this.receivingBody = 'New receiving order',
    this.officeBody = 'New office request',
  });
  static const channel = MethodChannel('online.jahez.worker/staff-alerts');
  final OfficeRequests requests;
  final void Function(String?) openInbox;
  final String? provider;
  final Future<void> Function(String)? onReceiving;
  final Future<void> Function()? onQueueChanged;
  final String title;
  String receivingBody;
  String officeBody;
  final _seen = <String>{};
  bool _inboxSeeded = false;
  DateTime? _historyThrough;
  bool sound = true;
  bool _configured = false;
  Future<void>? _configuration;
  bool _checkingItems = false;
  bool _checkAgain = false;

  Future<void> configure() {
    if (_configured || !active) return Future<void>.value();
    return _configuration ??= _configure().whenComplete(
      () => _configuration = null,
    );
  }

  Future<void> _configure() async {
    try {
      final result = await channel.invokeMapMethod<String, dynamic>(
        'configure',
        {'owner': requests.owner},
      );
      if (!active) return;
      sound = result?['sound'] != false;
      _configured = true;
      notifyListeners();
    } on MissingPluginException {
      // Inbox still works on older native shells.
    } on PlatformException {
      // A native presentation failure must not stop inbox recovery.
    }
  }

  Future<void> setSound(bool value) async {
    await configure();
    if (!active) return;
    await channel.invokeMethod<void>('sound', {
      'owner': requests.owner,
      'enabled': value,
    });
    if (!active) return;
    sound = value;
    _bound = null;
    notifyListeners();
    await refresh();
  }

  Future<void> systemSettings() => channel.invokeMethod<void>('settings');
  Future<void> testSound() async {
    await refresh(ask: true);
    if (!active) return;
    await channel.invokeMethod<void>('present', {
      'owner': requests.owner,
      'id': 'test:${DateTime.now().microsecondsSinceEpoch}',
      'title': title,
      'body': officeBody,
      'sound': true,
      'test': true,
    });
  }

  void _itemsChanged() {
    unawaited(_newItems());
  }

  Future<void> _newItems() async {
    if (!active || !_foreground || requests.busy) return;
    if (!_inboxSeeded) {
      if (requests.lastSynced == null) return;
      _inboxSeeded = true;
      for (final item in requests.items.values) {
        _seen.add(item.id);
        if (_historyThrough == null ||
            item.createdAt.isAfter(_historyThrough!)) {
          _historyThrough = item.createdAt;
        }
      }
      return;
    }
    if (_checkingItems) {
      _checkAgain = true;
      return;
    }
    _checkingItems = true;
    try {
      do {
        _checkAgain = false;
        for (final item in requests.items.values.toList()) {
          if (_seen.contains(item.id)) continue;
          _seen.add(item.id);
          // Compare server timestamps with the initial inbox, never the phone clock.
          if (item.opened ||
              (_historyThrough != null &&
                  !item.createdAt.isAfter(_historyThrough!)) ||
              !{'receiving', 'returned', 'message'}.contains(item.kind)) {
            continue;
          }
          await _present(item);
        }
      } while (_checkAgain && active && _foreground);
    } catch (_) {
      // Failure to present must never block receiving or inbox recovery.
    } finally {
      _checkingItems = false;
    }
  }

  Future<void> _present(WorkerInboxItem item) async {
    await configure();
    if (!active || !_foreground) return;
    await channel.invokeMethod<void>('present', {
      'owner': requests.owner,
      'id': item.id,
      'dedupe': item.kind == 'receiving' ? 'order:${item.orderId}' : item.id,
      'title': title,
      'body': item.kind == 'receiving' ? receivingBody : officeBody,
      'sound': sound,
    });
  }

  Future<void> _receive(String? id) async {
    if (!active || !_foreground) return;
    if (id != null && Uuid.isValidUUID(fromString: id)) {
      final item = await requests.resolveAlert(id);
      if (item != null &&
          !item.opened &&
          {'receiving', 'returned', 'message'}.contains(item.kind)) {
        await _present(item);
      }
    }
    if (active) await requests.load();
  }

  bool _disposed = false;
  bool _running = false;
  bool _again = false;
  bool _ask = false;
  bool _foreground = true;
  String? _bound;
  bool _removed = false;
  String permission = 'unavailable';
  io.Socket? _socket;
  String? _socketToken;

  bool get active => !_disposed && requests.active;

  void start() {
    requests.addListener(_itemsChanged);
    unawaited(configure());
    channel.setMethodCallHandler((call) async {
      if (!active) return;
      switch (call.method) {
        case 'tap':
          await _takeTap();
        case 'tokenChanged':
          await refresh();
        case 'received':
          try {
            await _receive(
              call.arguments is String ? call.arguments as String : null,
            );
          } catch (_) {}
      }
    });
    unawaited(_takeTap());
    unawaited(refresh(ask: true));
  }

  Future<void> _takeTap() async {
    try {
      final id = await channel.invokeMethod<String>('takeTap');
      if (active && id != null) {
        if (id.startsWith('order:') &&
            Uuid.isValidUUID(fromString: id.substring(6))) {
          await onReceiving?.call(id.substring(6));
        } else {
          openInbox(Uuid.isValidUUID(fromString: id) ? id : null);
        }
      }
    } on PlatformException {
      if (active) openInbox(null);
    } on MissingPluginException {
      // Native alerts are optional on unsupported runtimes.
    }
  }

  void foreground(bool value) {
    _foreground = value;
    if (!value) {
      _socket?.dispose();
      _socket = null;
      _socketToken = null;
    } else if (active) {
      unawaited(requests.load());
      unawaited(refresh());
    }
  }

  void _connect() {
    final session = requests.session;
    final token = session.inboxSocketToken;
    final uri = session.config.apiUri;
    if (token == null || uri == null || _socketToken == token) return;
    _socket?.dispose();
    _socketToken = token;
    final socket = io.io(
      uri.origin,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .enableForceNew()
          .disableAutoConnect()
          .build(),
    );
    _socket = socket;
    void catchUp(dynamic _) {
      if (active && _foreground) {
        unawaited(requests.load());
        unawaited(requests.replayPending(() => active && _foreground));
      }
    }

    socket.onConnect(catchUp);
    socket.on('staff.inbox', (dynamic data) {
      catchUp(data);
      if (data is Map && data['notificationId'] is String) {
        unawaited(
          _receive(data['notificationId'] as String).catchError((Object _) {}),
        );
      }
    });
    socket.onConnect(
      (_) => socket.emit('subscribe', {'warehouseId': requests.warehouseId}),
    );
    socket.on('order.confirmed', (dynamic data) async {
      if (!active ||
          !_foreground ||
          data is! Map ||
          data['warehouseId'] != requests.warehouseId) {
        return;
      }
      final id = data['id'];
      if (id is! String || !Uuid.isValidUUID(fromString: id)) return;
      try {
        await onQueueChanged?.call();
        await configure();
        if (!active || !_foreground) return;
        await channel.invokeMethod<void>('present', {
          'owner': requests.owner,
          'id': 'order:$id',
          'dedupe': 'order:$id',
          'title': title,
          'body': receivingBody,
          'sound': sound,
        });
      } catch (_) {
        /* Durable inbox and sync recover on reconnect. */
      }
    });
    socket.connect();
  }

  Future<void> refresh({bool ask = false}) async {
    if (!active || !_foreground) return;
    await configure();
    _connect();
    _ask |= ask;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        final prompt = _ask;
        _ask = false;
        await _sync(prompt);
      } while (_again && active && _foreground);
    } on MissingPluginException {
      _status('unavailable');
    } catch (_) {
      // Network and provider failures retry on foreground and the next sync.
      _status('retry');
    } finally {
      _running = false;
    }
  }

  Future<void> _sync(bool prompt) async {
    final session = requests.session;
    final route = provider;
    final state = await channel.invokeMapMethod<String, dynamic>('register', {
      'ask': prompt,
    });
    if (!active || !_foreground) return;
    final allowed = state?['permission'] as String? ?? 'unavailable';
    final token = state?['token'] as String?;
    final enabled =
        route != null && await session.pushAvailable(requests.scope, route);
    if (!active || !_foreground) return;
    if (!enabled || allowed == 'foreground') {
      if (enabled && allowed == 'foreground' && !_removed) {
        await session.updatePush(requests.scope, route, null);
        if (!active) return;
        _removed = true;
      }
      _bound = null;
      _status(
        allowed == 'allowed' || allowed == 'foreground'
            ? 'foreground'
            : allowed,
      );
      return;
    }
    if (session.pushInstallationId == null) {
      _status('signin');
      return;
    }

    if (allowed == 'allowed' && token != null && token.isNotEmpty) {
      if (token != _bound) {
        _bound = null;
        _removed = false;
        await session.updatePush(requests.scope, route, token, sound: sound);
        _bound = token;
      }
    } else if (allowed != 'allowed' && !_removed) {
      _bound = null;
      await session.updatePush(requests.scope, route, null);
      _removed = true;
    }
    _status(allowed == 'allowed' && token == null ? 'pending' : allowed);
  }

  void _status(String value) {
    if (!active || permission == value) return;
    permission = value;
    notifyListeners();
  }

  static Future<void> clearDevice() async {
    try {
      await channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Some builds support the inbox alone.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _socket?.dispose();
    requests.removeListener(_itemsChanged);
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}
