import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/delivery_note_status.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';

class DeliveryNoteReview extends StatefulWidget {
  const DeliveryNoteReview({
    super.key,
    required this.noteReference,
    required this.loadStatus,
    required this.backLabel,
    required this.onRetake,
    required this.onOpenOrder,
  });

  final String noteReference;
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
    final (title, description, icon, color) = switch (stage) {
      DeliveryNoteStage.queued || DeliveryNoteStage.processing => (
        strings.deliveryNoteExtracting,
        null,
        Icons.hourglass_top,
        JahezColors.deep,
      ),
      DeliveryNoteStage.waitingForReview => (
        strings.deliveryNoteUnderReview,
        strings.deliveryNoteReviewHelp,
        Icons.schedule,
        JahezColors.deep,
      ),
      DeliveryNoteStage.failed => (
        strings.deliveryNoteExtractionFailed,
        null,
        Icons.error_outline,
        theme.colorScheme.error,
      ),
      DeliveryNoteStage.retakeRequested => (
        strings.deliveryNoteRetakeRequested,
        strings.deliveryNoteRetakeHelp,
        Icons.document_scanner_outlined,
        theme.colorScheme.error,
      ),
      DeliveryNoteStage.orderReady => (
        strings.deliveryNoteOrderReady,
        strings.deliveryNoteReadyHelp,
        Icons.check_circle_outline,
        Colors.green.shade800,
      ),
      DeliveryNoteStage.received => (
        strings.deliveryNoteReceived,
        null,
        Icons.check_circle_outline,
        Colors.green.shade800,
      ),
      DeliveryNoteStage.cancelled => (
        strings.deliveryNoteCancelled,
        null,
        Icons.cancel_outlined,
        JahezColors.muted,
      ),
      DeliveryNoteStage.uploaded || null => (
        strings.deliveryNoteUploaded,
        null,
        Icons.cloud_done_outlined,
        JahezColors.deep,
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
      DeliveryNoteStage.orderReady => FilledButton(
        onPressed: busy || order == null ? null : () => _openOrder(order.id),
        child: Text(strings.deliveryNoteOpenOrder),
      ),
      _ => OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.backLabel),
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: color.withValues(alpha: .09),
                  child: Icon(icon, color: color),
                ),
                title: Text(title, style: theme.textTheme.titleLarge),
                subtitle: description == null ? null : Text(description),
              ),
              const SizedBox(height: 12),
              Card(
                color: JahezColors.lavender,
                child: ListTile(
                  leading: Icon(
                    order == null
                        ? Icons.description_outlined
                        : Icons.inventory_2_outlined,
                  ),
                  title: Text(
                    order?.number ??
                        strings.deliveryNoteReference(widget.noteReference),
                    textDirection: order == null ? null : TextDirection.ltr,
                    textAlign: TextAlign.start,
                  ),
                  subtitle:
                      order == null &&
                          stage != null &&
                          stage != DeliveryNoteStage.uploaded
                      ? Text(strings.deliveryNoteUploaded)
                      : null,
                ),
              ),
              if (_acting || (stage == null && !_refreshFailed))
                const LinearProgressIndicator(),
              if (_refreshFailed || _orderUnavailable)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _orderUnavailable
                        ? strings.deliveryNoteOrderUnavailable
                        : strings.deliveryNoteStatusUnavailable,
                  ),
                  trailing: _refreshFailed
                      ? TextButton(
                          onPressed: busy ? null : _refresh,
                          child: Text(strings.retry),
                        )
                      : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        action,
      ],
    );
  }
}
