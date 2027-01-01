import 'dart:async';

import 'package:flutter/foundation.dart';
import '../features/receiving/screens/receipt/receipt_order_editor.dart';
import 'package:flutter/material.dart';

import '../features/activity/activity_repository.dart';
import '../features/activity/activity_screen.dart';
import '../features/delivery_notes/delivery_note_controller.dart';
import '../features/delivery_notes/delivery_note_screen.dart';
import '../features/dispatch/dispatch_repository.dart';
import '../features/dispatch/dispatch_screen.dart';
import '../features/home/home_screen.dart';
import '../features/office_requests/office_inbox_screen.dart';
import '../features/office_requests/office_requests.dart';
import '../features/office_requests/worker_alerts.dart';
import '../features/photos/receipt_photo_controller.dart';
import '../features/receiving/receiving_repository.dart';
import '../features/receiving/customer_delivery/customer_delivery_screen.dart';
import '../features/receiving/screens/receipt_sync_screen.dart';
import '../features/receiving/screens/receiving_queue_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/stock/stock_screen.dart';
import '../l10n/generated/worker_strings.dart';
import '../offline/dispatch_store.dart';
import '../offline/office_reply_store.dart';
import '../offline/receiving_store.dart';
import '../offline/receipt_sync_controller.dart';
import '../shared/widgets/worker_workflow.dart';
import 'session/session_controller.dart';
import 'worker_theme.dart';

class WorkerShell extends StatefulWidget {
  const WorkerShell({
    super.key,
    required this.session,
    required this.receivingStore,
    required this.sync,
    this.photos,
    this.notes,
    this.dispatchStore,
    this.officeReplyStore,
    required this.locale,
    required this.onLocaleChanged,
  });

  final SessionController session;
  final ReceivingStore receivingStore;
  final ReceiptSyncController sync;
  final ReceiptPhotoController? photos;
  final DeliveryNoteController? notes;
  final DispatchStore? dispatchStore;
  final OfficeReplyStore? officeReplyStore;
  final Locale locale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  State<WorkerShell> createState() => _WorkerShellState();
}

