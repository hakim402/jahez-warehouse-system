import 'package:flutter/material.dart';
import '../../../api/receipt_sync.dart';
import '../../../api/worker_review.dart';
import '../../../app/worker_theme.dart';
import '../../../offline/customer_delivery.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../../shared/widgets/worker_photo_preview.dart';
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
    appBar: AppBar(
      centerTitle: true,
      title: Text(WorkerStrings.of(context).deliveryStatusTitle),
    ),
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
                            if (failed) ...[
                              const SizedBox(height: 8),
                              WorkflowBadge(
                                strings.deliverySyncFailed,
                                tone: WorkerTone.attention,
                              ),
                            ],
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
                        'assets/brand/sync-cloud.png',
                        width: 60,
                        height: 60,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                WorkflowPanel(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              draft.customer.trim().isNotEmpty
                                  ? draft.customer
                                  : receipt.order.supplier.trim().isNotEmpty
                                  ? receipt.order.supplier
                                  : strings.deliveryRouteCustomer,
                              style: const TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (draft.data['shippingMark']
                                case final String mark
                                when mark.trim().isNotEmpty)
                              Text(strings.deliveryShippingMarkValue(mark)),
                            const SizedBox(height: 4),
                            Text(
                              '${strings.deliveryProductItems(draft.lines.length)} · ${strings.dispatchCartons(draft.cartons)}',
                            ),
                            const SizedBox(height: 6),
                            Text(
                              [
                                if (DateTime.tryParse(
                                      draft.data['receivedAt']?.toString() ??
                                          '',
                                    )
                                    case final DateTime at)
                                  _at(context, at),
                                receipt.reference,
                              ].join(' · '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Image.asset(
                        'assets/brand/delivery-status-carton.png',
                        width: 64,
                        height: 64,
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
                        subtitle: strings.deliveryStatusSafe,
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
                            ? strings.simpleSendOffice
                            : strings.deliveryTimelineSubmitted,
                        badge: queued
                            ? failed
                                  ? strings.deliverySyncFailed
                                  : strings.deliveryStatusWaiting
                            : null,
                        tone: queued ? WorkerTone.attention : null,
                        last: false,
                      ),
                      _step(
                        context,
                        state: queued
                            ? _StepState.todo
                            : released
                            ? _StepState.done
                            : _StepState.current,
                        label: released
                            ? strings.deliveryTimelineReleased
                            : strings.deliveryTimelineReview,
                        subtitle: queued
                            ? strings.deliveryStatusAfterSending
                            : null,
                        badge: queued || released
                            ? null
                            : strings.deliveryHeldLabel,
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
                      if (snapshot.hasError) {
                        return WorkflowPanel(
                          child: Text(strings.photoUnavailable),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(
                          child: CircularProgressIndicator.adaptive(),
                        );
                      }
                      final items = snapshot.data!;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              children: [
                                Text(
                                  strings.deliveryStatusPhotos,
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(strings.deliverySavedCount(items.length)),
                              ],
                            ),
                          ),
                          if (items.isNotEmpty)
                            WorkflowPanel(
                              child: Column(
                                children: [
                                  for (
                                    var index = 0;
                                    index < items.length;
                                    index++
                                  ) ...[
                                    if (index > 0) const Divider(height: 24),
                                    Builder(
                                      builder: (context) {
                                        final photo = items[index];
                                        final status = WorkflowBadge(
                                          photo.fileId != null
                                              ? strings.photoUploaded
                                              : photo.failureStatus != null
                                              ? strings.deliverySyncFailed
                                              : strings.deliveryStatusWaiting,
                                          tone: photo.fileId != null
                                              ? WorkerTone.success
                                              : WorkerTone.attention,
                                        );
                                        final largeText =
                                            MediaQuery.textScalerOf(
                                              context,
                                            ).scale(14) >
                                            19;
                                        return Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            SizedBox(
                                              width: 52,
                                              height: 52,
                                              child: WorkerPhotoPreview(
                                                key: ValueKey((
                                                  photo.id,
                                                  photo.fileId,
                                                )),
                                                compact: true,
                                                loadPhoto: () =>
                                                    photos!.preview(photo),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    photoKindLabel(
                                                      strings,
                                                      photo.kind,
                                                    ),
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                  Text(
                                                    _rowLabel(
                                                      strings,
                                                      draft,
                                                      photo.orderLineId,
                                                    ),
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.bodySmall,
                                                  ),
                                                  if (largeText) ...[
                                                    const SizedBox(height: 6),
                                                    status,
                                                  ],
                                                  if (photo.fileId == null &&
                                                      photo.failureStatus !=
                                                          null &&
                                                      photo.retryable)
                                                    TextButton(
                                                      onPressed: () => photos!
                                                          .retryPhoto(photo.id),
                                                      child: Text(
                                                        strings
                                                            .deliveryRetryPhoto,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            if (!largeText) ...[
                                              const SizedBox(width: 8),
                                              status,
                                            ],
                                          ],
                                        );
                                      },
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (items.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                strings.deliveryStatusTapPhoto,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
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
                Text(
                  strings.deliveryStatusPhotoUploadHelp,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (queued && failed && receipt.retryable)
                  TextButton(
                    onPressed: sync.busy ? null : sync.kick,
                    child: Text(strings.deliverySyncWhenOnline),
                  ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(strings.deliveryDone),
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
        : strings.simpleProduct(index + 1);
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
  String? subtitle,
  WorkerTone? tone,
}) {
  final muted = state == _StepState.todo;
  final color =
      state == _StepState.failed ||
          (state == _StepState.current && tone == WorkerTone.attention)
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
                ? Icon(
                    state == _StepState.failed
                        ? Icons.priority_high
                        : Icons.check,
                    size: 16,
                    color: Colors.white,
                  )
                : state == _StepState.current
                ? Icon(Icons.schedule, size: 18, color: color)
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
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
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
