import 'package:flutter/material.dart';

import '../features/delivery_notes/delivery_note_controller.dart';
import '../features/dispatch/dispatch_repository.dart';
import '../features/dispatch/dispatch_screen.dart';
import '../features/home/home_screen.dart';
import '../features/photos/receipt_photo_controller.dart';
import '../features/receiving/receiving_repository.dart';
import '../features/receiving/screens/receipt_sync_screen.dart';
import '../features/receiving/screens/receiving_queue_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/stock/stock_screen.dart';
import '../l10n/generated/worker_strings.dart';
import '../offline/dispatch_store.dart';
import '../offline/receiving_store.dart';
import '../offline/receipt_sync_controller.dart';
import 'session/session_controller.dart';

class WorkerShell extends StatefulWidget {
  const WorkerShell({
    super.key,
    required this.session,
    required this.receivingStore,
    required this.sync,
    this.photos,
    this.notes,
    this.dispatchStore,
    required this.locale,
    required this.onLocaleChanged,
  });

  final SessionController session;
  final ReceivingStore receivingStore;
  final ReceiptSyncController sync;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;
  final DispatchStore? dispatchStore;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<WorkerShell> createState() => _WorkerShellState();
}

class _WorkerShellState extends State<WorkerShell> {
  var _section = 0;

  DispatchRepository? get _dispatch {
    final store = widget.dispatchStore;
    final session = widget.session;
    if (store == null || session.receivingScope == null) return null;
    return DispatchRepository(session, store);
  }

  void _openDispatch() {
    final repository = _dispatch;
    if (repository == null) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => DispatchScreen(repository: repository)),
    );
  }

  ReceivingRepository? _receiving() {
    final session = widget.session;
    final scope = session.receivingScope;
    if (scope == null) return null;
    return ReceivingRepository(
      session,
      widget.receivingStore,
      scope,
      widget.sync,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final session = widget.session;
    final warehouse = session.warehouse!;
    final dispatch = _dispatch;
    return Scaffold(
      body: _section == 1 && dispatch != null
          ? StockScreen(repository: dispatch, warehouseName: warehouse.name)
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListView(
                    key: ValueKey(_section),
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Image.asset(
                          'assets/brand/jahez-icon-brand.png',
                          width: 40,
                          height: 34,
                          excludeFromSemantics: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_section == 0)
                        HomeScreen(
                          warehouseName: warehouse.name,
                          onDispatch: dispatch == null ? null : _openDispatch,
                          onSync: () {
                            final receiving = _receiving();
                            if (receiving == null) return;
                            Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => ReceiptSyncScreen(
                                  sync: widget.sync,
                                  receiving: receiving,
                                  photos: widget.photos,
                                  notes: widget.notes,
                                ),
                              ),
                            );
                          },
                          onReceiving: () {
                            final receiving = _receiving();
                            if (receiving == null) return;
                            Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (context) => ReceivingQueueScreen(
                                  repository: receiving,
                                  warehouseName: warehouse.name,
                                  photos: widget.photos,
                                  notes: widget.notes,
                                ),
                              ),
                            );
                          },
                        )
                      else
                        SettingsScreen(
                          warehouseName: warehouse.name,
                          locale: widget.locale,
                          onLocaleChanged: widget.onLocaleChanged,
                          onSignOut: session.signOut,
                          countDrafts: () async {
                            final scope = session.receivingScope;
                            if (scope == null) return 0;
                            final receiving = await widget.receivingStore
                                .countDrafts(scope);
                            final saved = await dispatch?.draft();
                            return receiving +
                                (saved != null && saved.operation == null
                                    ? 1
                                    : 0);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section,
        onDestinationSelected: (section) {
          session.markActivity();
          if (session.phase == SessionPhase.ready) {
            setState(() => _section = section);
          }
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: strings.home,
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            label: strings.stock,
            enabled: dispatch != null,
          ),
          NavigationDestination(
            icon: const Icon(Icons.assignment_outlined),
            label: strings.activity,
            enabled: false,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: strings.settings,
          ),
        ],
      ),
    );
  }
}
