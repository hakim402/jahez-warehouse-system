import 'product_photo.dart';

typedef ReviewJson = Map<String, Object?>;

ReviewJson logisticsFields(ReviewJson row, List<String> keys) => {
  for (final key in keys)
    if (row.containsKey(key) &&
        (row[key] == null ||
            row[key] is String ||
            row[key] is num ||
            row[key] is bool))
      key: row[key],
};

ReviewJson logisticsLine(ReviewJson row) => {
  ...logisticsFields(row, const [
    'id',
    'receiptLineId',
    'orderLineId',
    'productId',
    'unexpectedKind',
    'observedName',
    'description',
    'declaredCartons',
    'carrierLabel',
    'cbmBasis',
    'cbmValue',
    'weightBasis',
    'weightValue',
    'cartons',
    'unitsPerCarton',
    'totalUnits',
    'modelNo',
    'lengthCm',
    'widthCm',
    'heightCm',
    'weightKg',
    'cbm',
    'condition',
    'observation',
    'totalUnitsInferred',
    'packingInferred',
  ]),
  if (row['deliveryGoods'] is Map)
    'deliveryGoods': logisticsFields(
      (row['deliveryGoods'] as Map).cast<String, Object?>(),
      const [
        'declaredCartons',
        'carrierLabel',
        'cbmBasis',
        'cbmValue',
        'weightBasis',
        'weightValue',
      ],
    ),
};

List<ReviewJson> reviewRows(Object? value) =>
    (value as List).cast<ReviewJson>();

String? reviewActorName(ReviewJson event) {
  final name = event['actorName'];
  return name is String && name.trim().isNotEmpty ? name.trim() : null;
}

class WorkerInboxItem {
  WorkerInboxItem(ReviewJson json)
    : id = json['id'] as String,
      warehouseId = json['warehouseId'] as String,
      reviewId = json['reviewId'] as String?,
      orderId = json['orderId'] as String?,
      issueId = json['issueId'] as String?,
      kind = json['kind'] as String,
      subject = json['subject'] as String?,
      message = json['message'] as String?,
      senderName = json['senderName'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String),
      openedAt = json['openedAt'] as String?;

  final String id;
  final String warehouseId;
  final String? reviewId;
  final String? orderId;
  final String? issueId;
  final String kind;
  final DateTime createdAt;
  final String? openedAt;
  bool get opened => openedAt != null;

  /// Unopened requests stay new; opening starts one fixed 24-hour window.
  DateTime? get newUntil => openedAt == null
      ? null
      : DateTime.parse(openedAt!).add(const Duration(hours: 24));

  bool isNewAt(DateTime now) => newUntil?.isAfter(now) ?? true;
  final String? subject;
  final String? message;
  final String? senderName;

  bool get isMessage => kind == 'message';

  ReviewJson toJson() => {
    'id': id,
    'warehouseId': warehouseId,
    'reviewId': reviewId,
    'orderId': orderId,
    'issueId': issueId,
    'kind': kind,
    'subject': subject,
    'message': message,
    'senderName': senderName,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'openedAt': openedAt,
  };
}

class WorkerInboxPage {
  WorkerInboxPage(ReviewJson json)
    : items = reviewRows(json['items']).map(WorkerInboxItem.new).toList(),
      nextCursor = json['nextCursor'] as String?;

  final List<WorkerInboxItem> items;
  final String? nextCursor;
}

class WorkerReview {
  WorkerReview(ReviewJson json)
    : id = json['id'] as String,
      warehouseId = json['warehouseId'] as String,
      receiptId = json['receiptId'] as String,
      orderId = json['orderId'] as String?,
      source = json['source'] as String?,
      workerId = json['workerId'] as String,
      revision = json['revision'] as int,
      status = json['status'] as String,
      viewedAt = json['viewedAt'] as String?,
      expected = reviewRows(json['expectedLines']),
      revisions = reviewRows(json['actualRevisions']),
      issues = reviewRows(json['issues']),
      history = reviewRows(json['history']),
      products = {
        for (final row in reviewRows(json['products'] ?? const []))
          if (row['id'] case final String id) id: ReviewProduct(row),
      };

