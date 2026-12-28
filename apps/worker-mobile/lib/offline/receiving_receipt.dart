import '../api/receipt_sync.dart';
import '../api/worker_order.dart';

class ReceiptMeasurements {
  const ReceiptMeasurements({
    this.lengthCm,
    this.widthCm,
    this.heightCm,
    this.weightKg,
  });

  ReceiptMeasurements.fromJson(Map<String, Object?> json)
    : lengthCm = (json['lengthCm'] as num?)?.toDouble(),
      widthCm = (json['widthCm'] as num?)?.toDouble(),
      heightCm = (json['heightCm'] as num?)?.toDouble(),
      weightKg = (json['weightKg'] as num?)?.toDouble();

  static const dimensionLimit = 100000000.0;
  static const weightLimit = 1000000000.0;
  static const volumeLimit = 1000000.0;

  final double? lengthCm;
  final double? widthCm;
  final double? heightCm;
  final double? weightKg;

  double? cbm(int cartons) {
    final length = lengthCm;
    final width = widthCm;
    final height = heightCm;
    if (length == null || width == null || height == null) return null;
    return double.parse(
      (length * width * height / 1000000 * cartons).toStringAsFixed(6),
    );
  }

  bool get dimensionsComplete =>
      (lengthCm == null && widthCm == null && heightCm == null) ||
      (lengthCm != null && widthCm != null && heightCm != null);

  bool get isValid =>
      dimensionsComplete &&
      [lengthCm, widthCm, heightCm].whereType<double>().every(
        (value) => value > 0 && value < dimensionLimit,
      ) &&
      (weightKg == null || (weightKg! > 0 && weightKg! < weightLimit));

  bool fits(int cartons) => isValid && (cbm(cartons) ?? 0) < volumeLimit;

  Map<String, Object?> toJson() => {
    if (lengthCm != null) 'lengthCm': lengthCm,
    if (widthCm != null) 'widthCm': widthCm,
    if (heightCm != null) 'heightCm': heightCm,
    if (weightKg != null) 'weightKg': weightKg,
  };
}

class ReceiptObservation {
  const ReceiptObservation({
    this.measurements = const ReceiptMeasurements(),
    this.damaged = false,
    this.modelNo = '',
    this.observation = '',
  });
  ReceiptObservation.fromJson(Map<String, Object?> json)
    : measurements = ReceiptMeasurements.fromJson(json),
      damaged = json['condition'] == 'damaged',
      modelNo = json['modelNo'] as String? ?? '',
      observation = json['observation'] as String? ?? '';
  final ReceiptMeasurements measurements;
  final bool damaged;
  final String modelNo;
  final String observation;
  Map<String, Object?> toJson() => {
    ...measurements.toJson(),
    'condition': damaged ? 'damaged' : 'ok',
    if (modelNo.isNotEmpty) 'modelNo': modelNo,
    if (observation.isNotEmpty) 'observation': observation,
  };
}

class ReceiptPack {
  const ReceiptPack(
    this.cartons,
    this.pieces,
    this.actual, {
    this.serverCbm,
    this.countedUnits,
  });
  ReceiptPack.fromJson(Map<String, Object?> json)
    : cartons = json['cartons'] as int,
      pieces = json['unitsPerCarton'] as int?,
      countedUnits = json['totalUnits'] as int?,
      actual = ReceiptObservation.fromJson(json),
      serverCbm = (json['cbm'] as num?)?.toDouble();
  final int cartons;
  final int? pieces;
  final ReceiptObservation actual;
  final double? serverCbm;
  final int? countedUnits;
  int? get units => pieces == null ? countedUnits : cartons * pieces!;
  bool get valid =>
      cartons > 0 &&
      cartons <= 2147483647 &&
      (countedUnits == null ||
          countedUnits! > 0 && countedUnits! <= 2147483647) &&
      (pieces == null || pieces! > 0 && cartons <= 2147483647 ~/ pieces!) &&
      actual.measurements.fits(cartons);
  Map<String, Object?> toJson() => {
    'cartons': cartons,
    if (pieces != null) 'unitsPerCarton': pieces,
    if (units != null) 'totalUnits': units,
    ...actual.toJson(),
  };
}

class ReceiptLineDetails extends ReceiptObservation {
  const ReceiptLineDetails({
    super.measurements,
    super.damaged,
    super.modelNo,
    super.observation,
    this.packs = const [],
  });
  ReceiptLineDetails.fromJson(super.json)
    : packs = [
        for (final p in json['packs'] as List? ?? [])
          ReceiptPack.fromJson(p as Map<String, Object?>),
      ],
      super.fromJson();
  final List<ReceiptPack> packs;
  @override
  Map<String, Object?> toJson() => {
    ...super.toJson(),
    if (packs.isNotEmpty) 'packs': [for (final p in packs) p.toJson()],
  };
}

