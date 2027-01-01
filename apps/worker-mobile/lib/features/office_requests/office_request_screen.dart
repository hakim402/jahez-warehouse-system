import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/widgets/product_thumbnail.dart';
import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../photos/receipt_photo_controller.dart';
import '../photos/receipt_photo_evidence.dart';
import '../../api/receipt_evidence.dart';
import 'office_detail_link.dart';
import 'office_receipt_drawers.dart';
import 'office_reply_screen.dart';
import 'office_request_labels.dart';
import 'office_requests.dart';
import 'office_sync_status.dart';

class OfficeRequestScreen extends StatefulWidget {
  const OfficeRequestScreen({
    super.key,
    required this.requests,
    required this.notification,
    this.photos,
    this.onOpenSync,
  });
  final OfficeRequests requests;
  final WorkerInboxItem notification;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenSync;

  @override
  State<OfficeRequestScreen> createState() => _OfficeRequestScreenState();
}

class _OfficeRequestScreenState extends State<OfficeRequestScreen> {
  WorkerReview? _review;
  Future<ReceiptEvidenceManifest?>? _evidence;
  ReceiptAcknowledgment? _receipt;
  String? _selectedIssue;
  bool _loading = true;
  bool _viewFailed = false;
  bool _loadFailed = false;
  bool _markedOpened = false;
  bool _viewing = false;
  bool _replyDraft = false;
  bool _fullHistory = false;
  late bool _wasOffline;

  OfficeRequests get requests => widget.requests;

  @override
  void initState() {
    super.initState();
    _selectedIssue = widget.notification.issueId;
    _wasOffline = requests.offline;
    requests.addListener(_changed);
    unawaited(_load());
  }