class _WorkerShellState extends State<WorkerShell> with WidgetsBindingObserver {
  OfficeRequests? _requests;
  WorkerAlerts? _alerts;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final drafts = widget.officeReplyStore;
    if (drafts != null) {
      _requests = OfficeRequests(widget.session, drafts);
      _requests!.load();
      _alerts = WorkerAlerts(
        _requests!,
        (id) {
          if (mounted) unawaited(_openAlert(id));
        },
        onReceiving: _openReceivingAlert,
        onQueueChanged: () => widget.sync.sync(refreshQueue: true).then((_) {}),
        receivingBody: switch (widget.locale.languageCode) {
          'ar' => 'طلب استلام جديد',
          'zh' => '新收货任务',
          _ => 'New receiving order',
        },
        officeBody: switch (widget.locale.languageCode) {
          'ar' => 'طلب جديد من المكتب',
          'zh' => '新的办公室请求',
          _ => 'New office request',
        },
        provider: switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'apns',
          TargetPlatform.android => 'xiaomi',
          _ => null,
        },
      );
      _alerts!.start();
      widget.sync.addListener(_onSync);
      _replayReplies();
    }
  }

  void _onSync() {
    if (widget.sync.busy) {
      _replayReplies();
      _alerts?.refresh();
    }
  }

  Future<void> _replayReplies() async {
    try {
      await _requests?.replayPending(() => widget.sync.canReplay);
    } catch (_) {
      // A failed database read will be retried on the next foreground sync.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _alerts?.foreground(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _alerts?.foreground(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_requests != null) widget.sync.removeListener(_onSync);
    _alerts?.dispose();
    _requests?.dispose();
    super.dispose();
  }

  Future<void> _openAlert(String? id) async {
    final requests = _requests;
    if (requests == null || !requests.active || !mounted) return;
    if (id != null) {
      try {
        final item = await requests.resolveAlert(id);
        if (!mounted || !requests.active) return;
        if (item?.kind == 'receiving' && item?.orderId != null) {
          await requests.open(item!);
          if (mounted && requests.active) {
            await _openReceivingAlert(item.orderId!);
          }
          return;
        }
      } catch (_) {
        /* Stale alerts fall back to authenticated inbox. */
      }
    }
    if (mounted && requests.active) _openOfficeInbox(notificationId: id);
  }

  Future<void> _openReceivingAlert(String id) async {
    final scope = widget.session.receivingScope;
    if (scope == null || !mounted) return;
    final repository = ReceivingRepository(
      widget.session,
      widget.receivingStore,
      scope,
      widget.sync,
    );
    try {
      final order = await repository.readyOrder(id);
      final data = await repository.read();
      if (!mounted || !repository.active) return;
      if (order != null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (context) => ReceiptOrderEditor(
              order: order,
              data: data,
              repository: repository,
              photos: widget.photos,
              onOpenOffice: _openOfficeInbox,
              onDone: () => Navigator.of(context).pop(),
            ),
          ),
        );
      } else {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ReceivingQueueScreen(
              repository: repository,
              warehouseName: repository.warehouseName ?? '',
              photos: widget.photos,
              notes: widget.notes,
              onOpenOffice: _openOfficeInbox,
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted && repository.active) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(WorkerStrings.of(context).queueUnavailable)),
        );
      }
    }
  }

  void _openOfficeInbox({bool fromAlert = false, String? notificationId}) {
    final requests = _requests;
    if (requests == null || !requests.active) return;
    // Keep any receiving draft underneath a worker-initiated alert route.
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OfficeInboxScreen(
          requests: requests,
          receiptHistory: widget.sync.history,
          photos: widget.photos,
          alerts: _alerts,
          notificationId: notificationId,
          onReceiving: _openReceivingAlert,
          onOpenSync: _openSync,
        ),
      ),
    );
  }

  Widget? _officeEntry(WorkerStrings strings) {
    final requests = _requests;
    if (requests == null) return null;
    return ListenableBuilder(
      listenable: requests,
      builder: (context, _) {
        final count = requests.items.values
            .where((item) => !item.opened)
            .length;
        return Card.outlined(
          color: Colors.white,
          margin: EdgeInsets.zero,
          child: ListTile(
            onTap: _openOfficeInbox,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 1,
            ),
            minTileHeight: 50,
            leading: const Icon(
              Icons.chat_bubble_outline,
              color: JahezColors.deep,
            ),
            title: Text(
              strings.officeRequests,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (count > 0)
                  Badge(
                    label: Text(requests.cursor == null ? '$count' : '$count+'),
                    backgroundColor: JahezColors.lavender,
                    textColor: JahezColors.deep,
                  ),
                const SizedBox(width: 8),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        );
      },
    );
  }

  var _section = 0;

  DispatchRepository? get _dispatch {
    final store = widget.dispatchStore;
    final session = widget.session;
    if (store == null || session.receivingScope == null) return null;
    return DispatchRepository(session, store);
  }

  ActivityRepository? get _activity {
    final session = widget.session;
    if (session.receivingScope == null) return null;
    return ActivityRepository(session);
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

  void _openSync() {
    final receiving = _receiving();
    if (receiving == null || !receiving.active) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptSyncScreen(
          sync: widget.sync,
          receiving: receiving,
          photos: widget.photos,
          notes: widget.notes,
          requests: _requests,
          warehouseName: widget.session.warehouse?.name,
          onOpenOffice: _openOfficeInbox,
        ),
      ),
    );
  }

  void _openDeliveryChoice() {
    final repository = _receiving();
    if (repository == null) return;
    openDeliveryChoice(
      context,
      repository: repository,
      photos: widget.photos,
      supplier: _openDeliveryNote,
      onOffice: _openOfficeInbox,
      requests: _requests,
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
    _alerts?.receivingBody = strings.alertNewReceiving;
    _alerts?.officeBody = strings.alertNewOffice;
    final session = widget.session;
    final warehouse = session.warehouse!;
    final dispatch = _dispatch;
    final activity = _activity;
    final receiving = _receiving();
    final isHome = _section == 0;
    final navigation = NavigationBar(
      selectedIndex: _section,
      indicatorColor: JahezColors.border,
      onDestinationSelected: (section) {
        session.markActivity();
        if (session.phase == SessionPhase.ready) {
          setState(() => _section = section);
        }
      },
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: Icon(
            Icons.home,
            color: Theme.of(context).colorScheme.primary,
          ),
          label: strings.home,
        ),
        NavigationDestination(
          icon: const Icon(Icons.inventory_2_outlined),
          label: strings.stock,
          enabled: dispatch != null,
        ),
        NavigationDestination(
          icon: const Icon(Icons.monitor_heart_outlined),
          label: strings.activity,
          enabled: activity != null,
        ),
        NavigationDestination(
          icon: const Icon(Icons.settings_outlined),
          selectedIcon: const Icon(Icons.settings),
          label: strings.settings,
        ),
      ],
    );
    return Scaffold(
      backgroundColor: isHome ? workerWorkflowBackground : null,
      body: _section == 1 && dispatch != null
          ? StockScreen(
              repository: dispatch,
              onHome: () => setState(() => _section = 0),
            )
          : _section == 2 && activity != null
          ? ActivityScreen(repository: activity)
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: ListView(
                    key: ValueKey(_section),
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                    children: [
                      if (isHome) ...[
                        if (receiving != null)
                          HomeScreen(
                            key: ValueKey(session.receivingScope),
                            officeEntry: _officeEntry(strings),
                            receiving: receiving,
                            requests: _requests,
                            photos: widget.photos,
                            notes: widget.notes,
                            onCaptureNote: widget.notes == null
                                ? null
                                : _openDeliveryChoice,
                            onDispatch: dispatch == null ? null : _openDispatch,
                            onSync: _openSync,
                            onReceiving: () {
                              if (!receiving.active) return;
                              Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (context) => ReceivingQueueScreen(
                                    repository: receiving,
                                    warehouseName: warehouse.name,
                                    photos: widget.photos,
                                    notes: widget.notes,
                                    onOpenOffice: _openOfficeInbox,
                                    onDeliveryChoice: _openDeliveryChoice,
                                  ),
                                ),
                              );
                            },
                          ),
                      ] else ...[
                        SettingsScreen(
                          alerts: _alerts,
                          session: session,
                          lastChecked: widget.sync.lastChecked,
                          connected: widget.sync.lastCheckSucceeded,
                          warehouseName: warehouse.name,
                          idleLimit: session.idleLimit,
                          locale: widget.locale,
                          onLocaleChanged: widget.onLocaleChanged,
                          onSignOut: session.signOut,
                          countDrafts: () async {
                            final scope = session.receivingScope;
                            if (scope == null) return 0;
                            final receiving = await widget.receivingStore
                                .countDrafts(scope);
                            final saved = await dispatch?.draft();
                            final owner = session.receivingOwnerScope;
                            final corrections = owner == null
                                ? 0
                                : await widget.officeReplyStore?.countEditable(
                                        owner,
                                      ) ??
                                      0;
                            return corrections +
                                receiving +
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
      bottomNavigationBar: SafeArea(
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
      ),
    );
  }
}
