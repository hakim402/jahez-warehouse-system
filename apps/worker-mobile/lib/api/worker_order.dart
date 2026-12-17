class WorkerOrder {
  WorkerOrder.fromJson(Map<String, Object?> json)
    : id = _requiredText(json['id']),
      number = _requiredText(json['orderNo']),
      status = json['status'] == 'partly_received'
          ? ReceivingOrderStatus.partlyReceived
          : json['status'] == 'ready'
          ? ReceivingOrderStatus.ready
          : throw const FormatException('Invalid receiving order status'),
      supplier = _requiredText((json['supplier'] as Map)['name']),
      supplierChinese = (json['supplier'] as Map)['nameCn'] as String?,
      shippingMark = (json['customer'] as Map)['shippingMark'] as String?,
      expectedCartons = _cartons(json['expectedCartons']),
      remainingCartons = _cartons(json['remainingCartons']),
      lines = List.unmodifiable(
        (json['lines'] as List).map(
          (line) => WorkerOrderLine.fromJson(line as Map<String, Object?>),
        ),
      ) {
    if (lines.isEmpty ||
        lines.map((line) => line.id).toSet().length != lines.length) {
      throw const FormatException('Invalid receiving order lines');
    }
  }

  final String id;
  final String number;
  final ReceivingOrderStatus status;
  final String supplier;
  final String? supplierChinese;
  final String? shippingMark;
  final int expectedCartons;
  final int remainingCartons;
  final List<WorkerOrderLine> lines;

  String supplierFor(String language) =>
      language == 'zh' && supplierChinese?.isNotEmpty == true
      ? supplierChinese!
      : supplier;

  Map<String, Object?> toJson() => {
    'id': id,
    'orderNo': number,
    'status': status == ReceivingOrderStatus.ready
        ? 'ready'
        : 'partly_received',
    'supplier': {'name': supplier, 'nameCn': supplierChinese},
    'customer': {'shippingMark': shippingMark},
    'expectedCartons': expectedCartons,
    'remainingCartons': remainingCartons,
    'lines': lines.map((line) => line.toJson()).toList(),
  };
}

enum ReceivingOrderStatus { ready, partlyReceived }

class WorkerOrderLine {
  WorkerOrderLine.fromJson(Map<String, Object?> json)
    : id = _requiredText(json['id']),
      remainingCartons = _cartons(json['remainingCartons']),
      orderedCartons = json['cartons'] as int?,
      orderedUnits = json['orderedUnits'] as int?,
      remainingUnits = json['remainingUnits'] as int?,
      pendingCartons = json['pendingCartons'] as int?,
      approvedCartons = json['approvedCartons'] as int?,
      expectedLength = json['lengthCm'] as num?,
      expectedWidth = json['widthCm'] as num?,
      expectedHeight = json['heightCm'] as num?,
      expectedWeight = json['weight'] as num?,
      expectedCbm = json['cbm'] as num?,
      piecesPerCarton = json['qtyPerCarton'] as int?,
      nameAr = (json['product'] as Map)['nameAr'] as String?,
      nameEn = (json['product'] as Map)['nameEn'] as String?,
      nameCn = (json['product'] as Map)['nameCn'] as String?,
      photoUrl = _productPhotoUrl((json['product'] as Map)['photoUrl']),
      modelNumber = (json['product'] as Map)['modelNo'] as String? {
    if (piecesPerCarton != null && piecesPerCarton! <= 0) {
      throw const FormatException('Invalid pieces per carton');
    }
  }

  final String id;
  final int remainingCartons;
  final int? orderedCartons;
  final int? orderedUnits;
  final int? remainingUnits;
  final int? pendingCartons;
  final int? approvedCartons;
  final num? expectedLength;
  final num? expectedWidth;
  final num? expectedHeight;
  final num? expectedWeight;
  final num? expectedCbm;
  final int? piecesPerCarton;
  final String? nameAr;
  final String? nameEn;
  final String? nameCn;
  final String? photoUrl;
  final String? modelNumber;

  int get maximumReceiptCartons => 2147483647 ~/ (piecesPerCarton ?? 1);

  String? nameFor(String language) {
    final preferred = switch (language) {
      'ar' => nameAr,
      'zh' => nameCn,
      _ => nameEn,
    };
    return [
      preferred,
      nameEn,
      nameCn,
      nameAr,
      modelNumber,
    ].whereType<String>().where((name) => name.trim().isNotEmpty).firstOrNull;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'remainingCartons': remainingCartons,
    if (orderedCartons != null) 'cartons': orderedCartons,
    if (orderedUnits != null) 'orderedUnits': orderedUnits,
    if (remainingUnits != null) 'remainingUnits': remainingUnits,
    if (pendingCartons != null) 'pendingCartons': pendingCartons,
    if (approvedCartons != null) 'approvedCartons': approvedCartons,
    if (expectedLength != null) 'lengthCm': expectedLength,
    if (expectedWidth != null) 'widthCm': expectedWidth,
    if (expectedHeight != null) 'heightCm': expectedHeight,
    if (expectedWeight != null) 'weight': expectedWeight,
    if (expectedCbm != null) 'cbm': expectedCbm,
    if (piecesPerCarton != null) 'qtyPerCarton': piecesPerCarton,
    'product': {
      'nameAr': nameAr,
      'nameEn': nameEn,
      'nameCn': nameCn,
      'modelNo': modelNumber,
      if (photoUrl != null) 'photoUrl': photoUrl,
    },
  };
}

String? _productPhotoUrl(Object? value) {
  if (value is! String) return null;
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? uri.toString()
      : null;
}

String _requiredText(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('Missing receiving order field');
  }
  return value;
}

int _cartons(Object? value) {
  if (value is! int || value < 0) {
    throw const FormatException('Invalid carton quantity');
  }
  return value;
}