  void _changed() {
    final reconnect = _wasOffline && !requests.offline;
    _wasOffline = requests.offline;
    if (mounted &&
        reconnect &&
        !_loading &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    requests.removeListener(_changed);
    super.dispose();
  }

  Future<void> _load({bool retryStale = true, bool refresh = false}) async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _viewFailed = false;
    });
    try {
      final (review, receipt) = await requests.detail(
        widget.notification.reviewId!,
        requireOnline: refresh,
      );
      if (review.customerDelivery && review.issues.length == 1) {
        _selectedIssue = review.issues.single['id'] as String;
      }
      if (_selectedIssue != null && review.issue(_selectedIssue) == null) {
        throw const ApiFailure(404);
      }
      final issueId = _selectedIssue;
      final draft = issueId == null
          ? null
          : await requests.drafts.read(requests.key(review.id, issueId));
      if (!mounted || !requests.active) return;
      try {
        _evidence = widget.photos?.evidence(receipt.id);
      } catch (_) {
        _evidence = null;
      }
      setState(() {
        _review = review;
        _receipt = receipt;
        _replyDraft = draft != null;
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(_recordViews(review, issueId, retryStale: retryStale));
        }
      });
    } on ApiFailure catch (error) {
      if (!mounted || !requests.active) return;
      if (error.status == 403 || error.status == 404) {
        Navigator.pop(context, false);
      } else {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  Future<void> _recordViews(
    WorkerReview review,
    String? issueId, {
    required bool retryStale,
  }) async {
    if (_viewing || !requests.active) return;
    _viewing = true;
    var failed = false;
    try {
      if (!_markedOpened) {
        try {
          await requests.open(widget.notification);
          _markedOpened = true;
        } catch (_) {
          failed = true;
        }
      }
      if (!mounted ||
          !requests.active ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (!review.viewed) await requests.view(review, null);
      if (!mounted ||
          !requests.active ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      if (issueId != null &&
          review.issue(issueId)?['viewedAt'] == null &&
          _selectedIssue == issueId) {
        await requests.view(review, issueId);
      }
      final (updated, _) = await requests.detail(review.id);
      if (mounted && requests.active) {
        setState(() {
          _review = updated;
          _viewFailed =
              !requests.offline &&
              (failed || updated.revision != review.revision);
        });
      }
    } on ApiFailure catch (error) {
      if (!mounted || !requests.active) return;
      if (error.status == 403 || error.status == 404) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context, false);
        }
      } else if (error.code == 'STALE_REVIEW' && retryStale) {
        // Repaint the newer revision before recording another view.
        await _load(retryStale: false);
      } else {
        setState(() => _viewFailed = true);
      }
    } catch (_) {
      if (mounted) setState(() => _viewFailed = true);
    } finally {
      _viewing = false;
    }
  }

  Future<void> _selectIssue(String? id) async {
    if (_viewing || _loading) return;
    setState(() {
      _selectedIssue = id;
      _replyDraft = false;
      _fullHistory = false;
    });
    await _load();
  }

  Future<void> _reply(WorkerReview review, String issueId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OfficeReplyScreen(
          requests: requests,
          review: review,
          receipt: _receipt!,
          issueId: issueId,
          photos: widget.photos,
          onOpenSync: widget.onOpenSync,
        ),
      ),
    );
    if (mounted && requests.active) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final review = _review;
    final selected = _selectedIssue;
    final singleIssue =
        review?.customerDelivery == true && review!.issues.length == 1;
    final issue = review?.issue(selected);
    final overview = review?.customerDelivery == true && selected == null;
    final openIssue = overview
        ? (review!.issues
                  .where((row) => row['status'] == 'returned')
                  .firstOrNull ??
              review.issues.firstOrNull)
        : null;
    final canReply = issue?['status'] == 'returned' || _replyDraft;
    return Scaffold(
      backgroundColor: workerWorkflowBackground,
      appBar: AppBar(
        backgroundColor: workerWorkflowBackground,
        centerTitle: true,
        title: Text(
          singleIssue
              ? s.workflowReceiptReview
              : selected != null
              ? s.officeUpdate
              : overview
              ? s.workflowReceiptReview
              : s.officeRequests,
        ),
        leading: Navigator.canPop(context)
            ? IconButton(
                icon: const BackButtonIcon(),
                onPressed: () => selected != null && !singleIssue
                    ? _selectIssue(null)
                    : Navigator.pop(context),
              )
            : null,
        actions: [
          IconButton(
            tooltip: s.retry,
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadFailed || review == null
            ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OfficeSyncStatus(
                        requests: requests,
                        reviewId: widget.notification.reviewId,
                      ),
                      Text(
                        requests.offline
                            ? s.officeNoCached
                            : s.officeLoadFailed,
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                key: ValueKey(selected),
                padding: workerWorkflowPadding.copyWith(bottom: 28),
                children: _reviewContent(context, s, review, issue),
              ),
      ),
      bottomNavigationBar: !_loading && !_loadFailed && openIssue != null
          ? WorkflowFooter(
              child: FilledButton.icon(
                onPressed: _viewing
                    ? null
                    : () => _selectIssue(openIssue['id'] as String),
                icon: const Icon(Icons.mark_chat_unread_outlined),
                label: Text(s.reviewOpenRequest),
              ),
            )
          : _loading ||
                _loadFailed ||
                !canReply ||
                review == null ||
                selected == null
          ? null
          : WorkflowFooter(
              child: FilledButton.icon(
                onPressed: () => _reply(review, selected),
                icon: const Icon(Icons.reply),
                label: Text(s.officeReply),
              ),
            ),
    );
  }

  List<Widget> _overviewContent(
    BuildContext context,
    WorkerStrings s,
    WorkerReview review,
    ReceiptAcknowledgment receipt,
    List<ReviewJson> history,
    Widget Function(ReviewJson) historyEntry, {
    ReviewJson? issue,
  }) {
    final text = Theme.of(context).textTheme;
    final lines = review.customerDelivery && review.issues.length == 1
        ? review.latestLines
        : review.relevantLines(review.latestLines, issue);
    final issueId = issue?['id'] as String?;
    final status = issue?['status'] ?? review.status;
    final question = issueId == null ? null : review.question(issueId);
    final requested = officeEvidenceRequests(review, receipt, issue);
    final lastReply = status == 'returned' || issueId == null
        ? null
        : history.where((event) => event['action'] == 'replied').firstOrNull;
    final rowLabels = {
      for (final (index, line) in receipt.lines.indexed)
        if (line['id'] case final String id)
          id: s.deliveryRowOf(index + 1, receipt.lines.length),
    };
    Widget metric(String label, Object? value) => Expanded(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.bodySmall?.copyWith(color: JahezColors.muted),
            ),
            const SizedBox(height: 4),
            Text(
              value?.toString() ?? s.deliveryBasisUnknown,
              style: text.titleMedium,
            ),
          ],
        ),
      ),
    );
    return [
      WorkflowPanel(
        color: JahezColors.lavender,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        receipt.number,
                        style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.officeRevision(review.revision),
                        style: text.bodyMedium?.copyWith(
                          color: JahezColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          WorkflowBadge(
                            reviewStatus(s, status),
                            tone: reviewTone(status),
                          ),
                          if (issue == null
                              ? review.viewed
                              : issue['viewedAt'] != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 5,
                              children: [
                                const Icon(
                                  Icons.visibility_outlined,
                                  size: 17,
                                  color: JahezColors.muted,
                                ),
                                Text(
                                  s.officeViewed,
                                  style: text.bodySmall?.copyWith(
                                    color: JahezColors.muted,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Image.asset(
                  'assets/brand/receiving-review.png',
                  width: 70,
                  height: 76,
                  excludeFromSemantics: true,
                ),
              ],
            ),
            const Divider(height: 28, color: JahezColors.border),
            OfficeSyncStatus(requests: requests, reviewId: review.id),
          ],
        ),
      ),
      if (_viewFailed)
        TextButton(onPressed: _load, child: Text(s.officeViewFailed)),
      if (issue == null)
        for (final issue in review.issues) ...[
          const SizedBox(height: 12),
          WorkflowPanel(
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              onTap: _viewing
                  ? null
                  : () => _selectIssue(issue['id'] as String),
              leading: WorkflowIcon(
                Icons.chat_bubble_outline,
                tone: reviewTone(issue['status']),
              ),
              title: Text(
                officeIssueLabel(s, issue['kind']),
                style: text.titleMedium,
              ),
              subtitle: Text(
                issue['status'] == 'returned'
                    ? s.reviewReplyNeeded
                    : reviewStatus(s, issue['status']),
              ),
              trailing: const Icon(Icons.chevron_right),
            ),
          ),
        ],
      if (lastReply != null) ...[
        const SizedBox(height: 12),
        WorkflowNotice(
          title: s.officeReplySent,
          metadata: reviewEventMetadata(context, review, lastReply),
          message: lastReply['note'] as String?,
          icon: Icons.check_circle_outline,
          tone: WorkerTone.success,
        ),
      ],
      if (question != null) ...[
        const SizedBox(height: 12),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: WorkerTone.attention.foreground,
                  width: 3,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                spacing: 12,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const WorkflowIcon(
                    Icons.chat_bubble_outline,
                    tone: WorkerTone.attention,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.reviewOfficeRequest, style: text.titleMedium),
                        const SizedBox(height: 4),
                        Text(
                          reviewEventMetadata(context, review, question),
                          style: text.bodySmall?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                        if (question['note'] case final String note
                            when note.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(note, style: text.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
      if (issueId != null &&
          (requested.isNotEmpty || status == 'returned')) ...[
        WorkflowSection(
          status == 'returned'
              ? s.officeWhatToSend
              : s.workflowRequestedEvidence,
        ),
        _RequestedEvidence(
          requested: requested,
          issueId: issueId,
          showCount: status == 'returned',
          row: rowLabels[issue?['receiptLineId']],
          receipt: receipt,
          photos: widget.photos,
          manifest: _evidence,
          showPreviews: false,
          compact: true,
        ),
      ],
      if (issue == null && review.status == 'approved') ...[
        const SizedBox(height: 12),
        WorkflowNotice(
          title: s.workflowReceiptApproved,
          icon: Icons.check_circle_outline,
          tone: WorkerTone.success,
          message: receipt.stockState == 'released'
              ? '${s.workflowStockReleased} · ${s.dispatchCartons(receipt.releasedCartons)}'
              : null,
        ),
      ],
      WorkflowSection(
        s.deliverySummaryGoods,
        trailing: Text(
          s.deliveryProductItems(lines.length),
          style: text.bodySmall?.copyWith(color: JahezColors.muted),
        ),
      ),
      for (final pack in lines) ...[
        WorkflowPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 12,
                children: [
                  const WorkflowIcon(Icons.inventory_2_outlined),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (pack['observedName'] ?? s.workflowItemPhoto)
                              .toString(),
                          style: text.titleMedium,
                        ),
                        if (pack['modelNo'] case final String model)
                          Text(
                            s.receivingModel(model),
                            style: text.bodySmall?.copyWith(
                              color: JahezColors.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 24, color: JahezColors.border),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  metric(s.officeCartons, pack['cartons']),
                  metric(
                    s.officeCarrierLabel,
                    (pack['deliveryGoods'] as Map?)?['declaredCartons'],
                  ),
                  metric(
                    s.deliveryVolume,
                    pack['cbm'] == null ? null : '${pack['cbm']} CBM',
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (widget.photos case final photos?)
        FutureBuilder(
          future: _evidence,
          builder: (context, snapshot) {
            final manifest = snapshot.data;
            if (manifest == null || manifest.entries.isEmpty) {
              return const SizedBox.shrink();
            }
            return WorkflowPanel(
              padding: EdgeInsets.zero,
              child: OfficeDetailLink(
                icon: Icons.photo_library_outlined,
                title: s.receiptPhotos,
                subtitle: receipt.number,
                body: RemoteEvidenceWrap(
                  controller: photos,
                  manifest: manifest,
                  receiptLineIds: rowLabels.keys.toSet(),
                  includeReceiptEvidence: true,
                  entryScopeLabels: rowLabels,
                  showHeading: false,
                  rows: true,
                ),
              ),
            );
          },
        ),
      WorkflowSection(s.simpleMoreDetails),
      WorkflowPanel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            OfficeDetailLink(
              icon: Icons.straighten,
              title: s.reviewObservedValues,
              subtitle:
                  '${receipt.number} · ${s.officeRevision(review.revision)}',
              body: ReceiptObservedValues(
                lines: review.relevantLines(review.latestLines, issue),
              ),
            ),
            for (final (index, revision) in review.revisions.reversed.indexed)
              if (index != 0) ...[
                const Divider(height: 1, color: JahezColors.border),
                OfficeDetailLink(
                  icon: Icons.history,
                  title: index == review.revisions.length - 1
                      ? s.officeOriginal
                      : s.officeRevision(revision['revision'] as int),
                  body: OfficeComparison(
                    review: review,
                    issue: issue,
                    lines: reviewRows(revision['lines']),
                  ),
                ),
              ],
            if (history.isNotEmpty) ...[
              const Divider(height: 1, color: JahezColors.border),
              OfficeDetailLink(
                icon: Icons.history,
                title: s.officeHistory,
                subtitle:
                    '${receipt.number} · ${s.officeRevision(review.revision)}',
                body: ReceiptActionTimeline(
                  review: review,
                  events: history,
                  actionLabel: _action,
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _reviewContent(
    BuildContext context,
    WorkerStrings s,
    WorkerReview review,
    ReviewJson? issue,
  ) {
    final text = Theme.of(context).textTheme;
    final receipt = _receipt!;
    final issueId = _selectedIssue;
    final question = issueId == null ? null : review.question(issueId);
    final approval = review.history
        .where((event) => event['action'] == 'approved')
        .lastOrNull;
    final history =
        (issueId == null ? review.history : review.changesFor(issueId)).reversed
            .toList();
    final recent = history
        .where((e) => e['action'] != 'viewed')
        .take(2)
        .toList();
    final shown = _fullHistory
        ? history
        : recent.isEmpty
        ? history.take(2)
        : recent;
    final status = issue?['status'] ?? review.status;
    final requested = officeEvidenceRequests(review, receipt, issue);
    final returned = status == 'returned';
    final lastReply = !returned
        ? history.where((event) => event['action'] == 'replied').firstOrNull
        : null;
    final isDelivery = review.customerDelivery;
    final rowLabels = {
      for (final (index, line) in receipt.lines.indexed)
        if (line['id'] case final String id)
          id: s.deliveryRowOf(index + 1, receipt.lines.length),
    };
    final scopedRow = issue?['receiptLineId'];
    Widget detailsLink(IconData icon, String title, Widget body) {
      if (isDelivery) {
        return OfficeDetailLink(icon: icon, title: title, body: body);
      }
      return ExpansionTile(
        dense: true,
        leading: WorkflowIcon(icon),
        title: Text(title),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        children: [body],
      );
    }

    Widget historyEntry(ReviewJson event) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          WorkflowIcon(
            switch (event['action']) {
              'approved' ||
              'resolved' ||
              'identity_resolved' => Icons.check_circle_outline,
              'viewed' => Icons.visibility_outlined,
              'replied' => Icons.reply,
              _ => Icons.history,
            },
            tone: switch (event['action']) {
              'approved' ||
              'resolved' ||
              'identity_resolved' => WorkerTone.success,
              _ => WorkerTone.accent,
            },
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _action(s, event),
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  reviewEventMetadata(context, review, event),
                  style: text.bodySmall?.copyWith(color: JahezColors.muted),
                ),
                if (event['note'] case final String note
                    when note.isNotEmpty &&
                        (question == null || event['id'] != question['id']))
                  Text(note, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );

    if (isDelivery) {
      return _overviewContent(
        context,
        s,
        review,
        receipt,
        history,
        historyEntry,
        issue: issue,
      );
    }

    return [
      WorkflowHero(
        title: isDelivery && issue != null
            ? s.requestOfficeNeedsUpdate
            : issue == null
            ? s.workflowReceiptReview
            : issue['kind'] == 'packing'
            ? s.officePacking
            : officeIssueLabel(s, issue['kind']),
        subtitle: '${receipt.number} · ${s.officeRevision(review.revision)}',
        illustration: 'assets/brand/receiving-review.png',
        illustrationSize: const Size(58, 54),
      ),
      OfficeSyncStatus(requests: requests, reviewId: review.id),
      if (issue == null && status == 'approved')
        WorkflowNotice(
          title: s.workflowReceiptApproved,
          metadata: approval == null
              ? null
              : reviewEventMetadata(context, review, approval),
          icon: Icons.check_circle_outline,
          tone: WorkerTone.success,
          message: receipt.stockState == 'released'
              ? '${s.workflowStockReleased} · ${s.dispatchCartons(receipt.releasedCartons)}'
              : null,
        )
      else
        Wrap(
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            WorkflowBadge(reviewStatus(s, status), tone: reviewTone(status)),
            if (issue == null ? review.viewed : issue['viewedAt'] != null)
              Text(
                s.officeViewed,
                style: text.bodySmall?.copyWith(color: JahezColors.muted),
              ),
          ],
        ),
      if (_viewFailed)
        TextButton(onPressed: _load, child: Text(s.officeViewFailed)),
      if (isDelivery && lastReply != null) ...[
        const SizedBox(height: 12),
        WorkflowNotice(
          title: s.officeReplySent,
          metadata: reviewEventMetadata(context, review, lastReply),
          message: lastReply['note'] as String?,
          icon: Icons.check_circle_outline,
          tone: WorkerTone.success,
        ),
      ],
      if (question != null) ...[
        const SizedBox(height: 12),
        if (isDelivery && lastReply != null)
          WorkflowPanel(
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              title: Text(s.officeQuestion),
              shape: const Border(),
              children: [
                WorkflowNotice(
                  title: s.officeQuestion,
                  message: question['note'] as String?,
                  metadata: reviewEventMetadata(context, review, question),
                  icon: Icons.chat_bubble_outline,
                  tone: WorkerTone.accent,
                ),
              ],
            ),
          )
        else
          WorkflowNotice(
            title: s.officeQuestion,
            message: question['note'] as String?,
            metadata: reviewEventMetadata(context, review, question),
            icon: Icons.chat_bubble_outline,
            tone: WorkerTone.accent,
          ),
      ],
      if (issueId != null &&
          (requested.isNotEmpty || isDelivery && returned)) ...[
        WorkflowSection(
          isDelivery && returned
              ? s.officeWhatToSend
              : s.workflowRequestedEvidence,
        ),
        _RequestedEvidence(
          requested: requested,
          issueId: issueId,
          showCount: isDelivery && returned,
          row: scopedRow is String ? rowLabels[scopedRow] : null,
          receipt: receipt,
          photos: widget.photos,
          manifest: _evidence,
          showPreviews: !isDelivery,
        ),
      ],
      if (widget.photos case final photos?)
        FutureBuilder(
          future: _evidence,
          builder: (context, snapshot) {
            final manifest = snapshot.data;
            if (manifest == null) return const SizedBox.shrink();
            final requestedIds = {
              for (final request in requested)
                for (final entry in manifest.entriesFor(
                  request.kind.purpose,
                  request.receiptLineId,
                ))
                  entry.uploadId,
            };
            if (isDelivery) {
              if (manifest.entries.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: WorkflowPanel(
                  padding: EdgeInsets.zero,
                  child: OfficeDetailLink(
                    icon: Icons.photo_library_outlined,
                    title: s.receiptPhotos,
                    body: RemoteEvidenceWrap(
                      controller: photos,
                      manifest: manifest,
                      receiptLineIds: rowLabels.keys.toSet(),
                      includeReceiptEvidence: true,
                      entryScopeLabels: rowLabels,
                      showHeading: false,
                    ),
                  ),
                ),
              );
            }
            if (manifest.entries.every(
              (entry) => requestedIds.contains(entry.uploadId),
            )) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: WorkflowPanel(
                padding: EdgeInsets.zero,
                child: ExpansionTile(
                  title: Text(s.officeOtherPhotos),
                  shape: const Border(),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    RemoteEvidenceWrap(
                      controller: photos,
                      manifest: manifest,
                      receiptLineIds: rowLabels.keys.toSet(),
                      includeReceiptEvidence: true,
                      excludeUploadIds: requestedIds,
                      entryScopeLabels: rowLabels,
                      showHeading: false,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      WorkflowSection(isDelivery ? s.officeLatestGoods : s.workflowComparison),
      OfficeComparison(
        review: review,
        issue: issue,
        lines: review.latestLines,
        compact: true,
      ),
      if (issue == null && review.issues.isNotEmpty) ...[
        WorkflowSection(s.workflowIssues),
        WorkflowPanel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, row) in review.issues.indexed) ...[
                if (index > 0)
                  const Divider(height: 1, color: JahezColors.border),
                ListTile(
                  dense: true,
                  onTap: () => _selectIssue(row['id'] as String),
                  leading: WorkflowIcon(
                    Icons.fact_check_outlined,
                    tone: reviewTone(row['status']),
                  ),
                  title: Text(
                    officeIssueLabel(s, row['kind']),
                    style: text.titleSmall,
                  ),
                  subtitle: Text(
                    [
                      reviewStatus(s, row['status']),
                      if (row['expected'] != null && row['actual'] != null)
                        '${row['expected']} → ${row['actual']}',
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                ),
              ],
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      WorkflowPanel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            detailsLink(
              Icons.straighten,
              s.officeOtherFields,
              OfficeComparison(
                review: review,
                issue: issue,
                lines: review.latestLines,
                otherOnly: true,
              ),
            ),
            for (final (index, revision) in review.revisions.reversed.indexed)
              if (index != 0) ...[
                const Divider(height: 1, color: JahezColors.border),
                detailsLink(
                  Icons.history,
                  index == review.revisions.length - 1
                      ? s.officeOriginal
                      : s.officeRevision(revision['revision'] as int),
                  OfficeComparison(
                    review: review,
                    issue: issue,
                    lines: reviewRows(revision['lines']),
                  ),
                ),
              ],
            if (isDelivery && history.isNotEmpty) ...[
              const Divider(height: 1, color: JahezColors.border),
              OfficeDetailLink(
                icon: Icons.history,
                title: s.officeHistory,
                body: Column(
                  children: [for (final event in history) historyEntry(event)],
                ),
              ),
            ],
          ],
        ),
      ),
      if (!isDelivery) ...[
        WorkflowSection(
          s.officeHistory,
          trailing: history.length <= shown.length && !_fullHistory
              ? null
              : TextButton(
                  onPressed: () => setState(() => _fullHistory = !_fullHistory),
                  child: Text(
                    _fullHistory
                        ? s.workflowRecentHistory
                        : s.workflowFullHistory,
                  ),
                ),
        ),
        for (final event in shown) historyEntry(event),
      ],
    ];
  }
}

String _action(WorkerStrings s, ReviewJson event) => switch (event['action']) {
  'opened' || 'created' || 'submitted' => s.officeSubmitted,
  'viewed' =>
    event['issueId'] == null ? s.officeOpenedReview : s.officeOpenedIssue,
  'returned' => s.officeReturnedAction,
  'replied' => s.officeReplied,
  'resolved' => s.officeResolvedAction,
  'identity_resolved' => s.officeIdentityResolved,
  'reassigned' => s.officeReassigned,
  'approved' => s.officeApprovedAction,
  _ => s.officeUpdate,
};

class _RequestedEvidence extends StatelessWidget {
  const _RequestedEvidence({
    required this.requested,
    required this.issueId,
    required this.showCount,
    required this.row,
    required this.receipt,
    required this.photos,
    required this.manifest,
    required this.showPreviews,
    this.compact = false,
  });

  final List<ReceiptEvidenceRequest> requested;
  final String issueId;
  final bool showCount;
  final String? row;
  final ReceiptAcknowledgment receipt;
  final ReceiptPhotoController? photos;
  final Future<ReceiptEvidenceManifest?>? manifest;
  final bool showPreviews;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    Widget panel(ReceiptEvidenceManifest? remote, List<ReceiptPhoto> local) {
      return WorkflowPanel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            if (showCount)
              ListTile(
                dense: compact,
                contentPadding: compact
                    ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4)
                    : null,
                leading: const WorkflowIcon(Icons.numbers),
                title: Text(
                  s.officeConfirmCount,
                  style: compact
                      ? Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        )
                      : null,
                ),
                subtitle: row == null ? null : Text(row!),
              ),
            for (final (index, request) in requested.indexed) ...[
              if (showCount || index > 0) const Divider(height: 1),
              Builder(
                builder: (context) {
                  final matching = local.where(
                    (photo) => matchesOfficeEvidence(photo, receipt, request),
                  );
                  final uploaded =
                      matching.any((photo) => photo.fileId != null) ||
                      (remote?.fulfilled(issueId, request.kind.purpose) ??
                          false);
                  final queued = matching.any(
                    (photo) => photo.failureStatus == null,
                  );
                  final confirmed =
                      remote?.entriesFor(
                        request.kind.purpose,
                        request.receiptLineId,
                      ) ??
                      const [];
                  return Column(
                    children: [
                      ListTile(
                        dense: compact,
                        contentPadding: compact
                            ? const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              )
                            : null,
                        leading: WorkflowIcon(
                          uploaded
                              ? Icons.check_circle_outline
                              : Icons.image_outlined,
                          tone: uploaded
                              ? WorkerTone.success
                              : WorkerTone.accent,
                        ),
                        title: Text(
                          officeEvidenceName(s, request),
                          style: compact
                              ? Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700)
                              : null,
                        ),
                        subtitle: Text(
                          officeEvidenceScope(s, receipt, request),
                        ),
                        trailing: WorkflowBadge(
                          uploaded
                              ? s.officePhotoSent
                              : queued
                              ? s.officePhotoQueued
                              : matching.isEmpty
                              ? s.officePhotoMissing
                              : s.officePhotoFailed,
                          tone: uploaded
                              ? WorkerTone.success
                              : WorkerTone.attention,
                        ),
                      ),
                      if (showPreviews &&
                          confirmed.isNotEmpty &&
                          photos != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: RemoteEvidenceWrap(
                            controller: photos!,
                            manifest: remote,
                            receiptLineIds: request.receiptLineId == null
                                ? null
                                : {request.receiptLineId!},
                            onlyUploadIds: {
                              for (final entry in confirmed) entry.uploadId,
                            },
                            showHeading: false,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ],
        ),
      );
    }

    final controller = photos;
    if (controller == null) return panel(null, const []);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.list(),
        builder: (context, local) => FutureBuilder(
          future: manifest,
          builder: (context, remote) =>
              panel(remote.data, local.data ?? const []),
        ),
      ),
    );
  }
}

class OfficeComparison extends StatelessWidget {
  const OfficeComparison({
    super.key,
    required this.review,
    required this.issue,
    required this.lines,
    this.compact = false,
    this.otherOnly = false,
  });
  final WorkerReview review;
  final ReviewJson? issue;
  final List<ReviewJson> lines;
  final bool compact;
  final bool otherOnly;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final packs = review.relevantLines(lines, issue);
    if (review.customerDelivery) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          for (final pack in packs)
            WorkflowPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (pack['modelNo'] case final String model)
                    Text(
                      model,
                      style: text.bodySmall?.copyWith(color: JahezColors.muted),
                    ),
                  Text(
                    (pack['observedName'] ?? s.workflowItemPhoto).toString(),
                    style: text.titleMedium,
                  ),
                  const Divider(height: 1),
                  for (final (label, value)
                      in otherOnly
                          ? [
                              (s.officePieces, pack['totalUnits']),
                              (s.officePiecesPerCarton, pack['unitsPerCarton']),
                              (s.officeLength, pack['lengthCm']),
                              (s.officeWidth, pack['widthCm']),
                              (s.officeHeight, pack['heightCm']),
                              (s.officeWeight, pack['weightKg']),
                              (
                                s.officeCondition,
                                reviewValue(s, pack['condition'], 'condition'),
                              ),
                              (s.officeLineNote, pack['observation']),
                            ]
                          : [
                              (s.deliveryCartonsCounted, pack['cartons']),
                              (
                                s.officeCarrierLabel,
                                (pack['deliveryGoods']
                                    as Map?)?['declaredCartons'],
                              ),
                              (
                                s.officeVolume,
                                pack['cbm'] == null
                                    ? null
                                    : '${pack['cbm']} CBM',
                              ),
                            ])
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(child: Text(label)),
                        Flexible(
                          child: Text(
                            value?.toString() ?? s.deliveryBasisUnknown,
                            style: text.titleSmall,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, pack) in packs.indexed) ...[
          if (packs.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(s.officePack(index + 1), style: text.titleMedium),
            ),
          if (!otherOnly)
            if (review.productFor(pack) case final product?)
              ReviewProductRow(product: product),
          _PackingTable(
            actual: pack,
            compact: compact,
            otherOnly: otherOnly,
            expected: review.expected
                .where((line) => line['orderLineId'] == pack['orderLineId'])
                .firstOrNull,
          ),
          if (!otherOnly && pack['unitsPerCarton'] == null)
            Text(s.officeInferredPacking, style: text.bodySmall),
          if (!otherOnly &&
              pack['totalUnitsObserved'] == false &&
              pack['totalUnits'] != null)
            Text(s.officeInferred, style: text.bodySmall),
        ],
      ],
    );
  }
}

class ReviewProductRow extends StatelessWidget {
  const ReviewProductRow({super.key, required this.product});

  final ReviewProduct product;

  @override
  Widget build(BuildContext context) {
    final name = product.nameFor(Localizations.localeOf(context).languageCode);
    final reference = product.photoUrl;
    if (name == null && reference == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        spacing: 8,
        children: [
          if (reference != null)
            ProductThumbnail(
              reference: reference,
              size: 40,
              fallback: const WorkflowIcon(Icons.inventory_2_outlined),
            ),
          if (name != null)
            Expanded(
              child: Text(name, style: Theme.of(context).textTheme.titleSmall),
            ),
        ],
      ),
    );
  }
}

class _PackingTable extends StatelessWidget {
  const _PackingTable({
    required this.actual,
    required this.expected,
    required this.compact,
    required this.otherOnly,
  });
  final ReviewJson actual;
  final ReviewJson? expected;
  final bool compact;
  final bool otherOnly;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    Widget cell(
      String label, {
      bool start = false,
      bool bold = false,
      Color? background,
    }) => ColoredBox(
      color: background ?? Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
        child: Text(
          label,
          textAlign: start ? TextAlign.start : TextAlign.end,
          style: (bold ? text.labelMedium : text.bodyMedium)?.copyWith(
            fontWeight: bold ? FontWeight.w700 : null,
          ),
        ),
      ),
    );
    const rule = BoxDecoration(
      border: Border(bottom: BorderSide(color: JahezColors.border)),
    );
    Widget table(Iterable<String> fields, {bool headings = true}) => Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: const {
        0: FlexColumnWidth(1.65),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
      },
      children: [
        if (headings)
          TableRow(
            decoration: const BoxDecoration(color: Color(0xfff8f5fc)),
            children: [
              cell(s.workflowQuantity, start: true, bold: true),
              cell(s.officeOrdered, bold: true),
              cell(s.officeObserved, bold: true),
            ],
          ),
        for (final field in fields)
          TableRow(
            decoration: rule,
            children: [
              cell(reviewField(s, field), start: true),
              cell(reviewValue(s, expected?[field], field)),
              cell(
                reviewValue(s, actual[field], field),
                bold: true,
                background:
                    expected?[field] != null &&
                        actual[field] != null &&
                        expected?[field] != actual[field]
                    ? WorkerTone.attention.background
                    : null,
              ),
            ],
          ),
      ],
    );
    if (otherOnly) return table(reviewFields.skip(3), headings: false);
    return WorkflowPanel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          table(reviewFields.take(3)),
          if (!compact)
            ExpansionTile(
              title: Text(s.officeOtherFields),
              children: [table(reviewFields.skip(3), headings: false)],
            ),
        ],
      ),
    );
  }
}
