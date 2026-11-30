import 'package:flutter/material.dart';

import '../features/delivery_notes/delivery_note_controller.dart';
import '../features/delivery_notes/delivery_note_screen.dart';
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

  void _openDeliveryNote() {
    final receiving = _receiving();
    final notes = widget.notes;
    if (receiving == null || notes == null) return;
    final strings = WorkerStrings.of(context);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DeliveryNoteScreen(
          controller: notes,
          receiving: receiving,
          photos: widget.photos,
          backLabel: strings.backToHome,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final session = widget.session;
    final warehouse = session.warehouse!;
    final dispatch = _dispatch;
    final receiving = _receiving();
    final isHome = _section == 0;
    final navigation = NavigationBar(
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
    );
    return Scaffold(
      body: _section == 1 && dispatch != null
          ? StockScreen(repository: dispatch, warehouseName: warehouse.name)
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListView(
                    key: ValueKey(_section),
                    padding: isHome
                        ? const EdgeInsets.fromLTRB(18, 8, 18, 16)
                        : const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      if (isHome) ...[
                        if (receiving != null)
                          HomeScreen(
                            key: ValueKey(session.receivingScope),
                            warehouseName: warehouse.name,
                            receiving: receiving,
                            photos: widget.photos,
                            notes: widget.notes,
                            onCaptureNote: widget.notes == null
                                ? null
                                : _openDeliveryNote,
                            onDispatch: dispatch == null ? null : _openDispatch,
                            onSync: () {
                              if (!receiving.active) return;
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
                              if (!receiving.active) return;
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
                          ),
                      ] else ...[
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
                    ],
                  ),
                ),
              ),
            ),
      bottomNavigationBar: isHome || _section == 1
          ? SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 584),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: navigation,
                    ),
                  ),
                ),
              ),
            )
          : navigation,
    );
  }
}