class UnexpectedReceiptItem {
  const UnexpectedReceiptItem({
    required this.id,
    required this.kind,
    required this.name,
    required this.pack,
    this.orderLineId,
    this.productId,
    this.product = const {},
  });
  factory UnexpectedReceiptItem.fromJson(Map<String, Object?> json) =>
      UnexpectedReceiptItem(
        id: (json['receiptLineId'] ?? json['id']) as String,
        kind: json['unexpectedKind'] as String,
        name: json['observedName'] as String? ?? '',
        orderLineId: json['orderLineId'] as String?,
        productId: json['productId'] as String?,
        product:
            (json['_product'] as Map?)?.cast<String, Object?>() ?? const {},
        pack: ReceiptPack.fromJson(json),
      );
  final String id, kind, name;
  final String? orderLineId, productId;
  final Map<String, Object?> product;
  final ReceiptPack pack;
  bool get valid =>
      pack.valid &&
      pack.units != null &&
      name.trim().isNotEmpty &&
      (kind == 'wrong'
          ? orderLineId != null
          : kind == 'additional' && orderLineId == null);
  Map<String, Object?> toJson({bool local = false}) => {
    'receiptLineId': id,
    'unexpectedKind': kind,
    'observedName': name,
    'orderLineId': orderLineId,
    if (productId != null) 'productId': productId,
    ...pack.toJson(),
    if (local && product.isNotEmpty)
      '_product': {
        for (final key in [
          'id',
          'nameAr',
          'nameEn',
          'nameCn',
          'modelNo',
          'photoUrl',
        ])
          if (product.containsKey(key)) key: product[key],
      },
  };
}

class ReceiptDraft {
  const ReceiptDraft(
    this.id,
    this.order,
    this.cartons, {
    this.details = const {},
    this.workerNote = '',
    this.unexpected = const [],
  });

  final String id;
  final WorkerOrder order;
  final Map<String, int> cartons;
  final Map<String, ReceiptLineDetails> details;
  final String workerNote;
  final List<UnexpectedReceiptItem> unexpected;

  List<ReceiptDeliveryLine> get delivery => [
    for (final line in order.lines)
      ReceiptDeliveryLine(
        line,
        cartons[line.id] ?? line.remainingCartons,
        details[line.id] ?? const ReceiptLineDetails(),
      ),
  ];
}

class ReceiptDeliveryLine {
  const ReceiptDeliveryLine(this.orderLine, this.cartons, this.details);

  final WorkerOrderLine orderLine;
  final int cartons;
  final ReceiptLineDetails details;

  int get due => orderLine.remainingCartons;
  int get missing => cartons < due ? due - cartons : 0;
  int get extra => cartons > due ? cartons - due : 0;

  List<ReceiptPack> get packs => details.packs.isEmpty
      ? [ReceiptPack(cartons, null, details)]
      : details.packs;
  bool get isValid =>
      cartons == 0 ||
      packs.every(
            (p) =>
                p.valid &&
                (p.units != null ||
                    p.cartons <= orderLine.maximumReceiptCartons),
          ) &&
          packs.fold(0, (sum, p) => sum + p.cartons) == cartons;
  Iterable<Map<String, Object?>> get submissionLines =>
      packs.map((p) => {'orderLineId': orderLine.id, ...p.toJson()});
  Map<String, Object?> toJson() => submissionLines.single;
}

class LocalReceipt {
  const LocalReceipt(
    this.order,
    this.payload, {
    this.needsReview = false,
    this.failureStatus,
    this.retryable = true,
    this.acknowledgment,
  });

  final WorkerOrder order;
  final Map<String, Object?> payload;
  final bool needsReview;
  final int? failureStatus;
  final bool retryable;
  final ReceiptAcknowledgment? acknowledgment;

  bool get customerDelivery => payload['source'] == 'customer_delivery';

  String get operationId => payload['clientOperationId'] as String;
  String get reference =>
      acknowledgment?.number ??
      'LOCAL-${operationId.split('-').first.toUpperCase()}';

  List<UnexpectedReceiptItem> get unexpected => [
    for (final row
        in (acknowledgment?.lines ??
            (payload['lines'] as List).cast<Map<String, Object?>>()))
      if (row['unexpectedKind'] != null) UnexpectedReceiptItem.fromJson(row),
  ];

  List<ReceiptDeliveryLine> get delivery {
    final rows =
        acknowledgment?.lines ??
        (payload['lines'] as List).cast<Map<String, Object?>>();
    return [
      for (final line in order.lines)
        _group(
          line,
          rows.where(
            (row) =>
                row['orderLineId'] == line.id && row['unexpectedKind'] == null,
          ),
        ),
    ];
  }

  ReceiptDeliveryLine _group(
    WorkerOrderLine line,
    Iterable<Map<String, Object?>> rows,
  ) {
    final packs = rows.map(ReceiptPack.fromJson).toList();
    final first = packs.firstOrNull?.actual;
    return ReceiptDeliveryLine(
      line,
      packs.fold(0, (sum, p) => sum + p.cartons),
      ReceiptLineDetails(
        packs: packs,
        damaged: packs.any((p) => p.actual.damaged),
        measurements: first?.measurements ?? const ReceiptMeasurements(),
        modelNo: first?.modelNo ?? '',
        observation: first?.observation ?? '',
      ),
    );
  }
}
