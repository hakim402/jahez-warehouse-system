import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/worker_api.dart';
import '../features/office_requests/worker_alerts.dart';
import '../features/delivery_notes/delivery_note_controller.dart';
import '../features/photos/receipt_photo_controller.dart';
import '../features/settings/settings_screen.dart' show confirmWorkerSignOut;
import '../l10n/generated/worker_strings.dart';
import '../shared/widgets/product_thumbnail.dart';
import '../offline/open_worker_database.dart';
import '../offline/dispatch_store.dart';
import '../offline/office_reply_store.dart';
import '../offline/delivery_note_store.dart';
import '../offline/receipt_sync_controller.dart';
import '../offline/receipt_photo_store.dart';
import '../offline/receiving_store.dart';
import '../offline/worker_database.dart';
import 'session/quick_pin_screen.dart';
import 'session/session_controller.dart';
import 'session/session_screen.dart';
import 'session/session_store.dart';
import 'session/sign_in_screen.dart';
import 'worker_config.dart';
import 'worker_shell.dart';
import 'worker_theme.dart';

class WorkerApp extends StatefulWidget {
  const WorkerApp({
    super.key,
    this.config = const WorkerConfig(),
    this.api,
    this.receivingStore,
  });

  final WorkerConfig config;
  final WorkerApi? api;
  final ReceivingStore? receivingStore;

  @override
  State<WorkerApp> createState() => _WorkerAppState();
}

class _WorkerAppState extends State<WorkerApp> with WidgetsBindingObserver {
  final _store = SessionStore();
  final _navigator = GlobalKey<NavigatorState>();
  late final WorkerApi _api = widget.api ?? WorkerApi(widget.config.apiUri);
  late final _database = WorkerDatabase(openWorkerDatabase());
  late final ReceivingStore _receiving =
      widget.receivingStore ?? ReceivingStore(_database);
  late final DispatchStore? _dispatch = widget.receivingStore == null
      ? DispatchStore(_database)
      : null;
  late final OfficeReplyStore? _officeReplies = widget.receivingStore == null
      ? OfficeReplyStore(_database)
      : null;
  late final SessionController _session = SessionController(
    config: widget.config,
    api: _api,
    store: _store,
    onSessionEnded: WorkerAlerts.clearDevice,
    purgePrivateData: () async {
      await _receiving.purge();
      await _dispatch?.purge();
      await _officeReplies?.purgeEditable();
    },
  );
  late final ReceiptSyncController _sync = ReceiptSyncController(
    _session,
    _receiving,
  );
  late final ReceiptPhotoController? _photos = widget.receivingStore == null
      ? ReceiptPhotoController(_session, ReceiptPhotoStore(_database), _sync)
      : null;
  late final DeliveryNoteController? _notes = widget.receivingStore == null
      ? DeliveryNoteController(_session, DeliveryNoteStore(_database))
      : null;
  Locale _locale = const Locale('en');
  bool _backgrounded = false;
  bool _localeSelected = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync.foreground(true);
    _photos?.foreground(true);
    _notes?.foreground(true);
    _session.addListener(_closeSessionDialogs);
    unawaited(_start());
  }

  Future<void> _start() async {
    await _session.start();
    if (mounted) await _restoreLanguage();
  }

  void _closeSessionDialogs() {
    if (_session.phase == SessionPhase.ready) return;
    _navigator.currentState?.popUntil((route) => route.isFirst);
  }

  Future<void> _restoreLanguage() async {
    try {
      final language = await _store.readLanguage();
      if (!mounted || _localeSelected) return;
      if (WorkerStrings.supportedLocales.any(
        (locale) => locale.languageCode == language,
      )) {
        setState(() => _locale = Locale(language!));
      }
    } on PlatformException {
      // Keep the default locale available while the session handles storage errors.
    }
  }

  Future<void> _changeLanguage(Locale locale) async {
    _localeSelected = true;
    _session.markActivity();
    setState(() => _locale = locale);
    try {
      await _store.saveLanguage(locale.languageCode);
    } on PlatformException {
      // The user can continue in the selected language for this launch.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      if (!_backgrounded) _session.backgrounded();
      _backgrounded = true;
      _sync.foreground(false);
      _photos?.foreground(false);
      _notes?.foreground(false);
    } else if (state == AppLifecycleState.resumed && _backgrounded) {
      _backgrounded = false;
      unawaited(_resume());
    }
  }

  Future<void> _resume() async {
    await _session.resumed();
    if (mounted && !_backgrounded) {
      _sync.foreground(true);
      _photos?.foreground(true);
      _notes?.foreground(true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _photos?.dispose();
    _notes?.dispose();
    _sync.dispose();
    _session.dispose();
    if (widget.api == null) _api.close();
    if (widget.receivingStore == null) unawaited(_receiving.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => WorkerStrings.of(context).appName,
      locale: _locale,
      supportedLocales: WorkerStrings.supportedLocales,
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      theme: workerTheme(_locale),
      builder: (context, child) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) => ProductPhotoScope(
          session: _session,
          scope: _session.receivingScope,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _session.markActivity(),
            onPointerSignal: (_) => _session.markActivity(),
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (_, _) {
                _session.markActivity();
                return KeyEventResult.ignored;
              },
              child: child!,
            ),
          ),
        ),
      ),
      home: ListenableBuilder(
        listenable: _session,
        builder: (context, _) => switch (_session.phase) {
          SessionPhase.signedOut || SessionPhase.signingIn => SignInScreen(
            session: _session,
            locale: _locale,
            onLocaleChanged: _changeLanguage,
          ),
          SessionPhase.locked => QuickPinScreen(
            key: const ValueKey('quick-pin-unlock'),
            session: _session,
            onUsePassword: () async {
              final confirmed = await confirmWorkerSignOut(context);
              if (mounted &&
                  confirmed == true &&
                  _session.phase == SessionPhase.locked) {
                await _session.signOut();
              }
            },
          ),
          SessionPhase.ready => WorkerShell(
            key: ValueKey(_session.receivingScope),
            officeReplyStore: _officeReplies,
            session: _session,
            receivingStore: _receiving,
            sync: _sync,
            photos: _photos,
            notes: _notes,
            dispatchStore: _dispatch,
            locale: _locale,
            onLocaleChanged: _changeLanguage,
          ),
          _ => SessionScreen(session: _session),
        },
      ),
    );
  }
}
