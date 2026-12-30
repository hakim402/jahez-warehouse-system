import 'product_photo.dart';

typedef StockGroup = ({String? supplierId, String? brand, String? productId});

class WorkerStock {
  WorkerStock.fromJson(Map<String, Object?> row)
    : customerId = row['customerId'] as String?,
      customerMark = row['customerMark'] as String?,
      customerName = row['customerName'] as String?,
      supplierName = row['supplierName'] as String?,
      group = (
        supplierId: row['supplierId'] as String?,
        brand: row['brand'] as String?,
        productId: row['productId'] as String?,
      ),
      cartons = switch (row['cartons']) {
        final int value => value,
        final String value => int.parse(value),
        _ => throw const FormatException('Invalid stock balance'),
      },
      cbm = row['cbm'] as num?,
      _product = (row['product'] as Map<String, Object?>?) ?? const {};

  final String? customerId;
  final String? customerMark;
  final String? customerName;
  final String? supplierName;
  final StockGroup group;
  final int cartons;
  final num? cbm;
  final Map<String, Object?> _product;

  String? get photoUrl => productPhotoReference(_product['photoUrl']);

  String? get customerLabel => _firstText([customerMark, customerName]);

  String? get supplierAndBrand {
    final labels = [
      supplierName,
      group.brand,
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
    group.brand,
    supplierName,
  ]);

  Map<String, Object?> toJson() => {
    'customerId': customerId,
    'customerMark': customerMark,
    'customerName': customerName,
    'supplierName': supplierName,
    'supplierId': group.supplierId,
    'brand': group.brand,
    'productId': group.productId,
    'cartons': cartons,
    'cbm': cbm,
    'product': {
      for (final key in ['nameAr', 'nameEn', 'nameCn', 'modelNo'])
        key: _product[key] as String?,
      if (photoUrl != null) 'photoUrl': photoUrl,
    },
  };
}

class DispatchSelection {
  const DispatchSelection(this.stock, this.cartons);

  DispatchSelection.fromJson(Map<String, Object?> json)
    : stock = WorkerStock.fromJson(json['stock'] as Map<String, Object?>),
      cartons = json['cartons'] as int;

  final WorkerStock stock;
  final int cartons;

  Map<String, Object?> get request => {
    'supplierId': stock.group.supplierId,
    'brand': stock.group.brand,
    'productId': stock.group.productId,
    'cartons': cartons,
  };

  Map<String, Object?> toJson() => {
    'stock': stock.toJson(),
    'cartons': cartons,
  };
}

class DispatchDraft {
  static const maxCartonsPerLine = 2147483647;

  DispatchDraft({
    required this.customerId,
    required Iterable<DispatchSelection> lines,
  }) : lines = List.unmodifiable(lines) {
    if (customerId.isEmpty ||
        this.lines.any(
          (line) =>
              line.stock.customerId != customerId ||
              line.cartons < 1 ||
              line.cartons > maxCartonsPerLine,
        ) ||
        this.lines.map((line) => line.stock.group).toSet().length !=
            this.lines.length) {
      throw const FormatException('Invalid dispatch selection');
    }
  }

  factory DispatchDraft.fromJson(Map<String, Object?> json) => DispatchDraft(
    customerId: json['customerId'] as String,
    lines: (json['lines'] as List).cast<Map<String, Object?>>().map(
      DispatchSelection.fromJson,
    ),
  );

  final String customerId;
  final List<DispatchSelection> lines;

  int get cartons => lines.fold(0, (sum, line) => sum + line.cartons);

  Map<String, Object?> toJson() => {
    'customerId': customerId,
    'lines': lines.map((line) => line.toJson()).toList(),
  };

  Map<String, Object?> request(String warehouseId, String operationId) => {
    'clientOperationId': operationId,
    'warehouseId': warehouseId,
    'customerId': customerId,
    'lines': lines.map((line) => line.request).toList(),
  };
}

class DispatchShortage implements Exception {
  DispatchShortage.fromJson(Object? json)
    : lines = List.unmodifiable(
        (json as List).cast<Map<String, Object?>>().map(
          (row) => (
            index: row['line'] as int,
            requested: row['requested'] as int,
            available: row['available'] as int,
          ),
        ),
      );

  final List<({int index, int requested, int available})> lines;

  bool matches(DispatchDraft draft) =>
      lines.isNotEmpty &&
      lines.map((line) => line.index).toSet().length == lines.length &&
      lines.every(
        (line) =>
            line.index >= 0 &&
            line.index < draft.lines.length &&
            line.requested == draft.lines[line.index].cartons &&
            line.available < line.requested,
      );
}

class DispatchPacking {
  DispatchPacking.fromJson(Map<String, Object?> json)
    : id = json['id'] as String,
      number = json['dispatchNo'] as String,
      warehouseId = json['warehouseId'] as String,
      customerId = json['customerId'] as String,
      customerLabel = _firstText([json['customerMark'], json['customerName']]),
      customerName = _firstText([json['customerName']]),
      destination = json['destination'] as String?,
      status = json['status'] as String,
      lines = List.unmodifiable(
        (json['lines'] as List).cast<Map<String, Object?>>().map(
          WorkerStock.fromJson,
        ),
      );

  final String id;
  final String number;
  final String warehouseId;
  final String customerId;
  final String? customerLabel;
  final String? customerName;
  final String? destination;
  final String status;
  final List<WorkerStock> lines;

  int get cartons => lines.fold(0, (sum, line) => sum + line.cartons);

  bool matches(String warehouse, DispatchDraft draft) =>
      id.isNotEmpty &&
      number.isNotEmpty &&
      warehouseId == warehouse &&
      customerId == draft.customerId &&
      status == 'confirmed' &&
      lines.length == draft.lines.length &&
      draft.lines.every(
        (selected) =>
            lines
                .where(
                  (line) =>
                      line.group == selected.stock.group &&
                      line.cartons == selected.cartons,
                )
                .length ==
            1,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'dispatchNo': number,
    'warehouseId': warehouseId,
    'customerId': customerId,
    'customerMark': customerLabel,
    if (customerName != null) 'customerName': customerName,
    'destination': destination,
    'status': status,
    'lines': lines.map((line) => line.toJson()).toList(),
  };
}

String? _firstText(Iterable<Object?> values) => values
    .whereType<String>()
    .where((value) => value.trim().isNotEmpty)
    .firstOrNull;
