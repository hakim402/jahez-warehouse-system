import 'package:flutter/material.dart';

import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../app/worker_theme.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import '../receiving_header.dart';
import 'receipt_item_photo.dart';
import 'receipt_item_strip.dart';

class ReceiptProblemScreen extends StatefulWidget {
  const ReceiptProblemScreen({
    super.key,
    required this.delivery,
    required this.order,
    this.photos,
  });

  final ReceiptDeliveryLine delivery;
  final WorkerOrder order;
  final ReceiptPhotoController? photos;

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
    return Scaffold(
      appBar: const ReceivingAppBar(step: 2, centerTitle: true),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                    children: [
                      Text(strings.reportProblem, style: text.headlineMedium),
                      const SizedBox(height: 14),
                      ReceiptItemStrip(
                        itemName:
                            line.nameFor(
                              Localizations.localeOf(context).languageCode,
                            ) ??
                            strings.checkGoods,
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
                      SwitchListTile.adaptive(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: JahezColors.border),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        secondary: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xffffeddf),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            color: Color(0xffac5000),
                          ),
                        ),
                        title: Text(
                          strings.damagedGoods,
                          style: text.titleMedium,
                        ),
                        activeTrackColor: JahezColors.deep,
                        value: _damaged,
                        onChanged: (value) => setState(() => _damaged = value),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        initialValue: model,
                        maxLength: 2000,
                        onChanged: (v) => model = v,
                        decoration: InputDecoration(
                          labelText: strings.observedModel,
                          helperText:
                              '${strings.orderModel} · ${line.modelNumber ?? strings.expectedMissing}',
                          helperMaxLines: 3,
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        initialValue: note,
                        maxLength: 2000,
                        onChanged: (v) => note = v,
                        minLines: 1,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: strings.observedNote,
                          counterText: '',
                        ),
                      ),
                      if (widget.photos case final photos? when _damaged) ...[
                        const SizedBox(height: 16),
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  child: FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      ReceiptLineDetails(
                        measurements: widget.delivery.details.measurements,
                        damaged: _damaged,
                        modelNo: model.trim(),
                        observation: note.trim(),
                      ),
                    ),
                    child: Text(strings.saveProblem),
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
