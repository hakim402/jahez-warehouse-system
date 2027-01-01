import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receiving_editor_drawer.dart';
import 'receipt_item_photo.dart';
import 'receipt_item_strip.dart';
import '../../../../shared/widgets/worker_workflow.dart';

class ReceiptProblemScreen extends StatefulWidget {
  const ReceiptProblemScreen({
    super.key,
    this.drawer = false,
    required this.delivery,
    required this.order,
    this.photos,
  });

  final ReceiptDeliveryLine delivery;
  final WorkerOrder order;
  final ReceiptPhotoController? photos;

  final bool drawer;
  @override
  State<ReceiptProblemScreen> createState() => _ReceiptProblemScreenState();
}

class _ReceiptProblemScreenState extends State<ReceiptProblemScreen> {
  late bool _damaged = widget.delivery.details.damaged;

  late String model = widget.delivery.details.modelNo,
      note = widget.delivery.details.observation;
  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    final line = widget.delivery.orderLine;
    return ReceivingEditorFrame(
      drawer: widget.drawer,
      title: strings.receiveDetails,
      product:
          line.nameFor(Localizations.localeOf(context).languageCode) ??
          strings.stockProduct,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (!widget.drawer) ...[
                        WorkflowHero(
                          title: strings.receiveDetails,
                          subtitle: strings.detailProblemHint,
                          illustration: 'assets/brand/receiving-problem.png',
                          illustrationSize: const Size(65, 58),
                        ),
                        const SizedBox(height: 12),
                        ReceiptItemStrip(
                          itemName:
                              line.nameFor(
                                Localizations.localeOf(context).languageCode,
                              ) ??
                              strings.checkGoods,
                          model: line.modelNumber == null
                              ? null
                              : strings.receivingModel(line.modelNumber!),
                          cartonCount: strings.dispatchCartons(
                            widget.delivery.cartons,
                          ),
                          itemPhoto: ReceiptItemPhoto(
                            line: line,
                            orderId: widget.order.id,
                            photos: widget.photos,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      WorkflowPanel(
                        padding: EdgeInsets.zero,
                        child: SwitchListTile.adaptive(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          secondary: const WorkflowIcon(
                            Icons.warning_amber_rounded,
                            tone: WorkerTone.attention,
                          ),
                          title: Text(
                            strings.damagedGoods,
                            style: text.titleSmall?.copyWith(fontSize: 15),
                          ),
                          subtitle: widget.drawer
                              ? null
                              : Text(
                                  strings.detailDamageHint,
                                  style: text.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: JahezColors.muted,
                                  ),
                                ),
                          activeTrackColor: JahezColors.deep,
                          value: _damaged,
                          onChanged: (value) =>
                              setState(() => _damaged = value),
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              strings.detailFindings,
                              style: text.titleMedium?.copyWith(fontSize: 17),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              strings.observedModel,
                              style: text.labelMedium,
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              initialValue: model,
                              maxLength: 2000,
                              onChanged: (v) => model = v,
                              style: text.bodyMedium,
                              decoration: InputDecoration(
                                hintText: strings.observedModel,
                                semanticCounterText: strings.observedModel,
                                helperText:
                                    '${strings.orderModel} · ${line.modelNumber ?? strings.expectedMissing}',
                                helperMaxLines: 3,
                                helperStyle: text.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: JahezColors.muted,
                                ),
                                contentPadding: const EdgeInsets.all(12),
                                counterText: '',
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(strings.detailNotes, style: text.labelMedium),
                            const SizedBox(height: 6),
                            TextFormField(
                              initialValue: note,
                              maxLength: 2000,
                              onChanged: (v) => note = v,
                              minLines: 3,
                              maxLines: 5,
                              style: text.bodyMedium,
                              decoration: InputDecoration(
                                hintText: strings.detailNotesHint,
                                semanticCounterText: strings.observedNote,
                                contentPadding: const EdgeInsets.all(12),
                                counterText: '',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      WorkflowNotice(
                        title: strings.detailSeparateGoods,
                        icon: Icons.warning_amber_rounded,
                        tone: WorkerTone.attention,
                      ),
                      if (widget.photos case final photos? when _damaged) ...[
                        const SizedBox(height: 12),
                        ReceiptPhotoEvidence(
                          controller: photos,
                          order: widget.order,
                          orderLineId: line.id,
                          kinds: const [ReceiptPhotoKind.damage],
                          damageReport: true,
                        ),
                      ],
                    ],
                  ),
                ),
                ReceiptDetailFooter(
                  drawer: widget.drawer,
                  label: strings.saveProblem,
                  onSave: () => Navigator.pop(
                    context,
                    ReceiptLineDetails(
                      measurements: widget.delivery.details.measurements,
                      damaged: _damaged,
                      modelNo: model.trim(),
                      observation: note.trim(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
