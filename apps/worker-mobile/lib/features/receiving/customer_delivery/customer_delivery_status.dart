import 'package:flutter/material.dart';
import '../../../api/receipt_sync.dart';
import '../../../app/worker_theme.dart';
import '../../../offline/customer_delivery.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receiving_receipt.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../shared/widgets/worker_workflow.dart';
import '../../photos/receipt_photo_controller.dart';
import '../../photos/receipt_photo_evidence.dart';

class CustomerDeliveryStatus extends StatelessWidget {
  const CustomerDeliveryStatus({
    super.key,
    required this.initial,
    required this.sync,
    this.photos,
    this.onOffice,
    this.showUploads = false,
  });
  final LocalReceipt initial;
  final ReceiptSyncController sync;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOffice;
  final bool showUploads;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workerWorkflowBackground,
    appBar: AppBar(),
    body: ListenableBuilder(
      listenable: Listenable.merge([sync, photos]),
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
    final ack = current ?? receipt.acknowledgment;
    final released = ack?.stockState == 'released';
    final queued = ack == null;
    final draft = CustomerDelivery(receipt.payload);
    final title = released
        ? 'Receipt review'
        : queued
        ? 'Saved on this device'
        : 'Receipt submitted';
    final headline = released
        ? 'Receipt approved'
        : queued
        ? (receipt.failureStatus != null ? 'Sync failed' : 'Waiting for sync')
        : 'Received · awaiting office approval';
    final detail = released
        ? 'Office released the accepted cartons to customer stock.'
        : queued
        ? 'The delivery and photos are queued on this device.'
        : 'Office has your delivery. These cartons are on hold.';
    return SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: workerWorkflowPadding,
              children: [
                WorkflowHeading(
                  showUploads ? 'Sync & uploads' : title,
                  subtitle: queued ? receipt.order.supplier : ack.number,
                ),
                WorkflowPanel(
                  color: released
                      ? WorkerTone.success.background
                      : WorkerTone.attention.background,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WorkflowIcon(
                        released
                            ? Icons.check_circle_outline
                            : queued
                            ? Icons.cloud_off
                            : Icons.schedule,
                        tone: released
                            ? WorkerTone.success
                            : WorkerTone.attention,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              headline,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(detail),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!showUploads) ...[
                  const WorkflowSection('Submitted quantities'),
                  WorkflowPanel(
                    child: Row(
                      children: [
                        for (final pair in [
                          (draft.cartons.toString(), 'Counted cartons'),
                          (
                            deliveryNumber(draft.cbm),
                            draft.incomplete
                                ? 'Known CBM subtotal'
                                : 'Total CBM',
                          ),
                          (draft.lines.length.toString(), 'Products'),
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
                  const SizedBox(height: 8),
                  WorkflowPanel(
                    child: Column(
                      children: [
                        ListTile(
                          title: const Text('Stock status'),
                          trailing: Text(
                            released
                                ? 'Released'
                                : queued
                                ? 'Waiting for sync'
                                : 'On hold',
                          ),
                        ),
                        ListTile(
                          title: const Text('Available for dispatch'),
                          trailing: Text(
                            released
                                ? '${ack!.releasedCartons} cartons'
                                : queued
                                ? 'Waiting for sync'
                                : '0 cartons',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (showUploads && photos != null) ...[
                  const WorkflowSection('Photos'),
                  FutureBuilder(
                    future: photos!.list(operationId: receipt.operationId),
                    builder: (context, snapshot) => Column(
                      children: [
                        for (final photo in snapshot.data ?? [])
                          WorkflowPanel(
                            child: ListTile(
                              title: Text(
                                photoKindLabel(
                                  WorkerStrings.of(context),
                                  photo.kind,
                                ),
                              ),
                              subtitle: Text(
                                photo.orderLineId == null
                                    ? 'Whole delivery'
                                    : draft.lines
                                              .where(
                                                (r) =>
                                                    r['receiptLineId'] ==
                                                    photo.orderLineId,
                                              )
                                              .firstOrNull?['description']
                                              ?.toString() ??
                                          'Product evidence',
                              ),
                              trailing: photo.fileId != null
                                  ? const WorkflowBadge(
                                      'Synced',
                                      tone: WorkerTone.success,
                                    )
                                  : photo.failureStatus != null
                                  ? TextButton(
                                      onPressed: photo.retryable
                                          ? () => photos!.retryPhoto(photo.id)
                                          : null,
                                      child: const Text('Retry this photo'),
                                    )
                                  : const WorkflowBadge(
                                      'Queued',
                                      tone: WorkerTone.attention,
                                    ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (!queued && !showUploads) ...[
                  const WorkflowSection('Action history'),
                  WorkflowPanel(
                    child: Column(
                      children: [
                        if (released)
                          const ListTile(
                            leading: Icon(Icons.check_circle_outline),
                            title: Text('Receipt approved'),
                          ),
                        const ListTile(
                          leading: Icon(Icons.receipt_long_outlined),
                          title: Text('Receipt submitted'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showUploads && queued)
                  FilledButton(
                    onPressed: receipt.retryable && !sync.busy
                        ? sync.kick
                        : null,
                    child: const Text('Sync when online'),
                  ),
                if (!showUploads)
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => CustomerDeliveryStatus(
                          initial: receipt,
                          sync: sync,
                          photos: photos,
                          showUploads: true,
                          onOffice: onOffice,
                        ),
                      ),
                    ),
                    child: const Text('View sync & uploads'),
                  ),
                if (!queued && onOffice != null && !showUploads)
                  OutlinedButton(
                    onPressed: onOffice,
                    child: const Text('View Office requests'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
