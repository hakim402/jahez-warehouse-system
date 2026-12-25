import 'product_photo.dart';

/// One remaining receipt lot from the server-computed stock-age ledger.
class StockAgeLot {
  StockAgeLot.fromJson(Map<String, Object?> row)
    : receiptId = row['receiptId'] as String?,
      receiptNo = row['receiptNo'] as String?,
      receivedAt = _date(row['receivedAt']),
      daysInStorage = switch (row['daysInStorage']) {
        final int value => value,
        final num value => value.toInt(),
        _ => null,
      },
      customerMark = row['customerMark'] as String?,
      customerName = row['customerName'] as String?,
      supplierName = row['supplierName'] as String?,
      brand = row['brand'] as String?,
      productId = row['productId'] as String?,
      cartons = switch (row['cartons']) {
        final int value => value,
        final String value => int.parse(value),
        _ => throw const FormatException('Invalid stock age lot'),
      },
      qty = switch (row['qty']) {
        final int value => value,
        final String value => int.parse(value),
        _ => null,
      },
      cbm = row['cbm'] as num?,
      _product = (row['product'] as Map<String, Object?>?) ?? const {};

  final String? receiptId;
  final String? receiptNo;
  final DateTime? receivedAt;
  final int? daysInStorage;
  final String? customerMark;
  final String? customerName;
  final String? supplierName;
  final String? brand;
  final String? productId;
  final int cartons;
  final int? qty;
  final num? cbm;
  final Map<String, Object?> _product;

  String? get photoUrl => productPhotoReference(_product['photoUrl']);

  String? get customerLabel =>
      _firstText([customerMark, customerName]);

  String? get supplierAndBrand {
    final labels = [
      supplierName,
      brand,
    ].nonNulls.where((label) => label.trim().isNotEmpty).toSet();
    return labels.isEmpty ? null : labels.join(' · ');
  }

  String? nameFor(String language) => _firstText([
    _product[switch (language) {
      'ar' => 'nameAr',
      'zh' => 'nameCn',
      _ => 'nameEn',
    }],
    _product['nameEn'],
    _product['nameCn'],
    _product['nameAr'],
    _product['modelNo'],
    brand,
    supplierName,
  ]);

  Map<String, Object?> toJson() => {
    'receiptId': receiptId,
    'receiptNo': receiptNo,
    'receivedAt': receivedAt?.toUtc().toIso8601String(),
    'daysInStorage': daysInStorage,
    'customerMark': customerMark,
    'customerName': customerName,
    'supplierName': supplierName,
    'brand': brand,
    'productId': productId,
    'cartons': cartons,
    'qty': qty,
    'cbm': cbm,
    'product': {
      for (final key in ['nameAr', 'nameEn', 'nameCn', 'modelNo'])
        key: _product[key] as String?,
      if (photoUrl != null) 'photoUrl': photoUrl,
    },
  };

  static DateTime? _date(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final parsed = DateTime.tryParse(value);
    return parsed?.toUtc();
  }
}

String? _firstText(Iterable<Object?> values) => values
    .whereType<String>()
    .where((value) => value.trim().isNotEmpty)
    .firstOrNull;
