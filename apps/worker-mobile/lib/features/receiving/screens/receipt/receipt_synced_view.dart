import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receipt_item_photo.dart';
import 'receipt_summary.dart';

class ReceiptSyncedView extends StatelessWidget {
  const ReceiptSyncedView({
    super.key,
    required this.receipt,
    required this.onDone,
    this.photos,
  });
  final LocalReceipt receipt;
  final VoidCallback onDone;
  final ReceiptPhotoController? photos;

  Future<void> _viewNote(BuildContext context, String note) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (context) => SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 18, end: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          WorkerStrings.of(context).deliveryNoteText,
                          style: Theme.of(
                            context,
                          ).textTheme.titleLarge?.copyWith(fontSize: 21),
                        ),
                      ),
                      const CloseButton(),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                    child: SelectableText(
                      note,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context), text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).languageCode;
    final ack = receipt.acknowledgment!;
    final note = receipt.payload['workerNote'] as String?;
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          receipt.reference,
          semanticsLabel: '${s.officialReceiptNumber} ${receipt.reference}',
          style: text.titleMedium?.copyWith(fontSize: 17),
        ),
        const SizedBox(height: 4),
        Text(
          [
            receipt.order.supplierFor(locale),
            ?receipt.order.shippingMark,
          ].join(' · '),
          style: text.bodySmall?.copyWith(color: JahezColors.muted),
        ),
      ],
    );
    return ColoredBox(
      color: workerWorkflowBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              children: [
                WorkflowHero(
                  title: s.localReceiptSynced,
                  subtitle: s.receiptStockUpdated,
                  illustration: 'assets/brand/receiving-synced.png',
                  illustrationSize: const Size(70, 62),
                ),
                const SizedBox(height: 12),
                WorkflowPanel(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final badge = WorkflowBadge(
                        s.syncReceiptSynced,
                        tone: WorkerTone.success,
                      );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const WorkflowIcon(Icons.receipt_long_outlined),
                          const SizedBox(width: 10),
                          Expanded(
                            child:
                                box.maxWidth < 300 ||
                                    MediaQuery.textScalerOf(context).scale(16) >
                                        24
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      identity,
                                      const SizedBox(height: 7),
                                      badge,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      Expanded(child: identity),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: badge,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                ReceiptSummary(
                  lines: receipt.delivery,
                  reviewStyle: true,
                  beforeItems: ack.findings > 0
                      ? WorkflowNotice(
                          title: s.syncedOfficeReviewNeeded,
                          message: s.receiptOfficeFindings,
                          icon: Icons.info_outline,
                          tone: WorkerTone.attention,
                        )
                      : null,
                  itemPhoto: (line) => ReceiptItemPhoto(
                    line: line.orderLine,
                    orderId: receipt.order.id,
                    operationId: receipt.operationId,
                    photos: photos,
                    size: 48,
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
                if (note != null && note.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  WorkflowPanel(
                    padding: EdgeInsets.zero,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      leading: const WorkflowIcon(Icons.description_outlined),
                      title: Text(
                        s.deliveryNoteText,
                        style: text.titleSmall?.copyWith(fontSize: 14),
                      ),
                      subtitle: Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          fontSize: 12,
                          color: JahezColors.muted,
                        ),
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: JahezColors.deep,
                      ),
                      onTap: () => _viewNote(context, note),
                    ),
                  ),
                ],
                if (photos case final controller?) ...[
                  const SizedBox(height: 14),
                  ListenableBuilder(
                    listenable: controller,
                    builder: (context, _) => FutureBuilder(
                      future: controller.list(operationId: receipt.operationId),
                      builder: (context, snapshot) =>
                          snapshot.data?.any((photo) => photo.fileId == null) ==
                              true
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: WorkflowPanel(
                                color: WorkerTone.attention.background,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.cloud_upload_outlined,
                                      color: WorkerTone.attention.foreground,
                                      size: 19,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        s.photosStillUploading,
                                        style: text.bodySmall?.copyWith(
                                          color:
                                              WorkerTone.attention.foreground,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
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
                    acknowledgment: ack,
                    compact: true,
                    reviewRows: true,
                    syncedRows: true,
                  ),
                ],
              ],
            ),
          ),
          WorkflowFooter(
            child: FilledButton.icon(
              onPressed: onDone,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              label: Text(s.backToReceiving),
            ),
          ),
        ],
      ),
    );
  }
}
