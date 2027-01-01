import 'package:flutter/material.dart';
import '../../../../api/receipt_evidence.dart';
import '../../../../api/worker_order.dart';
import '../../../../l10n/generated/worker_strings.dart';
import '../../../../offline/receiving_receipt.dart';
import '../../../../shared/widgets/worker_workflow.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../../photos/receipt_photo_evidence.dart';
import 'receiving_editor_drawer.dart';

typedef ReceivingPhotoProduct = ({String id, String name, bool damaged});

Future<void> openReceivingPhotos(
  BuildContext context, {
  required WorkerOrder order,
  required ReceiptPhotoController controller,
  required List<ReceivingPhotoProduct> products,
  List<UnexpectedReceiptItem> unexpected = const [],
}) => openReceivingEditor<void>(
  context,
  _ReceivingPhotosDrawer(
    order: order,
    controller: controller,
    products: products,
    unexpected: unexpected,
  ),
  heightFactor: .65,
);

class _ReceivingPhotosDrawer extends StatelessWidget {
  const _ReceivingPhotosDrawer({
    required this.order,
    required this.controller,
    required this.products,
    required this.unexpected,
  });
  final WorkerOrder order;
  final ReceiptPhotoController controller;
  final List<ReceivingPhotoProduct> products;
  final List<UnexpectedReceiptItem> unexpected;
  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final multiple = products.length + unexpected.length > 1;
    return ReceivingEditorFrame(
      drawer: true,
      title: s.receiptPhotos,
      product: multiple
          ? order.shippingMark ?? order.number
          : products.firstOrNull?.name ??
                unexpected.firstOrNull?.name ??
                order.number,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              children: [
                for (final product in products) ...[
                  if (multiple)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        product.name,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ReceiptPhotoEvidence(
                    controller: controller,
                    order: order,
                    orderLineId: product.id,
                    entryCards: true,
                    kinds: [
                      ReceiptPhotoKind.line,
                      ReceiptPhotoKind.piece,
                      ReceiptPhotoKind.cartonLabel,
                      ReceiptPhotoKind.customerMark,
                      if (product.damaged) ReceiptPhotoKind.damage,
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                for (final item in unexpected) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      item.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  ReceiptPhotoEvidence(
                    controller: controller,
                    order: order,
                    orderLineId: item.id,
                    entryCards: true,
                    kinds: [
                      ReceiptPhotoKind.line,
                      ReceiptPhotoKind.piece,
                      if (item.pack.actual.damaged) ReceiptPhotoKind.damage,
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                ReceiptPhotoEvidence(
                  controller: controller,
                  order: order,
                  entryCards: true,
                  kinds: const [
                    ReceiptPhotoKind.receipt,
                    ReceiptPhotoKind.supplierReceipt,
                    ReceiptPhotoKind.supplierInvoice,
                  ],
                ),
              ],
            ),
          ),
          WorkflowFooter(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(s.done),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
