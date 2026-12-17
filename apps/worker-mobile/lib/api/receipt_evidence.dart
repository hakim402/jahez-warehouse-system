import 'dart:typed_data';

enum ReceiptPhotoKind {
  receipt('receipt_photo'),
  line('receipt_photo'),
  piece('piece_photo'),
  damage('damage_photo'),
  supplierReceipt('supplier_receipt'),
  supplierInvoice('supplier_invoice');

  const ReceiptPhotoKind(this.purpose);
  final String purpose;

  bool get isPaperwork => this == supplierReceipt || this == supplierInvoice;
  bool get receiptLevel => this == receipt || isPaperwork;
}

class EvidenceUpload {
  const EvidenceUpload({
    required this.id,
    required this.kind,
    required this.entityId,
    required this.takenAt,
    required this.jpeg,
    this.receiptLevel = false,
  });

  final String id;
  final ReceiptPhotoKind kind;
  final String entityId;
  final DateTime takenAt;
  final Uint8List jpeg;

  final bool receiptLevel;
  String get entityType =>
      kind.receiptLevel || receiptLevel ? 'receipt' : 'receipt_line';
}

typedef ReceiptEvidenceRequest = ({
  ReceiptPhotoKind kind,
  String? receiptLineId,
});

List<ReceiptEvidenceRequest> readEvidenceRequests(
  Map<String, Object?> review, {
  required String reviewId,
  required String warehouseId,
  required String receiptId,
}) {
  if (review['id'] != reviewId ||
      review['warehouseId'] != warehouseId ||
      review['receiptId'] != receiptId) {
    throw const FormatException('Unexpected receipt review scope');
  }
  return {
    for (final issue in (review['issues'] as List).cast<Map<String, Object?>>())
      for (final purpose in issue['requiredEvidence'] as List? ?? [])
        for (final kind in ReceiptPhotoKind.values)
          if (kind.purpose == purpose && kind != ReceiptPhotoKind.line)
            (
              kind: kind,
              receiptLineId: kind.receiptLevel
                  ? null
                  : issue['receiptLineId'] as String?,
            ),
  }.toList();
}
