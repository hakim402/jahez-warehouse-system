import 'dart:typed_data';

enum ReceiptPhotoKind {
  receipt('receipt_photo'),
  line('receipt_photo'),
  piece('piece_photo'),
  damage('damage_photo'),
  cartonLabel('carton_label'),
  customerMark('customer_mark'),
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

class RemoteEvidenceEntry {
  const RemoteEvidenceEntry({
    required this.id,
    required this.uploadId,
    required this.purpose,
    required this.entityType,
    required this.entityId,
    required this.contentType,
    required this.createdAt,
  });

  final String id;
  final String uploadId;
  final String purpose;
  final String entityType;
  final String? entityId;
  final String contentType;
  final DateTime? createdAt;

  bool get receiptLevel => entityType == 'receipt';

  static RemoteEvidenceEntry? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final id = value['id'];
    final uploadId = value['uploadId'];
    final purpose = value['purpose'];
    final entityType = value['entityType'];
    if (id is! String ||
        uploadId is! String ||
        purpose is! String ||
        entityType is! String) {
      return null;
    }
    final entityId = value['entityId'];
    final createdAt = DateTime.tryParse(value['createdAt']?.toString() ?? '');
    return RemoteEvidenceEntry(
      id: id,
      uploadId: uploadId,
      purpose: purpose,
      entityType: entityType,
      entityId: entityId is String ? entityId : null,
      contentType: value['contentType'] is String
          ? value['contentType'] as String
          : 'image/jpeg',
      createdAt: createdAt,
    );
  }
}

class ReceiptEvidenceManifest {
  const ReceiptEvidenceManifest({
    required this.receiptId,
    required this.entries,
    required this.issues,
    required this.supplierPaperworkUploaded,
    required this.syncedAt,
    this.nextCursor,
    this.fromCache = false,
  });

  final String receiptId;
  final List<RemoteEvidenceEntry> entries;
  final List<
    ({
      String issueId,
      String? receiptLineId,
      List<({String purpose, bool fulfilled})> required,
    })
  >
  issues;
  final bool supplierPaperworkUploaded;
  final DateTime syncedAt;
  final String? nextCursor;
  final bool fromCache;

  static ReceiptEvidenceManifest? fromJson(
    Object? value, {
    required String receiptId,
    bool fromCache = false,
    DateTime? syncedAt,
  }) {
    if (value is! Map<String, Object?>) return null;
    if (value['receiptId'] != receiptId) return null;
    final entries = (value['entries'] as List? ?? [])
        .map(RemoteEvidenceEntry.fromJson)
        .whereType<RemoteEvidenceEntry>()
        .toList();
    final issues =
        <
          ({
            String issueId,
            String? receiptLineId,
            List<({String purpose, bool fulfilled})> required,
          })
        >[];
    for (final issue in value['issues'] as List? ?? []) {
      if (issue is! Map<String, Object?>) continue;
      final issueId = issue['issueId'];
      if (issueId is! String) continue;
      final receiptLineId = issue['receiptLineId'];
      issues.add((
        issueId: issueId,
        receiptLineId: receiptLineId is String ? receiptLineId : null,
        required: (issue['required'] as List? ?? [])
            .whereType<Map<String, Object?>>()
            .where(
              (row) => row['purpose'] is String && row['fulfilled'] is bool,
            )
            .map(
              (row) => (
                purpose: row['purpose'] as String,
                fulfilled: row['fulfilled'] as bool,
              ),
            )
            .toList(),
      ));
    }
    final paperwork = value['supplierPaperwork'];
    return ReceiptEvidenceManifest(
      receiptId: receiptId,
      entries: entries,
      issues: issues,
      supplierPaperworkUploaded:
          paperwork is Map<String, Object?> && paperwork['uploaded'] == true,
      syncedAt:
          syncedAt ??
          DateTime.tryParse(value['syncedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      nextCursor: value['nextCursor'] is String
          ? value['nextCursor'] as String
          : null,
      fromCache: fromCache,
    );
  }

  Map<String, Object?> toJson() => {
    'receiptId': receiptId,
    'entries': [
      for (final entry in entries)
        {
          'id': entry.id,
          'uploadId': entry.uploadId,
          'purpose': entry.purpose,
          'entityType': entry.entityType,
          'entityId': entry.entityId,
          'contentType': entry.contentType,
          'createdAt': entry.createdAt?.toIso8601String(),
        },
    ],
    'issues': [
      for (final issue in issues)
        {
          'issueId': issue.issueId,
          'receiptLineId': issue.receiptLineId,
          'required': [
            for (final row in issue.required)
              {'purpose': row.purpose, 'fulfilled': row.fulfilled},
          ],
        },
    ],
    'supplierPaperwork': {'uploaded': supplierPaperworkUploaded},
    'syncedAt': syncedAt.toIso8601String(),
    'nextCursor': nextCursor,
  };

  List<RemoteEvidenceEntry> entriesFor(String purpose, String? receiptLineId) =>
      entries
          .where(
            (entry) =>
                entry.purpose == purpose &&
                (receiptLineId == null
                    ? entry.receiptLevel || entry.entityId == null
                    : entry.entityId == receiptLineId),
          )
          .toList();

  bool fulfilled(String issueId, String purpose) => issues
      .where((issue) => issue.issueId == issueId)
      .expand((issue) => issue.required)
      .any((row) => row.purpose == purpose && row.fulfilled);
}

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
          if (kind.purpose == purpose &&
              (purpose != 'receipt_photo' ||
                  (review['source'] == 'customer_delivery' &&
                          issue['receiptLineId'] != null
                      ? kind == ReceiptPhotoKind.line
                      : kind == ReceiptPhotoKind.receipt)))
            (
              kind: kind,
              receiptLineId: kind.receiptLevel
                  ? null
                  : issue['receiptLineId'] as String?,
            ),
  }.toList();
}
