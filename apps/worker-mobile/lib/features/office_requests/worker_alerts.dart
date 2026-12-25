import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:uuid/uuid.dart';

import 'office_requests.dart';

/// Native callbacks are wakeups. Only authenticated inbox data can select a task.
class WorkerAlerts extends ChangeNotifier {
  WorkerAlerts(this.requests, this.openInbox, {required this.provider});
  static const channel = MethodChannel('online.jahez.worker/staff-alerts');
  final OfficeRequests requests;
  final void Function(String?) openInbox;
  final String? provider;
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
    channel.setMethodCallHandler((call) async {
      if (!active) return;
      switch (call.method) {
        case 'tap':
          await _takeTap();
        case 'tokenChanged':
          await refresh();
        case 'received':
          if (_foreground) await requests.load();
      }
    });
    unawaited(_takeTap());
    unawaited(refresh());
  }

  Future<void> _takeTap() async {
    try {
      final id = await channel.invokeMethod<String>('takeTap');
      if (active && id != null) {
        openInbox(Uuid.isValidUUID(fromString: id) ? id : null);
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
    socket.on('staff.inbox', catchUp);
    socket.connect();
  }

  Future<void> refresh({bool ask = false}) async {
    if (!active || !_foreground) return;
    _connect();
    if (provider == null) return;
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
    final route = provider!;
    final enabled = await session.pushAvailable(requests.scope, route);
    if (!active || !_foreground) return;
    if (!enabled) {
      _bound = null;
      _status('unavailable');
      return;
    }
    if (session.pushInstallationId == null) {
      _status('signin');
      return;
    }
    final state = await channel.invokeMapMethod<String, dynamic>('register', {
      'ask': prompt,
    });
    if (!active || !_foreground) return;
    final allowed = state?['permission'] as String? ?? 'unavailable';
    final token = state?['token'] as String?;
    if (allowed == 'allowed' && token != null && token.isNotEmpty) {
      if (token != _bound) {
        _bound = null;
        _removed = false;
        await session.updatePush(requests.scope, route, token);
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
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}
