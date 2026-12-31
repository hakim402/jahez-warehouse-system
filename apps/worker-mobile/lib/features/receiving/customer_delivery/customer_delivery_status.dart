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
                WorkflowPanel(
                  color: JahezColors.lavender,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              queued
                                  ? strings.deliveryStatusSaved
                                  : released
                                  ? strings.deliveryTimelineReleased
                                  : strings.deliveryTimelineSubmitted,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 10),
                            WorkflowBadge(
                              queued
                                  ? failed
                                        ? strings.deliverySyncFailed
                                        : strings.deliveryStatusWaiting
                                  : released
                                  ? strings.deliveryApprovedLabel
                                  : strings.deliveryHeldLabel,
                              tone: !released || failed
                                  ? WorkerTone.attention
                                  : WorkerTone.success,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              queued
                                  ? strings.deliveryStatusSendHelp
                                  : released
                                  ? strings.deliveryTimelineReleased
                                  : strings.deliveryHeldNote,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Image.asset(
                        'assets/brand/delivery-status-carton.png',
                        width: 86,
                        height: 86,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                WorkflowPanel(
                  child: Row(
                    children: [
                      const WorkflowIcon(Icons.local_shipping_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              draft.customer.trim().isEmpty
                                  ? strings.deliveryRouteCustomer
                                  : draft.customer,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${strings.dispatchCartons(draft.cartons)} · ${strings.deliveryProductItems(draft.lines.length)}',
                            ),
                            Text(
                              receipt.reference,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                WorkflowPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.deliveryStatusProgress,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 14),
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
                        label: queued
                            ? strings.deliveryStatusWaiting
                            : strings.deliveryTimelineSubmitted,
                        badge: queued && failed
                            ? strings.deliverySyncFailed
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
                if (photos != null) ...[
                  const SizedBox(height: 12),
                  FutureBuilder(
                    future: photos!.list(operationId: receipt.operationId),
                    builder: (context, snapshot) {
                      final items = snapshot.data ?? const [];
                      return WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              initiallyExpanded:
                                  showUploads ||
                                  items.any(
                                    (photo) => photo.failureStatus != null,
                                  ),
                              leading: const WorkflowIcon(
                                Icons.photo_library_outlined,
                              ),
                              title: Text(
                                strings.deliveryStatusPhotos,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                queued
                                    ? strings.deliveryStatusPhotosHelp
                                    : strings.deliveryStatusPhotosHelp,
                              ),
                              trailing: WorkflowBadge(
                                items.every((photo) => photo.fileId != null)
                                    ? strings.deliverySynced
                                    : strings.deliveryStatusPhotosWaiting(
                                        items
                                            .where(
                                              (photo) => photo.fileId == null,
                                            )
                                            .length,
                                      ),
                                tone: items.any((photo) => photo.fileId == null)
                                    ? WorkerTone.attention
                                    : WorkerTone.success,
                              ),
                              children: [
                                for (final photo in items)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      children: [
                                        WorkflowIcon(
                                          Icons.photo_library_outlined,
                                        ),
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
                                        else if (photo.failureStatus !=
                                            null) ...[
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
              ],
            ),
          ),
          WorkflowFooter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (queued) ...[
                  Text(
                    strings.deliveryStatusKeepWorking,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                ],
                if (queued && failed && receipt.retryable)
                  TextButton(
                    onPressed: sync.busy ? null : sync.kick,
                    child: Text(strings.deliverySyncWhenOnline),
                  ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(strings.deliveryStatusBack),
                ),
              ],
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
              height: 16,
              color: muted ? JahezColors.deep.withValues(alpha: 0.2) : color,
            ),
        ],
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Padding(
          padding: EdgeInsets.only(bottom: last ? 0 : 12),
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
