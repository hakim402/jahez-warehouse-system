import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receipt_sync_controller.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receipt_summary.dart';

String receiptStatus(WorkerStrings strings, LocalReceipt receipt) {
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
  });

  final LocalReceipt initialReceipt;
  final VoidCallback onDone;
  final ReceiptSyncController? sync;
  final ReceiptPhotoController? photos;

  @override
  Widget build(BuildContext context) {
    final controller = sync;
    if (controller == null) return _details(context, initialReceipt);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.history(),
        builder: (context, snapshot) {
          final receipt = snapshot.data
              ?.where((item) => item.operationId == initialReceipt.operationId)
              .firstOrNull;
          return _details(context, receipt ?? initialReceipt);
        },
      ),
    );
  }

  Widget _details(BuildContext context, LocalReceipt receipt) {
    final strings = WorkerStrings.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).languageCode;
    final acknowledgment = receipt.acknowledgment;
    final failed = receipt.failureStatus != null;
    final synced = acknowledgment != null;
    final title = synced || failed
        ? receiptStatus(strings, receipt)
        : strings.localReceiptSaved;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Icon(
                synced
                    ? Icons.check_circle_outline
                    : failed
                    ? Icons.warning_amber_rounded
                    : Icons.cloud_download_outlined,
                size: 44,
                color: synced
                    ? Colors.green.shade800
                    : failed
                    ? Colors.orange.shade900
                    : JahezColors.deep,
              ),
              const SizedBox(height: 12),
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
              ),
              if (acknowledgment != null && acknowledgment.findings > 0)
                Text(strings.receiptOfficeFindings),
              const SizedBox(height: 12),
              Text(
                [
                  receipt.order.supplierFor(locale),
                  ?receipt.order.shippingMark,
                ].join(' · '),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(
                  synced
                      ? strings.officialReceiptNumber
                      : strings.temporaryReference,
                ),
                subtitle: Text(receipt.reference),
              ),
              ReceiptSummary(lines: receipt.delivery),
              if (photos case final controller?) ...[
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
                  kinds: const [ReceiptPhotoKind.receipt],
                  compact: true,
                ),
                for (final line in receipt.delivery.where(
                  (line) => line.cartons > 0,
                ))
                  ExpansionTile(
                    title: Text(
                      line.orderLine.nameFor(locale) ?? strings.linePhotos,
                    ),
                    children: [
                      ReceiptPhotoEvidence(
                        controller: controller,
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
                    ],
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
          child: OutlinedButton(
            onPressed: onDone,
            child: Text(strings.backToReceiving),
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
