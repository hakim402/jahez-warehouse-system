import 'product_photo.dart';

typedef ReviewJson = Map<String, Object?>;

List<ReviewJson> reviewRows(Object? value) =>
    (value as List).cast<ReviewJson>();

class WorkerInboxItem {
  WorkerInboxItem(ReviewJson json)
    : id = json['id'] as String,
      warehouseId = json['warehouseId'] as String,
      reviewId = json['reviewId'] as String?,
      issueId = json['issueId'] as String?,
      kind = json['kind'] as String,
      subject = json['subject'] as String?,
      message = json['message'] as String?,
      senderName = json['senderName'] as String?,
      createdAt = DateTime.parse(json['createdAt'] as String),
      opened = json['openedAt'] != null;

  final String id;
  final String warehouseId;
  final String? reviewId;
  final String? issueId;
  final String kind;
  final DateTime createdAt;
  final bool opened;
  final String? subject;
  final String? message;
  final String? senderName;

  bool get isMessage => kind == 'message';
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
      orderId = json['orderId'] as String,
      workerId = json['workerId'] as String,
      revision = json['revision'] as int,
      status = json['status'] as String,
      viewed = json['viewedAt'] != null,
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
  final String orderId;
  final String workerId;
  final int revision;
  final String status;
  final bool viewed;
  final List<ReviewJson> expected;
  final List<ReviewJson> revisions;
  final List<ReviewJson> issues;
  final List<ReviewJson> history;
  final Map<String, ReviewProduct> products;

  ReviewProduct? productFor(ReviewJson line) => products[line['productId']];

  List<ReviewJson> get latestLines => reviewRows(revisions.last['lines']);

  ReviewJson? issue(String? id) =>
      issues.where((issue) => issue['id'] == id).firstOrNull;

  List<ReviewJson> changesFor(String issueId) =>
      history.where((event) => event['issueId'] == issueId).toList();

  ReviewJson? question(String issueId) => changesFor(
    issueId,
  ).where((event) => event['action'] == 'returned').lastOrNull;

  /// For a packing issue, show all packs for the affected order line.
  List<ReviewJson> relevantLines(List<ReviewJson> lines, ReviewJson? issue) {
    final orderLineId = issue?['orderLineId'];
    final receiptLineId = issue?['receiptLineId'];
    return lines.where((line) {
      if (orderLineId != null) return line['orderLineId'] == orderLineId;
      if (receiptLineId != null) return line['receiptLineId'] == receiptLineId;
      return true;
    }).toList();
  }
}

class ReviewProduct {
  const ReviewProduct(this.details);

  final ReviewJson details;

  String? get photoUrl => productPhotoReference(details['photoUrl']);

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
