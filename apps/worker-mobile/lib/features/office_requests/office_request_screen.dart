import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/receipt_sync.dart';
import '../../api/worker_api.dart';
import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../photos/receipt_photo_controller.dart';
import 'office_reply_screen.dart';
import 'office_request_labels.dart';
import 'office_requests.dart';

class OfficeRequestScreen extends StatefulWidget {
  const OfficeRequestScreen({
    super.key,
    required this.requests,
    required this.notification,
    this.photos,
  });
  final OfficeRequests requests;
  final WorkerInboxItem notification;
  final ReceiptPhotoController? photos;

  @override
  State<OfficeRequestScreen> createState() => _OfficeRequestScreenState();
}

class _OfficeRequestScreenState extends State<OfficeRequestScreen> {
  WorkerReview? _review;
  ReceiptAcknowledgment? _receipt;
  String? _selectedIssue;
  bool _loading = true;
  bool _viewFailed = false;
  bool _loadFailed = false;
  bool _markedOpened = false;
  bool _viewing = false;
  bool _replyDraft = false;

  OfficeRequests get requests => widget.requests;

  @override
  void initState() {
    super.initState();
    _selectedIssue = widget.notification.issueId;
    unawaited(_load());
  }

  Future<void> _load({bool retryStale = true}) async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _viewFailed = false;
    });
    try {
      final (review, receipt) = await requests.detail(
        widget.notification.reviewId!,
      );
      if (_selectedIssue != null && review.issue(_selectedIssue) == null) {
        throw const ApiFailure(404);
      }
      final issueId = _selectedIssue;
      final draft = issueId == null
          ? null
          : await requests.drafts.read(requests.key(review.id, issueId));
      if (!mounted || !requests.active) return;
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
          _viewFailed = failed || updated.revision != review.revision;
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
    if (_viewing) return;
    setState(() {
      _selectedIssue = id;
      _replyDraft = false;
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
        ),
      ),
    );
    if (mounted && requests.active) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final dates = MaterialLocalizations.of(context);
    final review = _review;
    final selected = _selectedIssue;
    final issue = review?.issue(selected);
    final question = selected == null ? null : review?.question(selected);
    final theme = Theme.of(context);
    final canReply = issue?['status'] == 'returned' || _replyDraft;
    final status = issue?['status'] ?? review?.status;
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: s.retry,
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadFailed || review == null
            ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: Text(s.officeLoadFailed),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                children: [
                  Text(
                    officeHeading(
                      s,
                      issue?['kind'] ?? widget.notification.kind,
                    ),
                    style: theme.textTheme.headlineMedium,
                  ),
                  Text(
                    _receipt!.number,
                    style: const TextStyle(color: JahezColors.muted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      Chip(
                        label: Text(reviewStatus(s, status)),
                        backgroundColor: const Color(0xfffff1de),
                      ),
                      if ((issue == null
                          ? review.viewed
                          : issue['viewedAt'] != null))
                        Chip(
                          label: Text(s.officeViewed),
                          avatar: const Icon(Icons.done, size: 16),
                        ),
                    ],
                  ),
                  if (_viewFailed)
                    TextButton(
                      onPressed: _load,
                      child: Text(s.officeViewFailed),
                    ),
                  if (widget.notification.issueId == null &&
                      review.issues.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: Text(s.officeAll),
                          selected: selected == null,
                          onSelected: (_) => _selectIssue(null),
                        ),
                        for (final (index, row) in review.issues.indexed)
                          ChoiceChip(
                            label: Text(
                              '${index + 1}. ${officeHeading(s, row['kind'])}',
                            ),
                            selected: row['id'] == selected,
                            onSelected: (_) =>
                                _selectIssue(row['id'] as String),
                          ),
                      ],
                    ),
                  if (question != null)
                    Container(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        color: JahezColors.lavender,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.chat_bubble_outline,
                                size: 18,
                                color: JahezColors.deep,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.officeQuestion,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: JahezColors.deep,
                                  ),
                                ),
                              ),
                              Text(_time(dates, question['createdAt'])),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            question['note'] as String? ?? '',
                            style: theme.textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                  if (issue?['requiredEvidence'] case final List purposes
                      when purposes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 8),
                      child: Text(
                        '${s.officeEvidence}\n${purposes.map((purpose) => officeEvidenceLabel(s, purpose as String)).join(' · ')}',
                      ),
                    ),
                  const SizedBox(height: 12),
                  for (final (index, revision)
                      in review.revisions.reversed.indexed)
                    if (index == 0)
                      OfficeComparison(
                        review: review,
                        issue: issue,
                        lines: reviewRows(revision['lines']),
                      )
                    else
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(
                          index == review.revisions.length - 1
                              ? s.officeOriginal
                              : s.officeRevision(revision['revision'] as int),
                        ),
                        children: [
                          OfficeComparison(
                            review: review,
                            issue: issue,
                            lines: reviewRows(revision['lines']),
                          ),
                        ],
                      ),
                  const SizedBox(height: 18),
                  Text(s.officeHistory, style: theme.textTheme.titleLarge),
                  for (final event
                      in (selected == null
                          ? review.history
                          : review.changesFor(selected)))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 5),
                            child: Icon(
                              Icons.circle,
                              size: 7,
                              color: JahezColors.deep,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${event['actorId'] == review.workerId ? s.officeWorker : s.officeStaff} · ${_action(s, event)}',
                                ),
                                if (event['note'] case final String note
                                    when event['id'] != question?['id'] ||
                                        question == null)
                                  Text(
                                    note,
                                    style: const TextStyle(
                                      color: JahezColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _time(dates, event['createdAt']),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
      bottomNavigationBar:
          _loading ||
              _loadFailed ||
              !canReply ||
              review == null ||
              selected == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                child: FilledButton(
                  onPressed: () => _reply(review, selected),
                  child: Text(s.officeReply),
                ),
              ),
            ),
    );
  }
}

