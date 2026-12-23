import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../photos/receipt_photo_controller.dart';
import 'office_request_labels.dart';
import 'office_request_screen.dart';
import 'office_requests.dart';
import 'worker_alerts.dart';

class OfficeInboxScreen extends StatefulWidget {
  const OfficeInboxScreen({
    super.key,
    required this.requests,
    this.photos,
    this.alerts,
    this.notificationId,
  });
  final WorkerAlerts? alerts;
  final String? notificationId;
  final OfficeRequests requests;
  final ReceiptPhotoController? photos;

  @override
  State<OfficeInboxScreen> createState() => _OfficeInboxScreenState();
}

class _OfficeInboxScreenState extends State<OfficeInboxScreen> {
  bool _unread = false;
  final _previews = <String, Future<(WorkerReview, String)>>{};

  OfficeRequests get requests => widget.requests;

  @override
  void initState() {
    super.initState();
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
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              current.subject ?? WorkerStrings.of(context).officeRequests,
            ),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (current.senderName case final sender?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        sender,
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                  Text(current.message ?? ''),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(MaterialLocalizations.of(context).closeButtonLabel),
              ),
            ],
          ),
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
        ),
      ),
    );
    if (!mounted || !requests.active) return;
    setState(() => _previews.remove(item.id));
    if (available == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(WorkerStrings.of(context).officeUnavailable)),
      );
    }
    await requests.load();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final dates = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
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
          IconButton(
            tooltip: s.retry,
            onPressed: () => requests.load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: requests,
          builder: (context, _) {
            final items =
                requests.items.values
                    .where((i) => !_unread || !i.opened)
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
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    s.officeRequests,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.headlineMedium,
                                  ),
                                  Text(
                                    requests.session.warehouse?.name ?? '',
                                    style: const TextStyle(
                                      color: JahezColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Image.asset(
                              'assets/brand/activity-history.png',
                              width: 48,
                              height: 51,
                              excludeFromSemantics: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text(s.officeAll),
                              selected: !_unread,
                              onSelected: (_) =>
                                  setState(() => _unread = false),
                            ),
                            ChoiceChip(
                              label: Text(s.officeUnread),
                              selected: _unread,
                              onSelected: (_) => setState(() => _unread = true),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                        if (items.isEmpty &&
                            !requests.busy &&
                            !requests.failed &&
                            requests.cursor == null)
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Text(s.officeNoRequests),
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
                  final date = DateUtils.dateOnly(item.createdAt.toLocal());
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
                          child: Text(
                            dates.formatMediumDate(date),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      Card.outlined(
                        margin: const EdgeInsets.only(bottom: 6),
                        color: Colors.white,
                        child: item.isMessage
                            ? ListTile(
                                onTap: () => _open(item),
                                leading: const Icon(
                                  Icons.mail_outline,
                                  color: JahezColors.deep,
                                ),
                                title: Text(
                                  item.subject ?? s.officeRequests,
                                  style: TextStyle(
                                    fontWeight: item.opened
                                        ? FontWeight.w500
                                        : FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(item.senderName ?? ''),
                                trailing: Text(
                                  dates.formatTimeOfDay(
                                    TimeOfDay.fromDateTime(
                                      item.createdAt.toLocal(),
                                    ),
                                  ),
                                ),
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
                                    leading: Image.asset(
                                      'assets/brand/queue-cartons-icon.png',
                                      width: 40,
                                      excludeFromSemantics: true,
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
                                        Text(
                                          reviewStatus(s, status),
                                          style: const TextStyle(
                                            color: JahezColors.deep,
                                          ),
                                        ),
                                      ],
                                    ),
                                    trailing: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          dates.formatTimeOfDay(
                                            TimeOfDay.fromDateTime(
                                              item.createdAt.toLocal(),
                                            ),
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right,
                                          textDirection: null,
                                        ),
                                      ],
                                    ),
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
