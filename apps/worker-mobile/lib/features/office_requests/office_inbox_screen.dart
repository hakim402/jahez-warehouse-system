import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../offline/receiving_receipt.dart';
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
    this.receiptHistory,
    this.onReceiving,
  });
  final Future<List<LocalReceipt>> Function()? receiptHistory;
  final WorkerAlerts? alerts;
  final VoidCallback? onOpenSync;
  final String? notificationId;
  final OfficeRequests requests;
  final Future<void> Function(String)? onReceiving;
  final ReceiptPhotoController? photos;

  @override
  State<OfficeInboxScreen> createState() => _OfficeInboxScreenState();
}

class _OfficeInboxScreenState extends State<OfficeInboxScreen>
    with WidgetsBindingObserver {
  String _filter = 'reply';
  String _query = '';
  final _searchController = TextEditingController();
  int _generation = 0;
  final _receiptSearch = <String, String>{};
  final _resolved = <String, (WorkerReview, String)>{};
  final _searchData = <String, String>{};
  final _previewErrors = <String>{};

  bool _needsReply(WorkerInboxItem item) {
    if (item.isMessage || item.kind == 'receiving') return false;
    final review = _resolved[item.id]?.$1;
    if (review == null) {
      return !const {'approved', 'resolved', 'replied'}.contains(item.kind);
    }
    if (item.issueId != null) {
      return review.issue(item.issueId)?['status'] == 'returned';
    }
    return review.status == 'returned' ||
        review.issues.any((issue) => issue['status'] == 'returned');
  }

  void _primePreviews() {
    if (!mounted || !requests.active) return;
    for (final item in requests.items.values.where(
      (item) => !item.isMessage && item.reviewId != null,
    )) {
      final generation = _generation;
      _previews.putIfAbsent(item.id, () async {
        try {
          final (review, receipt) = await requests.detail(item.reviewId!);
          if (mounted && requests.active && generation == _generation) {
            setState(() {
              _resolved[item.id] = (review, receipt.number);
              _searchData[item.id] = [
                receipt.number,
                for (final row in review.latestLines) ...[
                  row['observedName'],
                  row['description'],
                  row['modelNo'],
                ],
                for (final product in review.products.values) ...[
                  product.details['nameEn'],
                  product.details['nameAr'],
                  product.details['nameCn'],
                  product.details['modelNo'],
                ],
              ].whereType<String>().join(' ').toLowerCase();
              _previewErrors.remove(item.id);
            });
          }
          return (review, receipt.number);
        } catch (_) {
          if (mounted && requests.active && generation == _generation) {
            setState(() => _previewErrors.add(item.id));
          }
          return null;
        }
      });
    }
  }

  Future<void> _loadSearchContext() async {
    try {
      final rows = await widget.receiptHistory?.call();
      if (!mounted || !requests.active || rows == null) return;
      setState(() {
        _receiptSearch.clear();
        for (final row in rows) {
          final id = row.acknowledgment?.id;
          if (id != null) {
            _receiptSearch[id] = [
              row.order.supplierFor(
                Localizations.localeOf(context).languageCode,
              ),
              row.order.shippingMark,
              row.payload['proposedCustomerName'],
              row.payload['customerName'],
              row.payload['shippingMark'],
            ].whereType<String>().join(' ').toLowerCase();
          }
        }
      });
    } catch (_) {
      /* Optional local search context must not hide office tasks. */
    }
  }

  Future<void> _refresh() async {
    _generation++;
    unawaited(_loadSearchContext());
    _previews.clear();
    _resolved.clear();
    _searchData.clear();
    _previewErrors.clear();
    await requests.load();
    _primePreviews();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  @override
  void dispose() {
    _searchController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _previews = <String, Future<(WorkerReview, String)?>>{};

  OfficeRequests get requests => widget.requests;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      requests.load();
      unawaited(_loadSearchContext());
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
    if (item.kind == 'receiving' && item.orderId != null) {
      if (widget.onReceiving == null) return;
      await requests.open(item);
      if (mounted && requests.active) await widget.onReceiving!(item.orderId!);
      return;
    }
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
      _resolved.remove(item.id);
    });
    if (available == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(WorkerStrings.of(context).officeUnavailable)),
      );
    }
    await requests.load();
  }

  Widget _refreshAction(WorkerStrings strings) => IconButton(
    tooltip: strings.activityRefresh,
    onPressed: requests.busy || !requests.active ? null : _refresh,
    style: IconButton.styleFrom(foregroundColor: JahezColors.deep),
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
                  'foreground' => s.alertForegroundOnly,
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
          ListenableBuilder(
            listenable: requests,
            builder: (context, _) => _refreshAction(s),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: requests,
          builder: (context, _) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _primePreviews(),
            );
            final query = _query.trim().toLowerCase();
            final items =
                requests.items.values
                    .where(
                      (item) => switch (_filter) {
                        'reply' => _needsReply(item),
                        'unread' => !item.opened,
                        _ => true,
                      },
                    )
                    .where(
                      (item) =>
                          query.isEmpty ||
                          [
                            item.subject,
                            item.message,
                            item.senderName,
                            _searchData[item.id],
                            _receiptSearch[_resolved[item.id]?.$1.receiptId],
                          ].whereType<String>().any(
                            (value) => value.toLowerCase().contains(query),
                          ),
                    )
                    .toList()
                  ..sort((a, b) {
                    final time = b.createdAt.compareTo(a.createdAt);
                    return time != 0 ? time : b.id.compareTo(a.id);
                  });
            final header = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                _OfficeInboxHero(warehouse: requests.session.warehouse?.name),
                const SizedBox(height: 16),
                OfficeSyncStatus(requests: requests),
                WorkflowPanel(
                  color: JahezColors.lavender,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    spacing: 4,
                    children: [
                      for (final entry in [
                        ('reply', s.workerNeedsReply),
                        ('unread', s.officeUnread),
                        ('all', s.officeAll),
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
                            selected: _filter == entry.$1,
                            selectedColor: Colors.white,
                            backgroundColor: JahezColors.lavender,
                            side: BorderSide.none,
                            showCheckmark: false,
                            onSelected: (_) =>
                                setState(() => _filter = entry.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: s.workerRequestSearch,
                  ),
                ),
                if (_previewErrors.isNotEmpty)
                  TextButton(
                    onPressed: _refresh,
                    child: Text(s.officeLoadFailed),
                  ),
                const SizedBox(height: 12),
              ],
            );
            final showEmpty =
                items.isEmpty &&
                !requests.offline &&
                !requests.busy &&
                !requests.failed &&
                requests.cursor == null &&
                _previewErrors.isEmpty &&
                requests.items.values
                    .where((item) => !item.isMessage && item.reviewId != null)
                    .every(
                      (item) =>
                          _resolved.containsKey(item.id) ||
                          _previewErrors.contains(item.id),
                    );
            if (showEmpty) {
              return RefreshIndicator(
                onRefresh: _refresh,
                child: WorkerEmptyScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                  emptyState: OfficeInboxEmpty(
                    newOnly: _filter != 'all' || query.isNotEmpty,
                    title: _filter == 'reply'
                        ? s.workerNoReplies
                        : query.isNotEmpty
                        ? s.workerNoSearchResults
                        : null,
                    message: _filter == 'reply' ? s.workerNoRepliesHelp : null,
                    onShowAll: () => setState(() {
                      _filter = 'all';
                      _query = '';
                      _searchController.clear();
                    }),
                  ),
                  children: [header],
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                itemCount: items.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) return header;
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
                            ],
                          ),
                        ),
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 6),
                        color: Colors.white,
                        child: (item.isMessage || item.kind == 'receiving')
                            ? ListTile(
                                onTap: () => _open(item),
                                leading: const WorkflowIcon(Icons.mail_outline),
                                title: Text(
                                  item.kind == 'receiving'
                                      ? s.alertNewReceiving
                                      : item.subject ?? s.officeRequests,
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
                                future: _previews[item.id],
                                builder: (context, snapshot) {
                                  final review =
                                      snapshot.data?.$1 ??
                                      _resolved[item.id]?.$1;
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
