import 'dart:typed_data';

enum ReceiptPhotoKind {
  receipt('receipt_photo'),
  line('receipt_photo'),
  piece('piece_photo'),
  damage('damage_photo');

  const ReceiptPhotoKind(this.purpose);
  final String purpose;
}

class EvidenceUpload {
  const EvidenceUpload({
    required this.id,
    required this.kind,
    required this.entityId,
    required this.takenAt,
    required this.jpeg,
  });

  final String id;
  final ReceiptPhotoKind kind;
  final String entityId;
  final DateTime takenAt;
  final Uint8List jpeg;

  String get entityType =>
      kind == ReceiptPhotoKind.receipt ? 'receipt' : 'receipt_line';
}
