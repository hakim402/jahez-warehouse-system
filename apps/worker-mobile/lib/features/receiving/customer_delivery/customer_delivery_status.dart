import 'package:flutter/material.dart';
import '../../../api/receipt_sync.dart';
import '../../../api/worker_review.dart';
import '../../../app/worker_theme.dart';
import '../../../offline/customer_delivery.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../office_requests/office_requests.dart';
import '../../photos/receipt_photo_controller.dart';
import '../../photos/receipt_photo_evidence.dart';

class CustomerDeliveryStatus extends StatelessWidget {
  const CustomerDeliveryStatus({
    super.key,
    required this.initial,
    required this.sync,
    this.photos,
    this.onOffice,
    this.requests,
    this.showUploads = false,
  });
  final LocalReceipt initial;
  final ReceiptSyncController sync;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOffice;
  final OfficeRequests? requests;
  final bool showUploads;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workerWorkflowBackground,
    appBar: AppBar(),
    body: ListenableBuilder(
      listenable: Listenable.merge([sync, photos, requests]),
      builder: (context, _) => FutureBuilder(
        future: sync.history(),
        builder: (context, snapshot) {
          final receipt =
              snapshot.data
                  ?.where((r) => r.operationId == initial.operationId)
                  .firstOrNull ??
              initial;
          return FutureBuilder(
            future: receipt.acknowledgment == null
                ? null
                : sync.currentReceipt(receipt.acknowledgment!),
            builder: (context, current) =>
                _body(context, receipt, current.data),
          );
        },
      ),
    ),
  );

  Widget _body(
    BuildContext context,
    LocalReceipt receipt,
    ReceiptAcknowledgment? current,
  ) {
    final strings = WorkerStrings.of(context);
    final ack = current ?? receipt.acknowledgment;
    final released = ack?.stockState == 'released';
    final queued = ack == null;
    final draft = CustomerDelivery(receipt.payload);
    final failed = receipt.failureStatus != null;
    final pending = requests == null || ack?.reviewId == null
        ? const <WorkerInboxItem>[]
        : requests!.items.values
              .where((i) => i.reviewId == ack!.reviewId && !i.opened)
              .toList();
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: workerWorkflowPadding,
              children: [
                WorkflowHeading(
                  receipt.reference,
                  subtitle: strings.deliveryRouteCustomer,
                ),
                WorkflowPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _step(
                        context,
                        state: _StepState.done,
                        label: strings.deliveryTimelineRecorded,
                        last: false,
                      ),
                      _step(
                        context,
                        state: queued
                            ? failed
                                  ? _StepState.failed
                                  : _StepState.current
                            : _StepState.done,
                        label: strings.deliveryTimelineSubmitted,
                        badge: queued
                            ? (failed
                                  ? strings.deliverySyncFailed
                                  : strings.deliveryWaitingSync)
                            : null,
                        tone: failed ? WorkerTone.attention : null,
                        last: false,
                      ),
                      _step(
                        context,
                        state: queued
                            ? _StepState.todo
                            : released
                            ? _StepState.done
                            : _StepState.current,
                        label: strings.deliveryTimelineReview,
                        badge: queued || released
                            ? null
                            : strings.deliveryHeldLabel,
                        last: false,
                      ),
                      _step(
                        context,
                        state: released ? _StepState.done : _StepState.todo,
                        label: strings.deliveryTimelineReleased,
                        last: true,
                      ),
                    ],
                  ),
                ),
                if (!queued) ...[
                  const SizedBox(height: 14),
                  WorkflowPanel(
                    child: Row(
                      children: [
                        for (final pair in [
                          (
                            draft.cartons.toString(),
                            strings.deliveryCountedCartons,
                          ),
                          (
                            deliveryNumber(draft.cbm),
                            draft.incomplete
                                ? strings.deliveryKnownSubtotal
                                : strings.deliveryTotalCbm,
                          ),
                          (
                            draft.lines.length.toString(),
                            strings.deliveryProductsLabel,
                          ),
                        ])
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  pair.$1,
                                  style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: JahezColors.deep,
                                  ),
                                ),
                                Text(pair.$2, textAlign: TextAlign.center),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (photos != null) ...[
                  WorkflowSection(strings.deliveryUploads),
                  FutureBuilder(
                    future: photos!.list(operationId: receipt.operationId),
                    builder: (context, snapshot) {
                      final items = snapshot.data ?? const [];
                      return WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  strings.deliveryUploads,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  strings.deliveryUploadsCount(items.length),
                                  style: TextStyle(
                                    color: JahezColors.deep.withValues(
                                      alpha: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            for (final photo in items)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    WorkflowIcon(Icons.photo_library_outlined),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${photoKindLabel(strings, photo.kind)} · ${_rowLabel(strings, draft, photo.orderLineId)}',
                                          ),
                                          Text(
                                            _at(context, photo.capturedAt),
                                            style: TextStyle(
                                              color: JahezColors.deep
                                                  .withValues(alpha: 0.6),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (photo.fileId != null)
                                      WorkflowBadge(
                                        strings.deliverySynced,
                                        tone: WorkerTone.success,
                                      )
                                    else if (photo.failureStatus != null) ...[
                                      WorkflowBadge(
                                        strings.deliverySyncFailed,
                                        tone: WorkerTone.attention,
                                      ),
                                      if (photo.retryable)
                                        TextButton(
                                          onPressed: () =>
                                              photos!.retryPhoto(photo.id),
                                          child: Text(
                                            strings.deliveryRetryPhoto,
                                          ),
                                        ),
                                    ] else
                                      WorkflowBadge(
                                        strings.deliveryQueued,
                                        tone: WorkerTone.attention,
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                if (pending.isNotEmpty && onOffice != null) ...[
                  const SizedBox(height: 14),
                  WorkflowPanel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      onTap: onOffice,
                      title: Text(
                        strings.deliveryOfficeRequests,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        pending.first.subject ??
                            pending.first.message ??
                            strings.deliveryOfficeRequests,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: JahezColors.lavender,
                        child: Text('${pending.length}'),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: JahezColors.deep,
                      ),
                    ),
                  ),
                ],
                if (!queued && !released) ...[
                  const SizedBox(height: 14),
                  WorkflowPanel(
                    color: JahezColors.lavender,
                    child: Row(
                      children: [
                        const WorkflowIcon(Icons.info_outline),
                        const SizedBox(width: 10),
                        Expanded(child: Text(strings.deliveryHeldNote)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (queued && receipt.retryable)
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: sync.busy ? null : sync.kick,
                  child: Text(strings.deliverySyncWhenOnline),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _rowLabel(
    WorkerStrings strings,
    CustomerDelivery draft,
    String? orderLineId,
  ) {
    if (orderLineId == null) return strings.deliveryWholeDelivery;
    final index = draft.lines.indexWhere(
      (r) => r['receiptLineId'] == orderLineId,
    );
    return index < 0
        ? strings.deliveryWholeDelivery
        : strings.deliveryRowShort(index + 1);
  }

  String _at(BuildContext context, DateTime at) {
    final local = MaterialLocalizations.of(context);
    final localAt = at.toLocal();
    return '${local.formatMediumDate(localAt)} ${local.formatTimeOfDay(TimeOfDay.fromDateTime(localAt))}';
  }
}

enum _StepState { done, current, todo, failed }

Widget _step(
  BuildContext context, {
  required _StepState state,
  required String label,
  required bool last,
  String? badge,
  WorkerTone? tone,
}) {
  final muted = state == _StepState.todo;
  final color = state == _StepState.failed
      ? WorkerTone.attention.foreground
      : state == _StepState.todo
      ? JahezColors.deep.withValues(alpha: 0.35)
      : JahezColors.deep;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Column(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: state == _StepState.done || state == _StepState.failed
                  ? color
                  : Colors.transparent,
              border: Border.all(color: color, width: 2),
            ),
            child: state == _StepState.done || state == _StepState.failed
                ? const Icon(Icons.check, size: 16, color: Colors.white)
                : state == _StepState.current
                ? Center(
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                      ),
                    ),
                  )
                : null,
          ),
          if (!last)
            Container(
              width: 2,
              height: 28,
              color: muted ? JahezColors.deep.withValues(alpha: 0.2) : color,
            ),
        ],
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: muted
                        ? JahezColors.deep.withValues(alpha: 0.5)
                        : JahezColors.ink,
                  ),
                ),
              ),
              if (badge != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: WorkflowBadge(badge, tone: tone ?? WorkerTone.accent),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}
