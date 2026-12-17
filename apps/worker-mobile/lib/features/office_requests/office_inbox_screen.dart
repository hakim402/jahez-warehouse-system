import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../photos/receipt_photo_controller.dart';
import 'office_request_labels.dart';
import 'office_request_screen.dart';
import 'office_requests.dart';

class OfficeInboxScreen extends StatefulWidget {
  const OfficeInboxScreen({super.key, required this.requests, this.photos});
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
      if (mounted) requests.load();
    });
  }

  Future<void> _open(WorkerInboxItem item) async {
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
                        child: FutureBuilder(
                          future: _previews.putIfAbsent(item.id, () async {
                            final (review, receipt) = await requests.detail(
                              item.reviewId,
                            );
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (snapshot.data case (_, final number))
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
                                mainAxisAlignment: MainAxisAlignment.center,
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
