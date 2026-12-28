import 'package:uuid/uuid.dart';
import '../api/worker_order.dart';

class CustomerDelivery {
  CustomerDelivery(this.data);
  factory CustomerDelivery.create() => CustomerDelivery({
    'clientOperationId': const Uuid().v4(),
    'source': 'customer_delivery',
    'receivedAt': DateTime.now().toUtc().toIso8601String(),
    'lines': <Map<String, Object?>>[],
  });

  final Map<String, Object?> data;
  String get id => data['clientOperationId'] as String;
  String get customer =>
      (data['customerName'] ?? data['proposedCustomerName'] ?? '') as String;
  List<Map<String, Object?>> get lines =>
      (data['lines'] as List).cast<Map<String, Object?>>();
  static Map<String, Object?> newLine() => {
    'receiptLineId': const Uuid().v4(),
    'description': '',
    'cartons': 1,
    'condition': 'ok',
  };
  int get cartons => lines.fold(
    0,
    (n, row) => n + (row['cartons'] is int ? row['cartons'] as int : 0),
  );
  static double? volume(Map<String, Object?> row) {
    final count = row['cartons'] is int ? row['cartons'] as int : 0;
    final value = row['cbmValue'] is num
        ? (row['cbmValue'] as num).toDouble()
        : null;
    return switch (row['cbmBasis']) {
      'row_total' => value,
      'per_carton' => value == null ? null : value * count,
      'per_carton_dimensions' =>
        ['lengthCm', 'widthCm', 'heightCm'].every((k) => row[k] is num)
            ? (row['lengthCm'] as num) *
                  (row['widthCm'] as num) *
                  (row['heightCm'] as num) *
                  count /
                  1000000
            : null,
      _ => null,
    };
  }

  double get cbm => lines.fold(0.0, (n, row) => n + (volume(row) ?? 0));
  bool get incomplete => lines.any((row) => volume(row) == null);
  static bool validLine(Map<String, Object?> row) {
    final count = row['cartons'];
    final pieces = row['unitsPerCarton'];
    final declared = row['declaredCartons'];
    bool positive(Object? value, num max) =>
        value is num && value.isFinite && value > 0 && value <= max;
    final vol = volume(row);
    final weight = row['weightValue'];
    return (row['description'] as String? ?? '').trim().isNotEmpty &&
        count is int &&
        count > 0 &&
        count <= 2147483647 &&
        (pieces == null ||
            pieces is int && pieces > 0 && pieces <= 2147483647 ~/ count) &&
        (declared == null ||
            declared is int && declared > 0 && declared <= 2147483647) &&
        (row['cbmBasis'] == null || positive(vol, 1000000)) &&
        (row['cbmBasis'] != 'per_carton_dimensions' ||
            [
              'lengthCm',
              'widthCm',
              'heightCm',
            ].every((k) => positive(row[k], 100000000))) &&
        (row['weightBasis'] == null ||
            positive(weight, 1000000000) &&
                (row['weightBasis'] != 'per_carton' ||
                    (weight as num) * count <= 1000000000));
  }

  bool get valid =>
      customer.trim().isNotEmpty &&
      lines.isNotEmpty &&
      lines.length <= 250 &&
      lines.every(validLine);
  // Local history uses the same identity and quantity presentation as PO receipts.
  // This projection never becomes part of the Server operation.
  WorkerOrder get historyOrder => WorkerOrder.fromJson({
    'id': 'customer:$id',
    'orderNo': 'Customer delivery',
    'status': 'ready',
    'supplier': {'name': customer},
    'customer': {'shippingMark': data['shippingMark']},
    'expectedCartons': cartons,
    'remainingCartons': cartons,
    'lines': [
      for (final row in lines)
        {
          'id': row['receiptLineId'],
          'remainingCartons': row['cartons'],
          'product': {'nameEn': row['description'], 'modelNo': row['modelNo']},
        },
    ],
  });

  Map<String, Object?> payload(String warehouse) => {
    for (final key in [
      'source',
      'clientOperationId',
      'receivedAt',
      'customerId',
      'proposedCustomerName',
      'shippingMark',
      'receivingArea',
      'sender',
      'carrier',
      'trackingReference',
      'workerNote',
    ])
      if (data[key] != null && data[key] != '') key: data[key],
    'warehouseId': warehouse,
    'lines': lines.map((row) => Map<String, Object?>.from(row)).toList(),
  };
}

String deliveryNumber(num value) => value
    .toStringAsFixed(6)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');
