import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../photos/receipt_photo_controller.dart';
import 'office_request_labels.dart';
import 'office_request_screen.dart';
import 'office_requests.dart';
import 'worker_alerts.dart';
import 'office_sync_status.dart';
import 'office_inbox_empty.dart';

class OfficeInboxScreen extends StatefulWidget {
  const OfficeInboxScreen({
    super.key,
    required this.requests,
    this.photos,
    this.alerts,
    this.onOpenSync,
    this.notificationId,
  });
  final WorkerAlerts? alerts;
  final VoidCallback? onOpenSync;
  final String? notificationId;
  final OfficeRequests requests;
  final ReceiptPhotoController? photos;

  @override
  State<OfficeInboxScreen> createState() => _OfficeInboxScreenState();
}

class _OfficeInboxScreenState extends State<OfficeInboxScreen>
    with WidgetsBindingObserver {
  bool _newOnly = true;
  Timer? _expiryTimer;

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    final now = DateTime.now();
    final expiries =
        requests.items.values
            .map((item) => item.newUntil)
            .whereType<DateTime>()
            .where((time) => time.isAfter(now))
            .toList()
          ..sort();
    if (expiries.isNotEmpty) {
      _expiryTimer = Timer(expiries.first.difference(now), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _previews = <String, Future<(WorkerReview, String)>>{};

  OfficeRequests get requests => widget.requests;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      requests.load();
      final id = widget.notificationId;
      if (id != null) _resolve(id);
    });
  }

  Future<void> _resolve(String id) async {
    try {
      final item = await requests.resolveAlert(id);
      if (mounted &&
          requests.active &&
          ModalRoute.of(context)?.isCurrent == true &&
          item != null) {
        await _open(item);
      }
    } catch (_) {
      // The recipient inbox remains visible for expired or inaccessible tasks.
    }
  }

  Future<void> _open(WorkerInboxItem item) async {
    if (item.isMessage) {
      try {
        await requests.open(item);
        if (!mounted || !requests.active) return;
        final current = requests.items[item.id]!;
        await showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.white,
          builder: (context) {
            final s = WorkerStrings.of(context);
            final dates = MaterialLocalizations.of(context);
            final time = current.createdAt.toLocal();
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: WorkflowIcon(Icons.chat_bubble_outline, big: true),
                    ),
                    const SizedBox(height: 10),
                    WorkflowHeading(
                      current.subject ?? s.workflowMessageFromOffice,
                      subtitle: [
                        current.senderName ?? s.officeStaff,
                        dates.formatShortDate(time),
                        dates.formatTimeOfDay(TimeOfDay.fromDateTime(time)),
                      ].join(' · '),
                    ),
                    OfficeSyncStatus(requests: requests),
                    Text(
                      current.message ?? '',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(dates.closeButtonLabel),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      } catch (_) {
        if (!mounted || !requests.active) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(WorkerStrings.of(context).officeUnavailable)),
        );
      }
      return;
    }
    if (item.reviewId == null) return;
    final available = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => OfficeRequestScreen(
          requests: requests,
          notification: item,
          photos: widget.photos,
          onOpenSync: widget.onOpenSync,
        ),
      ),
    );
    if (!mounted || !requests.active) return;
    setState(() {
      _previews.remove(item.id);
    });
    if (available == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(WorkerStrings.of(context).officeUnavailable)),
      );
    }
    await requests.load();
  }

  Widget _refreshAction(WorkerStrings strings) => IconButton.outlined(
    tooltip: strings.activityRefresh,
    onPressed: requests.busy || !requests.active ? null : () => requests.load(),
    style: IconButton.styleFrom(
      foregroundColor: JahezColors.deep,
      backgroundColor: Colors.white,
      side: const BorderSide(color: JahezColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    icon: const Icon(Icons.refresh_rounded, size: 22),
  );

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final dates = MaterialLocalizations.of(context);
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        actions: [
          if (widget.alerts case final alerts?)
            ListenableBuilder(
              listenable: alerts,
              builder: (context, _) {
                if (alerts.permission == 'unavailable') {
                  return const SizedBox.shrink();
                }
                String message() => switch (alerts.permission) {
                  'denied' => s.pushDenied,
                  'signin' => s.pushSignIn,
                  'allowed' => s.pushEnabled,
                  'pending' => s.pushPending,
                  _ => s.pushEnable,
                };
                return IconButton(
                  tooltip: message(),
                  icon: const Icon(Icons.notifications_outlined),
                  onPressed: () async {
                    await alerts.refresh(ask: true);
                    if (!context.mounted || !alerts.active) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(message())));
                  },
                );
              },
            ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: requests,
          builder: (context, _) {
            _scheduleExpiry();
            final now = DateTime.now();
            final items =
                requests.items.values
                    .where((i) => !_newOnly || i.isNewAt(now))
                    .toList()
                  ..sort((a, b) {
                    final time = b.createdAt.compareTo(a.createdAt);
                    return time != 0 ? time : b.id.compareTo(a.id);
                  });
            return RefreshIndicator(
              onRefresh: () => requests.load(),
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                itemCount: items.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 16),
                        _OfficeInboxHero(
                          warehouse: requests.session.warehouse?.name,
                        ),
                        const SizedBox(height: 16),
                        OfficeSyncStatus(requests: requests),
                        WorkflowPanel(
                          color: JahezColors.lavender,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            spacing: 4,
                            children: [
                              for (final entry in [
                                (true, s.officeNew),
                                (false, s.officeAll),
                              ])
                                Expanded(
                                  child: ChoiceChip(
                                    label: SizedBox(
                                      width: double.infinity,
                                      child: Text(
                                        entry.$2,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    selected: _newOnly == entry.$1,
                                    selectedColor: Colors.white,
                                    backgroundColor: JahezColors.lavender,
                                    side: BorderSide.none,
                                    showCheckmark: false,
                                    onSelected: (_) =>
                                        setState(() => _newOnly = entry.$1),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (items.isEmpty)
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: _refreshAction(s),
                          ),
                      ],
                    );
                  }
                  if (index == items.length + 1) {
                    return Column(
                      children: [
                        if (requests.busy)
                          const Padding(
                            padding: EdgeInsets.all(18),
                            child: CircularProgressIndicator(),
                          ),
                        if (requests.failed)
                          TextButton(
                            onPressed: () => requests.load(),
                            child: Text(s.officeLoadFailed),
                          ),
                        if (items.isEmpty && requests.offline && !requests.busy)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(s.officeNoCached),
                          ),
                        if (items.isEmpty &&
                            !requests.offline &&
                            !requests.busy &&
                            !requests.failed &&
                            requests.cursor == null)
                          OfficeInboxEmpty(
                            newOnly: _newOnly,
                            onShowAll: () => setState(() => _newOnly = false),
                          ),
                        if (requests.cursor != null && !requests.busy)
                          TextButton(
                            onPressed: () => requests.load(more: true),
                            child: Text(s.officeMore),
                          ),
                      ],
                    );
                  }
                  final item = items[index - 1];
                  final local = item.createdAt.toLocal();
                  final time = dates.formatTimeOfDay(
                    TimeOfDay.fromDateTime(local),
                  );
                  final date = DateUtils.dateOnly(local);
                  final previous = index <= 1
                      ? null
                      : DateUtils.dateOnly(
                          items[index - 2].createdAt.toLocal(),
                        );
                  return Column(
                    key: ValueKey(item.id),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (date != previous)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    _dayLabel(context, date),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ),
                              ),
                              if (index == 1) _refreshAction(s),
                            ],
                          ),
                        ),
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 6),
                        color: Colors.white,
                        child: item.isMessage
                            ? ListTile(
                                onTap: () => _open(item),
                                leading: const WorkflowIcon(Icons.mail_outline),
                                title: Text(
                                  item.subject ?? s.officeRequests,
                                  style: TextStyle(
                                    fontWeight: item.opened
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    item.senderName ??
                                        s.workflowMessageFromOffice,
                                    time,
                                  ].join(' · '),
                                ),
                                trailing: item.opened
                                    ? const Icon(Icons.chevron_right)
                                    : WorkflowBadge(s.officeUnread),
                              )
                            : FutureBuilder(
                                future: item.reviewId == null
                                    ? null
                                    : _previews.putIfAbsent(item.id, () async {
                                        final (review, receipt) = await requests
                                            .detail(item.reviewId!);
                                        return (review, receipt.number);
                                      }),
                                builder: (context, snapshot) {
                                  final review = snapshot.data?.$1;
                                  final status =
                                      review?.issue(item.issueId)?['status'] ??
                                      review?.status ??
                                      item.kind;
                                  return ListTile(
                                    onTap: () => _open(item),
                                    leading: WorkflowIcon(
                                      status == 'approved'
                                          ? Icons.check_circle_outline
                                          : Icons.assignment_outlined,
                                      tone: reviewTone(status),
                                    ),
                                    title: Text(
                                      officeHeading(
                                        s,
                                        review?.issue(item.issueId)?['kind'] ??
                                            item.kind,
                                      ),
                                      style: TextStyle(
                                        fontWeight: item.opened
                                            ? FontWeight.w500
                                            : FontWeight.w700,
                                      ),
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (snapshot.data case (
                                          _,
                                          final number,
                                        ))
                                          Text(number),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            WorkflowBadge(
                                              reviewStatus(s, status),
                                              tone: reviewTone(status),
                                            ),
                                            Text(time),
                                          ],
                                        ),
                                      ],
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

String _dayLabel(BuildContext context, DateTime date) {
  final today = DateUtils.dateOnly(DateTime.now());
  final s = WorkerStrings.of(context);
  if (date == today) return s.activityToday;
  if (date == DateUtils.addDaysToDate(today, -1)) return s.activityYesterday;
  return MaterialLocalizations.of(context).formatMediumDate(date);
}

class _OfficeInboxHero extends StatelessWidget {
  const _OfficeInboxHero({required this.warehouse});

  final String? warehouse;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return WorkflowPanel(
      color: JahezColors.lavender,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final label = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  WorkerStrings.of(context).officeRequests,
                  style: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (warehouse case final name? when name.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  name,
                  style: text.bodyMedium?.copyWith(color: JahezColors.muted),
                ),
              ],
            ],
          );
          final illustration = Image.asset(
            'assets/brand/activity-history.png',
            width: 80,
            height: 72,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
          );
          if (constraints.maxWidth < 290 ||
              MediaQuery.textScalerOf(context).scale(24) > 36) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                label,
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: illustration,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: label),
              const SizedBox(width: 8),
              illustration,
            ],
          );
        },
      ),
    );
  }
}
