import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/delivery_note_status.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../../shared/widgets/worker_photo_preview.dart';
import 'delivery_note_progress.dart';

class DeliveryNoteReview extends StatefulWidget {
  const DeliveryNoteReview({
    super.key,
    required this.noteReference,
    required this.loadStatus,
    required this.backLabel,
    required this.onRetake,
    required this.onOpenOrder,
    this.capturedAt,
    this.loadPhoto,
    this.warehouseName,
  });

  final String noteReference;
  final DateTime? capturedAt;
  final Future<Uint8List?> Function()? loadPhoto;
  final String? warehouseName;
  final String backLabel;
  final Future<DeliveryNoteStatus?> Function({required bool extract})
  loadStatus;
  final VoidCallback onRetake;
  final Future<bool> Function(String orderId) onOpenOrder;

  @override
  State<DeliveryNoteReview> createState() => _DeliveryNoteReviewState();
}

class _DeliveryNoteReviewState extends State<DeliveryNoteReview> {
  DeliveryNoteStatus? _status;
  late final Timer _timer;
  bool _refreshing = false;
  bool _acting = false;
  bool _refreshFailed = false;
  bool _orderUnavailable = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (ModalRoute.of(context)?.isCurrent != false &&
          _status?.stage != DeliveryNoteStage.received &&
          _status?.stage != DeliveryNoteStage.cancelled) {
        unawaited(_refresh());
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool extract = false}) async {
    if (_refreshing || _acting) return;
    setState(() => _refreshing = true);
    try {
      final status = await widget.loadStatus(extract: extract);
      if (!mounted || status == null) return;
      setState(() {
        _status = status;
        _refreshFailed = false;
        if (status.order == null) _orderUnavailable = false;
      });
    } catch (_) {
      if (mounted) setState(() => _refreshFailed = true);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _openOrder(String expectedId) async {
    if (_acting || _refreshing) return;
    setState(() {
      _acting = true;
      _orderUnavailable = false;
    });
    try {
      final latest = await widget.loadStatus(extract: false);
      if (!mounted || latest == null) return;
      setState(() {
        _status = latest;
        _refreshFailed = false;
      });
      final opened =
          latest.order?.id == expectedId &&
          await widget.onOpenOrder(expectedId);
      if (mounted && !opened) setState(() => _orderUnavailable = true);
    } catch (_) {
      if (mounted) setState(() => _orderUnavailable = true);
    } finally {
      if (mounted) {
        setState(() => _acting = false);
        unawaited(_refresh());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final stage = _status?.stage;
    final order = _status?.order;
    final busy = _acting || _refreshing;
    final (title, description, icon, tone) = switch (stage) {
      DeliveryNoteStage.queued || DeliveryNoteStage.processing => (
        strings.deliveryNoteExtracting,
        null,
        Icons.hourglass_top,
        WorkerTone.accent,
      ),
      DeliveryNoteStage.waitingForReview => (
        strings.deliveryNoteUnderReview,
        strings.deliveryNoteReviewHelp,
        Icons.schedule,
        WorkerTone.attention,
      ),
      DeliveryNoteStage.failed => (
        strings.deliveryNoteExtractionFailed,
        null,
        Icons.error_outline,
        WorkerTone.attention,
      ),
      DeliveryNoteStage.retakeRequested => (
        strings.deliveryNoteRetakeRequested,
        strings.deliveryNoteRetakeHelp,
        Icons.document_scanner_outlined,
        WorkerTone.attention,
      ),
      DeliveryNoteStage.orderReady => (
        strings.deliveryNoteOrderReady,
        strings.deliveryNoteReadyHelp,
        Icons.check_circle_outline,
        WorkerTone.success,
      ),
      DeliveryNoteStage.received => (
        strings.deliveryNoteReceived,
        null,
        Icons.check_circle_outline,
        WorkerTone.success,
      ),
      DeliveryNoteStage.cancelled => (
        strings.deliveryNoteCancelled,
        strings.deliveryNoteCancelledHelp,
        Icons.cancel_outlined,
        WorkerTone.neutral,
      ),
      DeliveryNoteStage.uploaded || null => (
        strings.deliveryNoteUploaded,
        null,
        Icons.cloud_done_outlined,
        WorkerTone.accent,
      ),
    };
    final action = switch (stage) {
      DeliveryNoteStage.uploaded || DeliveryNoteStage.failed => FilledButton(
        onPressed: busy ? null : () => _refresh(extract: true),
        child: Text(
          stage == DeliveryNoteStage.uploaded
              ? strings.deliveryNoteStartExtraction
              : strings.deliveryNoteRetryExtraction,
        ),
      ),
      DeliveryNoteStage.retakeRequested => FilledButton(
        onPressed: _acting ? null : widget.onRetake,
        child: Text(strings.retakePhoto),
      ),
      DeliveryNoteStage.orderReady => FilledButton.icon(
        onPressed: busy || order == null ? null : () => _openOrder(order.id),
        icon: const Icon(Icons.inventory_2_outlined),
        label: Text(strings.deliveryNoteOpenOrder),
      ),
      DeliveryNoteStage.waitingForReview ||
      DeliveryNoteStage.queued ||
      DeliveryNoteStage.processing => OutlinedButton.icon(
        onPressed: busy ? null : _refresh,
        icon: const Icon(Icons.refresh),
        label: Text(strings.activityRefresh),
      ),
      _ => FilledButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.backLabel),
      ),
    };
    final feedback = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_acting || (stage == null && !_refreshFailed))
          const LinearProgressIndicator(),
        if (_refreshFailed || _orderUnavailable)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _orderUnavailable
                        ? strings.deliveryNoteOrderUnavailable
                        : strings.deliveryNoteStatusUnavailable,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                  if (_refreshFailed)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: busy ? null : _refresh,
                        child: Text(strings.retry),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
    if (stage == null ||
        stage == DeliveryNoteStage.uploaded ||
        stage == DeliveryNoteStage.queued ||
        stage == DeliveryNoteStage.processing) {
      final reading =
          stage == DeliveryNoteStage.queued ||
          stage == DeliveryNoteStage.processing;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                WorkflowHero(
                  title: reading
                      ? strings.noteReadingTitle
                      : strings.deliveryNoteUploaded,
                  subtitle: strings.noteKeepWorking,
                  illustration: 'assets/brand/home-delivery-note.png',
                  illustrationSize: const Size(58, 58),
                ),
                const SizedBox(height: 10),
                Text(
                  [
                    strings.deliveryNoteReference(widget.noteReference),
                    ?widget.warehouseName,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (stage != null || _refreshFailed)
                  DeliveryNoteAttachment(
                    status: strings.photoUploaded,
                    uploaded: true,
                    capturedAt: widget.capturedAt,
                    loadPhoto: widget.loadPhoto,
                  ),
                const SizedBox(height: 12),
                DeliveryNoteProgress(
                  uploaded: true,
                  reading: reading,
                  action: stage == DeliveryNoteStage.uploaded
                      ? action
                      : OutlinedButton.icon(
                          onPressed: busy ? null : _refresh,
                          icon: const Icon(Icons.refresh),
                          label: Text(strings.noteCheckStatus),
                        ),
                ),
                const SizedBox(height: 12),
                WorkflowPanel(
                  color: WorkerTone.accent.background,
                  child: Row(
                    children: [
                      const WorkflowIcon(Icons.fact_check_outlined),
                      const SizedBox(width: 12),
                      Expanded(child: Text(strings.noteOfficeChecks)),
                    ],
                  ),
                ),
                feedback,
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.done),
          ),
        ],
      );
    }
    final dates = MaterialLocalizations.of(context);
    final captured = widget.capturedAt?.toLocal();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                children: [
                  WorkflowHero(
                    title: strings.deliveryNote,
                    subtitle: [
                      strings.deliveryNoteReference(widget.noteReference),
                      ?widget.warehouseName,
                    ].join(' · '),
                    illustration: 'assets/brand/home-delivery-note.png',
                    illustrationSize: const Size(76, 70),
                  ),
                  const SizedBox(height: 12),
                  WorkflowPanel(
                    color: tone.background,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 32, color: tone.foreground),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: tone.foreground,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (description != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  description,
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (order != null) ...[
                    WorkflowSection(strings.workflowLinkedOrder),
                    WorkflowPanel(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: const WorkflowIcon(
                          Icons.receipt_long_outlined,
                        ),
                        title: Text(
                          order.number,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.start,
                        ),
                        onTap: stage == DeliveryNoteStage.orderReady && !busy
                            ? () => _openOrder(order.id)
                            : null,
                        trailing: stage == DeliveryNoteStage.orderReady
                            ? const Icon(Icons.chevron_right)
                            : null,
                      ),
                    ),
                  ],
                  WorkflowSection(
                    stage == DeliveryNoteStage.retakeRequested
                        ? strings.workflowPreviousPhoto
                        : strings.workflowSubmittedPhoto,
                  ),
                  WorkflowPanel(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const WorkflowIcon(Icons.image_outlined, big: true),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.deliveryNotePhoto,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (captured != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    dates.formatMediumDate(captured),
                                    dates.formatTimeOfDay(
                                      TimeOfDay.fromDateTime(captured),
                                    ),
                                  ].join(' · '),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                              const SizedBox(height: 10),
                              WorkflowBadge(
                                strings.deliveryNoteUploaded,
                                tone: WorkerTone.success,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.loadPhoto != null) ...[
                    const SizedBox(height: 12),
                    WorkflowPanel(
                      child: SizedBox(
                        height: 240,
                        child: WorkerPhotoPreview(loadPhoto: widget.loadPhoto!),
                      ),
                    ),
                  ],
                  if (stage == DeliveryNoteStage.waitingForReview) ...[
                    const SizedBox(height: 10),
                    Text(
                      strings.deliveryNoteRefreshHelp,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (stage == DeliveryNoteStage.orderReady &&
                      !_orderUnavailable) ...[
                    const SizedBox(height: 10),
                    Text(
                      strings.deliveryNoteStartReceiving,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  feedback,
                ],
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: action,
            ),
          ],
        ),
      ),
    );
  }
}