String _time(MaterialLocalizations dates, Object? value) {
  final local = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (local == null) return '';
  final clock = dates.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return DateUtils.isSameDay(local, DateTime.now())
      ? clock
      : '${dates.formatShortDate(local)} · $clock';
}

String _action(WorkerStrings s, ReviewJson event) => switch (event['action']) {
  'opened' || 'created' || 'submitted' => s.officeSubmitted,
  'viewed' =>
    event['issueId'] == null ? s.officeOpenedReview : s.officeOpenedIssue,
  'returned' => s.officeReturnedAction,
  'replied' => s.officeReplied,
  'resolved' => s.officeResolvedAction,
  'reassigned' => s.officeReassigned,
  'approved' => s.officeApprovedAction,
  _ => s.officeUpdate,
};

String officeEvidenceLabel(WorkerStrings s, String purpose) =>
    switch (purpose) {
      'supplier_receipt' => s.supplierReceiptPhoto,
      'supplier_invoice' => s.supplierInvoicePhoto,
      'damage_photo' => s.officeDamagePhoto,
      'piece_photo' => s.officePiecePhoto,
      _ => s.officeReceiptPhoto,
    };

class OfficeComparison extends StatelessWidget {
  const OfficeComparison({
    super.key,
    required this.review,
    required this.issue,
    required this.lines,
  });
  final WorkerReview review;
  final ReviewJson? issue;
  final List<ReviewJson> lines;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final packs = review.relevantLines(lines, issue);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, pack) in packs.indexed) ...[
          if (packs.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(s.officePack(index + 1), style: text.titleMedium),
            ),
          _PackingTable(
            actual: pack,
            expected: review.expected
                .where((line) => line['orderLineId'] == pack['orderLineId'])
                .firstOrNull,
          ),
          if (pack['unitsPerCarton'] == null)
            Text(s.officeInferredPacking, style: text.bodySmall),
          if (pack['totalUnitsObserved'] == false && pack['totalUnits'] != null)
            Text(s.officeInferred, style: text.bodySmall),
        ],
      ],
    );
  }
}

class _PackingTable extends StatelessWidget {
  const _PackingTable({required this.actual, required this.expected});
  final ReviewJson actual;
  final ReviewJson? expected;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    Widget cell(String label, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
      child: Text(
        label,
        style: TextStyle(
          fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
    );
    TableRow row(List<Widget> cells, {bool rule = true}) => TableRow(
      decoration: rule
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: JahezColors.border)),
            )
          : null,
      children: cells,
    );
    Widget table(Iterable<String> fields, {bool headings = true}) => Table(
      columnWidths: const {
        0: FlexColumnWidth(1.5),
        1: FlexColumnWidth(),
        2: FlexColumnWidth(),
      },
      children: [
        if (headings)
          row([
            cell(''),
            cell(s.officeOrdered, bold: true),
            cell(s.officeObserved, bold: true),
          ]),
        for (final field in fields)
          row([
            cell(reviewField(s, field)),
            cell(reviewValue(s, expected?[field], field)),
            cell(reviewValue(s, actual[field], field), bold: true),
          ]),
      ],
    );
    return Column(
      children: [
        table(reviewFields.take(3)),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(s.officeOtherFields),
          children: [table(reviewFields.skip(3))],
        ),
      ],
    );
  }
}
