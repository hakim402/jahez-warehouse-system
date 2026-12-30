import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../api/receipt_sync.dart';
import '../../../../api/worker_review.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receipt_summary.dart';
import 'receipt_synced_view.dart';
import 'receipt_item_photo.dart';

String receiptStatus(WorkerStrings strings, LocalReceipt receipt) {
  if (receipt.acknowledgment?.stockState == 'held') {
    return strings.submittedOffice;
  }
  if (receipt.acknowledgment != null) return strings.localReceiptSynced;
  if (receipt.needsReview) return strings.receiptReviewBeforeSync;
  if (receipt.failureStatus != null) return strings.localReceiptFailed;
  return strings.receiptWaitingForSync;
}

class ReceiptStatusPanel extends StatelessWidget {
  const ReceiptStatusPanel({
    super.key,
    required this.initialReceipt,
    required this.onDone,
    this.sync,
    this.photos,
    this.onOpenOffice,
  });

  final LocalReceipt initialReceipt;
  final VoidCallback onDone;
  final ReceiptSyncController? sync;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenOffice;

  @override
  Widget build(BuildContext context) {
    final controller = sync;
    if (controller == null) return _details(context, initialReceipt);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.history(),
        builder: (context, snapshot) {
          final receipt =
              snapshot.data
                  ?.where(
                    (item) => item.operationId == initialReceipt.operationId,
                  )
                  .firstOrNull ??
              initialReceipt;
          final ack = receipt.acknowledgment;
          if (ack == null || ack.stockState != 'held') {
            return _details(context, receipt);
          }
          return FutureBuilder(
            future: controller.currentReceipt(ack),
            builder: (context, current) =>
                _details(context, receipt, current: current.data),
          );
        },
      ),
    );
  }

  Widget _details(
    BuildContext context,
    LocalReceipt receipt, {
    ReceiptAcknowledgment? current,
  }) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final acknowledgment = receipt.acknowledgment;
    final currentLines =
        (current ?? acknowledgment)?.lines ?? const <Map<String, Object?>>[];
    final heldSubmission = acknowledgment?.stockState == 'held';
    final released = current?.stockState == 'released';
    final failed = receipt.failureStatus != null;
    final synced = acknowledgment != null;
    if (synced && !heldSubmission) {
      return ReceiptSyncedView(
        receipt: receipt,
        onDone: onDone,
        photos: photos,
      );
    }
    final title = released
        ? strings.releasedStock
        : synced || failed
        ? receiptStatus(strings, receipt)
        : strings.localReceiptSaved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
            children: [
              if (heldSubmission) ...[
                WorkflowHeading(title, subtitle: receipt.reference),
                WorkflowNotice(
                  title: released
                      ? strings.workflowReceiptApproved
                      : strings.heldStock,
                  icon: released ? Icons.check_circle_outline : Icons.schedule,
                  tone: released ? WorkerTone.success : WorkerTone.attention,
                  message: released
                      ? strings.dispatchCartons(current!.releasedCartons)
                      : current == null
                      ? strings.releaseUnknown
                      : strings.workflowHeldHelp,
                ),
                WorkflowSection(strings.workflowSubmittedQuantities),
                WorkflowPanel(
                  child: Wrap(
                    spacing: 18,
                    runSpacing: 6,
                    children: [
                      Text(
                        strings.dispatchCartons(
                          currentLines.fold<int>(
                            0,
                            (sum, line) => sum + (line['cartons'] as int),
                          ),
                        ),
                      ),
                      if (currentLines.isNotEmpty &&
                          currentLines.every(
                            (line) => line['totalUnits'] is int,
                          ))
                        Text(
                          strings.piecesCount(
                            currentLines.fold<int>(
                              0,
                              (sum, line) => sum + (line['totalUnits'] as int),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (receipt.unexpected.isNotEmpty) ...[
                  WorkflowSection(strings.unexpectedProducts),
                  WorkflowPanel(
                    child: Column(
                      children: [
                        for (final item in receipt.unexpected)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(item.name),
                            subtitle: Text(
                              '${item.kind == 'wrong' ? strings.wrongProduct : strings.additionalProduct} · ${strings.piecesCount(item.pack.units ?? 0)}',
                            ),
                          ),
                        Text(strings.unexpectedSeparateHelp),
                      ],
                    ),
                  ),
                ],
                if (released && current!.approvedLines.isNotEmpty) ...[
                  WorkflowSection(strings.workflowReceiptApproved),
                  WorkflowPanel(
                    child: Column(
                      children: [
                        for (final line in current.approvedLines)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              ReviewProduct(
                                    (line['product'] as Map)
                                        .cast<String, Object?>(),
                                  ).nameFor(locale) ??
                                  line['observedName'] as String? ??
                                  '',
                            ),
                            subtitle: Text(
                              '${strings.dispatchCartons(line['cartons'] as int)} · ${strings.piecesCount(line['totalUnits'] as int)}',
                            ),
                          ),
                        for (final balance in current.orderBalance)
                          Text(
                            '${strings.orderOutstanding}: ${balance['remainingUnits']}',
                          ),
                      ],
                    ),
                  ),
                ],
                WorkflowSection(strings.officeHistory),
                WorkflowPanel(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const WorkflowIcon(Icons.send_outlined),
                    title: Text(strings.officeSubmitted),
                    subtitle: Text(
                      [
                        strings.officeWorker,
                        if (DateTime.tryParse(
                              receipt.payload['receivedAt'] as String? ?? '',
                            )?.toLocal()
                            case final local?)
                          MaterialLocalizations.of(
                            context,
                          ).formatShortDate(local),
                      ].join(' · '),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ] else ...[
                Row(
                  children: [
                    Container(
                      height: 48,
                      width: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: synced
                            ? const Color(0xffdff5e4)
                            : failed
                            ? const Color(0xfffff2da)
                            : JahezColors.lavender,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        synced
                            ? Icons.check_rounded
                            : failed
                            ? Icons.warning_amber_rounded
                            : Icons.cloud_download_outlined,
                        color: synced
                            ? Colors.green.shade800
                            : failed
                            ? Colors.orange.shade900
                            : JahezColors.deep,
                        size: 30,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.headlineMedium),
                          Text(
                            synced
                                ? strings.receiptStockUpdated
                                : receipt.needsReview
                                ? strings.receiptReviewSyncPrompt
                                : failed
                                ? (receipt.retryable
                                      ? strings.receiptRetryHelp
                                      : strings.receiptOfficeReview)
                                : strings.receiptWaitingForSync,
                            style: theme.textTheme.bodyLarge,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  decoration: BoxDecoration(
                    color: JahezColors.lavender,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 14,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.receipt_long_outlined,
                        color: JahezColors.deep,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              receipt.reference,
                              semanticsLabel:
                                  '${synced ? strings.officialReceiptNumber : strings.temporaryReference} ${receipt.reference}',
                              style: theme.textTheme.titleLarge,
                            ),
                            Text(
                              [
                                receipt.order.supplierFor(locale),
                                ?receipt.order.shippingMark,
                              ].join(' · '),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: JahezColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              if (receipt.payload['workerNote'] case final String note)
                Text('${strings.deliveryNoteText} · $note'),
              ReceiptSummary(
                lines: receipt.delivery,
                afterTotals:
                    acknowledgment != null && acknowledgment.findings > 0
                    ? Row(
                        children: [
                          const Icon(
                            Icons.info_outline,
                            color: Color(0xff995400),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(strings.receiptOfficeFindings)),
                        ],
                      )
                    : null,
                itemPhoto: (line) => ReceiptItemPhoto(
                  line: line.orderLine,
                  orderId: receipt.order.id,
                  operationId: receipt.operationId,
                  photos: photos,
                ),
                itemEvidence: photos == null
                    ? null
                    : (line) => ReceiptPhotoEvidence(
                        controller: photos!,
                        order: receipt.order,
                        operationId: receipt.operationId,
                        orderLineId: line.orderLine.id,
                        kinds: const [
                          ReceiptPhotoKind.line,
                          ReceiptPhotoKind.piece,
                          ReceiptPhotoKind.damage,
                        ],
                        damageNeeded: line.details.damaged,
                      ),
              ),
              if (photos case final controller?) ...[
                const SizedBox(height: 14),
                ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => FutureBuilder(
                    future: controller.list(operationId: receipt.operationId),
                    builder: (context, snapshot) =>
                        snapshot.data?.any((photo) => photo.fileId == null) ==
                            true
                        ? Text(strings.photosStillUploading)
                        : const SizedBox.shrink(),
                  ),
                ),
                ReceiptPhotoEvidence(
                  controller: controller,
                  order: receipt.order,
                  operationId: receipt.operationId,
                  kinds: const [
                    ReceiptPhotoKind.receipt,
                    ReceiptPhotoKind.supplierReceipt,
                    ReceiptPhotoKind.supplierInvoice,
                  ],
                  acknowledgment: acknowledgment,
                  compact: true,
                ),
              ],
              const SizedBox(height: 16),
              if (sync case final controller?) ...[
                if (receipt.needsReview)
                  FilledButton(
                    onPressed: controller.busy
                        ? null
                        : () => _approve(context, controller, receipt),
                    child: Text(strings.receiptReviewSyncAction),
                  )
                else if (failed && receipt.retryable)
                  FilledButton(
                    onPressed: controller.busy ? null : () => controller.sync(),
                    child: Text(strings.retrySync),
                  ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (heldSubmission && !released && onOpenOffice != null)
                OutlinedButton.icon(
                  onPressed: onOpenOffice,
                  icon: const Icon(Icons.inbox_outlined),
                  label: Text(strings.workflowViewOffice),
                ),
              FilledButton(
                onPressed: onDone,
                child: Text(strings.backToReceiving),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _approve(
    BuildContext context,
    ReceiptSyncController controller,
    LocalReceipt receipt,
  ) async {
    final strings = WorkerStrings.of(context);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.receiptReviewBeforeSync),
        content: Text(strings.receiptReviewSyncPrompt),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.receiptReviewSyncAction),
          ),
        ],
      ),
    );
    if (approved == true && context.mounted) {
      try {
        await controller.approve(receipt);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(strings.receiptSaveFailed)));
        }
      }
    }
  }
}
