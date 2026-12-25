import 'product_photo.dart';

enum StockMovementKind {
  receipt,
  dispatch,
  adjust;

  static StockMovementKind parse(String kind) => switch (kind) {
    'receipt' => StockMovementKind.receipt,
    'dispatch' => StockMovementKind.dispatch,
    'adjust' => StockMovementKind.adjust,
    _ => throw const FormatException('Unknown stock movement'),
  };
}

class StockMovement {
  StockMovement.fromJson(Map<String, Object?> row)
    : id = row['id'] as String,
      kind = StockMovementKind.parse(row['kind'] as String),
      cartons = _integer(row['cartons']),
      quantity = row['qty'] == null ? null : _integer(row['qty']),
      brand = _text(row['brand']),
      supplierName = _text(row['supplierName']),
      customerMark = _text(row['customerMark']),
      customerName = _text(row['customerName']),
      reference = _firstText([
        row['receiptNo'],
        row['dispatchNo'],
        row['adjustmentNo'],
      ]),
      reason = _text(row['adjustmentReason']),
      createdAt = DateTime.parse(row['createdAt'] as String),
      _product = (row['product'] as Map<String, Object?>?) ?? const {};

  final String id;
  final StockMovementKind kind;
  final int cartons;
  final int? quantity;
  final String? brand;
  final String? supplierName;
  final String? customerMark;
  final String? customerName;
  final String? reference;
  final String? reason;
  final DateTime createdAt;
  final Map<String, Object?> _product;

  String? get photoUrl => productPhotoReference(_product['photoUrl']);

  String? get customerLabel => _firstText([customerMark, customerName]);

  String? nameFor(String language) => _firstText([
    _product[switch (language) {
      'ar' => 'nameAr',
      'zh' => 'nameCn',
      _ => 'nameEn',
    }],
    _product['nameEn'],
    _product['nameCn'],
    _product['nameAr'],
    brand,
    supplierName,
  ]);
}

class StockMovementPage {
  const StockMovementPage({required this.movements, this.nextCursor});

  final List<StockMovement> movements;
  final String? nextCursor;
}

int _integer(Object? value) => switch (value) {
  final int value => value,
  final num value => value.toInt(),
  final String value => int.parse(value),
  _ => throw const FormatException('Invalid stock movement'),
};

String? _text(Object? value) {
  final text = value as String?;
  return text == null || text.trim().isEmpty ? null : text;
}

String? _firstText(Iterable<Object?> values) {
  for (final value in values) {
    final text = _text(value);
    if (text != null) return text;
  }
  return null;
}