  final String id;
  final String warehouseId;
  final String receiptId;
  final String? orderId;
  final String? source;
  bool get customerDelivery => orderId == null;
  final String workerId;
  final int revision;
  final String status;
  final String? viewedAt;
  bool get viewed => viewedAt != null;
  final List<ReviewJson> expected;
  final List<ReviewJson> revisions;
  final List<ReviewJson> issues;
  final List<ReviewJson> history;
  final Map<String, ReviewProduct> products;

  ReviewJson toJson() => {
    'id': id,
    'warehouseId': warehouseId,
    'receiptId': receiptId,
    'orderId': orderId,
    if (source != null) 'source': source,
    'workerId': workerId,
    'revision': revision,
    'status': status,
    'viewedAt': viewedAt,
    'expectedLines': expected.map(logisticsLine).toList(),
    'actualRevisions': [
      for (final row in revisions)
        {
          ...logisticsFields(row, const [
            'id',
            'revision',
            'createdAt',
            'actorId',
          ]),
          'lines': reviewRows(row['lines']).map(logisticsLine).toList(),
        },
    ],
    'issues': [
      for (final row in issues)
        {
          ...logisticsFields(row, const [
            'id',
            'kind',
            'status',
            'orderLineId',
            'receiptLineId',
            'expected',
            'actual',
            'expectedText',
            'actualText',
            'workerNote',
            'createdRevision',
            'viewedAt',
            'createdAt',
            'updatedAt',
          ]),
          'requiredEvidence': [
            for (final purpose in row['requiredEvidence'] as List? ?? [])
              if (const {
                'receipt_photo',
                'piece_photo',
                'damage_photo',
                'supplier_receipt',
                'supplier_invoice',
                'carton_label',
                'customer_mark',
              }.contains(purpose))
                purpose,
          ],
        },
    ],
    'history': [
      for (final row in history)
        {
          ...logisticsFields(row, const [
            'id',
            'issueId',
            'action',
            'note',
            'actorId',
            'revision',
            'createdAt',
          ]),
          if (row.containsKey('actorName')) 'actorName': reviewActorName(row),
        },
    ],
    'products': products.values.map((product) => product.toJson()).toList(),
  };

  ReviewProduct? productFor(ReviewJson line) => products[line['productId']];

  List<ReviewJson> get latestLines => reviewRows(revisions.last['lines']);

  ReviewJson? issue(String? id) =>
      issues.where((issue) => issue['id'] == id).firstOrNull;

  List<ReviewJson> changesFor(String issueId) =>
      history.where((event) => event['issueId'] == issueId).toList();

  ReviewJson? question(String issueId) => changesFor(
    issueId,
  ).where((event) => event['action'] == 'returned').lastOrNull;

  List<ReviewJson> relevantLines(List<ReviewJson> lines, ReviewJson? issue) {
    final orderLineId = issue?['orderLineId'];
    final receiptLineId = issue?['receiptLineId'];
    return lines.where((line) {
      if (receiptLineId != null) return line['receiptLineId'] == receiptLineId;
      if (orderLineId != null) {
        return line['orderLineId'] == orderLineId &&
            line['unexpectedKind'] == null;
      }
      return true;
    }).toList();
  }
}

class ReviewProduct {
  const ReviewProduct(this.details);

  final ReviewJson details;

  String? get photoUrl => productPhotoReference(details['photoUrl']);

  ReviewJson toJson() => {
    ...logisticsFields(details, const [
      'id',
      'nameAr',
      'nameEn',
      'nameCn',
      'modelNo',
    ]),
    'photoUrl': photoUrl,
  };

  String? nameFor(String language) => [
    details[switch (language) {
      'ar' => 'nameAr',
      'zh' => 'nameCn',
      _ => 'nameEn',
    }],
    details['nameEn'],
    details['nameCn'],
    details['nameAr'],
    details['modelNo'],
  ].whereType<String>().where((value) => value.trim().isNotEmpty).firstOrNull;
}
