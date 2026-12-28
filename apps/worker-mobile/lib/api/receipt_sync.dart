import 'worker_review.dart';

class ReceiptAcknowledgment {
  ReceiptAcknowledgment.fromJson(Map<String, Object?> json)
    : id = _text(json['id']),
      number = _text(json['receiptNo']),
      orderId = json['source'] == 'customer_delivery'
          ? json['orderId'] as String?
          : _text(json['orderId']),
      source = json['source'] as String?,
      warehouseId = _text(json['warehouseId']),
      orderStatus = json['source'] == 'customer_delivery'
          ? null
          : _text(json['orderStatus']),
      stockState = json['stockState'] as String?,
      reviewId = json['reviewId'] as String?,
      releasedCartons = (json['stockMovements'] as List? ?? []).fold<int>(
        0,
        (sum, m) => sum + (m['cartons'] as int),
      ),
      findings = (json['findings'] as List).length,
      approvedLines = List.unmodifiable([
        for (final line in json['approvedLines'] as List? ?? [])
          {
            for (final key in [
              'id',
              'orderLineId',
              'productId',
              'unexpectedKind',
              'observedName',
              'description',
              'cbm',
              'cartons',
              'totalUnits',
            ])
              if ((line as Map).containsKey(key)) key: line[key],
            if (line['product'] is Map)
              'product': {
                for (final key in [
                  'nameAr',
                  'nameEn',
                  'nameCn',
                  'modelNo',
                  'photoUrl',
                ])
                  if ((line['product'] as Map).containsKey(key))
                    key: line['product'][key],
              },
          },
      ]),
      orderBalance = List.unmodifiable([
        for (final line in json['orderBalance'] as List? ?? [])
          {
            for (final key in [
              'orderLineId',
              'orderedUnits',
              'approvedUnits',
              'remainingUnits',
            ])
              if ((line as Map).containsKey(key)) key: line[key],
          },
      ]),
      lines = List.unmodifiable(
        (json['lines'] as List).map((raw) {
          final line = raw as Map<String, Object?>;
          return {
            if (line['id'] case final String id when id.isNotEmpty) 'id': id,
            'orderLineId': line['orderLineId'] == null
                ? null
                : _text(line['orderLineId']),
            if (line['productId'] != null) 'productId': line['productId'],
            if (line['unexpectedKind'] != null) ...{
              'unexpectedKind': line['unexpectedKind'],
              'observedName': line['observedName'],
            },
            'cartons': line['cartons'] as int,
            'lengthCm': line['lengthCm'] as num?,
            'widthCm': line['widthCm'] as num?,
            'heightCm': line['heightCm'] as num?,
            'weightKg': line['weightKg'] as num?,
            for (final key in [
              'unitsPerCarton',
              'totalUnits',
              'modelNo',
              'observation',
              'cbm',
              'description',
              'declaredCartons',
              'carrierLabel',
              'cbmBasis',
              'cbmValue',
              'weightBasis',
              'weightValue',
            ])
              if (line[key] != null) key: line[key],
            'condition': _text(line['condition']),
          };
        }),
      );

  final String id;
  final String number;
  final String? orderId;
  final String? source;
  bool get customerDelivery => source == 'customer_delivery';
  final String warehouseId;
  final String? orderStatus;
  final String? stockState;
  final String? reviewId;
  final int releasedCartons;
  final int findings;
  final List<Map<String, Object?>> lines;
  final List<Map<String, Object?>> approvedLines;
  final List<Map<String, Object?>> orderBalance;

  Map<String, Object?> toJson() => {
    'id': id,
    'receiptNo': number,
    'orderId': orderId,
    if (source != null) 'source': source,
    'warehouseId': warehouseId,
    'orderStatus': orderStatus,
    if (stockState != null) 'stockState': stockState,
    if (reviewId != null) 'reviewId': reviewId,
    if (releasedCartons != 0)
      'stockMovements': [
        {'cartons': releasedCartons},
      ],
    'findings': List.filled(findings, true),
    'lines': lines.map(logisticsLine).toList(),
    if (approvedLines.isNotEmpty)
      'approvedLines': [
        for (final line in approvedLines)
          {
            ...logisticsLine(line),
            if (line['product'] case final Map<String, Object?> product)
              'product': ReviewProduct(product).toJson(),
          },
      ],
    if (orderBalance.isNotEmpty)
      'orderBalance': [
        for (final row in orderBalance)
          logisticsFields(row, const [
            'orderLineId',
            'orderedUnits',
            'approvedUnits',
            'remainingUnits',
          ]),
      ],
  };
}

class ReceiptPushResult {
  const ReceiptPushResult.accepted(this.receipt)
    : status = null,
      retryable = false;
  const ReceiptPushResult.rejected(this.status, this.retryable)
    : receipt = null;

  final ReceiptAcknowledgment? receipt;
  final int? status;
  final bool retryable;

  factory ReceiptPushResult.fromJson(
    Map<String, Object?> json,
    Map<String, Object?> operation,
  ) {
    final result = (json['results'] as List).single as Map<String, Object?>;
    if (result['index'] != 0 ||
        result['operationId'] != operation['clientOperationId']) {
      throw const FormatException('Receipt operation mismatch');
    }
    switch (result['status']) {
      case 'accepted':
        final receipt = ReceiptAcknowledgment.fromJson(
          result['receipt'] as Map<String, Object?>,
        );
        if (receipt.warehouseId != operation['warehouseId'] ||
            receipt.orderId != operation['orderId'] ||
            (operation['source'] == 'customer_delivery' &&
                (!receipt.customerDelivery ||
                    receipt.id != operation['clientOperationId']))) {
          throw const FormatException('Receipt acknowledgment scope mismatch');
        }
        if (operation['source'] == 'customer_delivery') {
          final expected = (operation['lines'] as List)
              .map((line) => line['receiptLineId'])
              .toSet();
          final actual = receipt.lines.map((line) => line['id']).toSet();
          if (receipt.lines.length != expected.length ||
              !actual.containsAll(expected)) {
            throw const FormatException('Delivery acknowledgment row mismatch');
          }
        }
        return ReceiptPushResult.accepted(receipt);
      case 'rejected':
        final error = result['error'] as Map<String, Object?>;
        return ReceiptPushResult.rejected(
          error['statusCode'] as int,
          error['retryable'] as bool,
        );
      default:
        throw const FormatException('Unrecognized receipt sync response');
    }
  }
}

class ReceivingChangePage {
  ReceivingChangePage.fromJson(Map<String, Object?> json, int previous)
    : cursor = json['cursor'] as int,
      sequences = List.unmodifiable(
        (json['changes'] as List).map((row) => (row as Map)['seq'] as int),
      ) {
    if (sequences.length > 100) {
      throw const FormatException('Oversized sync page');
    }
    var position = previous;
    for (final sequence in sequences) {
      if (sequence <= position) {
        throw const FormatException('Invalid sync sequence');
      }
      position = sequence;
    }
    if (cursor != position) throw const FormatException('Invalid sync cursor');
  }

  final int cursor;
  final List<int> sequences;

  bool get hasChanges => sequences.isNotEmpty;
}

String _text(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  throw const FormatException('Missing receipt field');
}
