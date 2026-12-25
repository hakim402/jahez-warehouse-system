// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'worker_database.dart';

// ignore_for_file: type=lint
class $CachedOrdersTable extends CachedOrders
    with TableInfo<$CachedOrdersTable, CachedOrderRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CachedOrdersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _orderIdMeta = const VerificationMeta(
    'orderId',
  );
  @override
  late final GeneratedColumn<String> orderId = GeneratedColumn<String>(
    'order_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [scope, orderId, snapshot, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'cached_orders';
  @override
  VerificationContext validateIntegrity(
    Insertable<CachedOrderRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('order_id')) {
      context.handle(
        _orderIdMeta,
        orderId.isAcceptableOrUnknown(data['order_id']!, _orderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_orderIdMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope, orderId};
  @override
  CachedOrderRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CachedOrderRow(
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      orderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}order_id'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $CachedOrdersTable createAlias(String alias) {
    return $CachedOrdersTable(attachedDatabase, alias);
  }
}

class CachedOrderRow extends DataClass implements Insertable<CachedOrderRow> {
  final String scope;
  final String orderId;
  final String snapshot;
  final int position;
  const CachedOrderRow({
    required this.scope,
    required this.orderId,
    required this.snapshot,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    map['order_id'] = Variable<String>(orderId);
    map['snapshot'] = Variable<String>(snapshot);
    map['position'] = Variable<int>(position);
    return map;
  }

  CachedOrdersCompanion toCompanion(bool nullToAbsent) {
    return CachedOrdersCompanion(
      scope: Value(scope),
      orderId: Value(orderId),
      snapshot: Value(snapshot),
      position: Value(position),
    );
  }

  factory CachedOrderRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CachedOrderRow(
      scope: serializer.fromJson<String>(json['scope']),
      orderId: serializer.fromJson<String>(json['orderId']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'orderId': serializer.toJson<String>(orderId),
      'snapshot': serializer.toJson<String>(snapshot),
      'position': serializer.toJson<int>(position),
    };
  }

  CachedOrderRow copyWith({
    String? scope,
    String? orderId,
    String? snapshot,
    int? position,
  }) => CachedOrderRow(
    scope: scope ?? this.scope,
    orderId: orderId ?? this.orderId,
    snapshot: snapshot ?? this.snapshot,
    position: position ?? this.position,
  );
  CachedOrderRow copyWithCompanion(CachedOrdersCompanion data) {
    return CachedOrderRow(
      scope: data.scope.present ? data.scope.value : this.scope,
      orderId: data.orderId.present ? data.orderId.value : this.orderId,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CachedOrderRow(')
          ..write('scope: $scope, ')
          ..write('orderId: $orderId, ')
          ..write('snapshot: $snapshot, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(scope, orderId, snapshot, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CachedOrderRow &&
          other.scope == this.scope &&
          other.orderId == this.orderId &&
          other.snapshot == this.snapshot &&
          other.position == this.position);
}

class CachedOrdersCompanion extends UpdateCompanion<CachedOrderRow> {
  final Value<String> scope;
  final Value<String> orderId;
  final Value<String> snapshot;
  final Value<int> position;
  final Value<int> rowid;
  const CachedOrdersCompanion({
    this.scope = const Value.absent(),
    this.orderId = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CachedOrdersCompanion.insert({
    required String scope,
    required String orderId,
    required String snapshot,
    required int position,
    this.rowid = const Value.absent(),
  }) : scope = Value(scope),
       orderId = Value(orderId),
       snapshot = Value(snapshot),
       position = Value(position);
  static Insertable<CachedOrderRow> custom({
    Expression<String>? scope,
    Expression<String>? orderId,
    Expression<String>? snapshot,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (orderId != null) 'order_id': orderId,
      if (snapshot != null) 'snapshot': snapshot,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CachedOrdersCompanion copyWith({
    Value<String>? scope,
    Value<String>? orderId,
    Value<String>? snapshot,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return CachedOrdersCompanion(
      scope: scope ?? this.scope,
      orderId: orderId ?? this.orderId,
      snapshot: snapshot ?? this.snapshot,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (orderId.present) {
      map['order_id'] = Variable<String>(orderId.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CachedOrdersCompanion(')
          ..write('scope: $scope, ')
          ..write('orderId: $orderId, ')
          ..write('snapshot: $snapshot, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReceiptDraftsTable extends ReceiptDrafts
    with TableInfo<$ReceiptDraftsTable, ReceiptDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReceiptDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _orderIdMeta = const VerificationMeta(
    'orderId',
  );
  @override
  late final GeneratedColumn<String> orderId = GeneratedColumn<String>(
    'order_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftIdMeta = const VerificationMeta(
    'draftId',
  );
  @override
  late final GeneratedColumn<String> draftId = GeneratedColumn<String>(
    'draft_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cartonEditsMeta = const VerificationMeta(
    'cartonEdits',
  );
  @override
  late final GeneratedColumn<String> cartonEdits = GeneratedColumn<String>(
    'carton_edits',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lineDetailsMeta = const VerificationMeta(
    'lineDetails',
  );
  @override
  late final GeneratedColumn<String> lineDetails = GeneratedColumn<String>(
    'line_details',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    scope,
    orderId,
    draftId,
    snapshot,
    cartonEdits,
    lineDetails,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'receipt_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReceiptDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('order_id')) {
      context.handle(
        _orderIdMeta,
        orderId.isAcceptableOrUnknown(data['order_id']!, _orderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_orderIdMeta);
    }
    if (data.containsKey('draft_id')) {
      context.handle(
        _draftIdMeta,
        draftId.isAcceptableOrUnknown(data['draft_id']!, _draftIdMeta),
      );
    } else if (isInserting) {
      context.missing(_draftIdMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('carton_edits')) {
      context.handle(
        _cartonEditsMeta,
        cartonEdits.isAcceptableOrUnknown(
          data['carton_edits']!,
          _cartonEditsMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_cartonEditsMeta);
    }
    if (data.containsKey('line_details')) {
      context.handle(
        _lineDetailsMeta,
        lineDetails.isAcceptableOrUnknown(
          data['line_details']!,
          _lineDetailsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope, orderId};
  @override
  ReceiptDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReceiptDraftRow(
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      orderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}order_id'],
      )!,
      draftId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}draft_id'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      cartonEdits: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}carton_edits'],
      )!,
      lineDetails: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}line_details'],
      ),
    );
  }

  @override
  $ReceiptDraftsTable createAlias(String alias) {
    return $ReceiptDraftsTable(attachedDatabase, alias);
  }
}

class ReceiptDraftRow extends DataClass implements Insertable<ReceiptDraftRow> {
  final String scope;
  final String orderId;
  final String draftId;
  final String snapshot;
  final String cartonEdits;
  final String? lineDetails;
  const ReceiptDraftRow({
    required this.scope,
    required this.orderId,
    required this.draftId,
    required this.snapshot,
    required this.cartonEdits,
    this.lineDetails,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    map['order_id'] = Variable<String>(orderId);
    map['draft_id'] = Variable<String>(draftId);
    map['snapshot'] = Variable<String>(snapshot);
    map['carton_edits'] = Variable<String>(cartonEdits);
    if (!nullToAbsent || lineDetails != null) {
      map['line_details'] = Variable<String>(lineDetails);
    }
    return map;
  }

  ReceiptDraftsCompanion toCompanion(bool nullToAbsent) {
    return ReceiptDraftsCompanion(
      scope: Value(scope),
      orderId: Value(orderId),
      draftId: Value(draftId),
      snapshot: Value(snapshot),
      cartonEdits: Value(cartonEdits),
      lineDetails: lineDetails == null && nullToAbsent
          ? const Value.absent()
          : Value(lineDetails),
    );
  }

  factory ReceiptDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReceiptDraftRow(
      scope: serializer.fromJson<String>(json['scope']),
      orderId: serializer.fromJson<String>(json['orderId']),
      draftId: serializer.fromJson<String>(json['draftId']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      cartonEdits: serializer.fromJson<String>(json['cartonEdits']),
      lineDetails: serializer.fromJson<String?>(json['lineDetails']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'orderId': serializer.toJson<String>(orderId),
      'draftId': serializer.toJson<String>(draftId),
      'snapshot': serializer.toJson<String>(snapshot),
      'cartonEdits': serializer.toJson<String>(cartonEdits),
      'lineDetails': serializer.toJson<String?>(lineDetails),
    };
  }

  ReceiptDraftRow copyWith({
    String? scope,
    String? orderId,
    String? draftId,
    String? snapshot,
    String? cartonEdits,
    Value<String?> lineDetails = const Value.absent(),
  }) => ReceiptDraftRow(
    scope: scope ?? this.scope,
    orderId: orderId ?? this.orderId,
    draftId: draftId ?? this.draftId,
    snapshot: snapshot ?? this.snapshot,
    cartonEdits: cartonEdits ?? this.cartonEdits,
    lineDetails: lineDetails.present ? lineDetails.value : this.lineDetails,
  );
  ReceiptDraftRow copyWithCompanion(ReceiptDraftsCompanion data) {
    return ReceiptDraftRow(
      scope: data.scope.present ? data.scope.value : this.scope,
      orderId: data.orderId.present ? data.orderId.value : this.orderId,
      draftId: data.draftId.present ? data.draftId.value : this.draftId,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      cartonEdits: data.cartonEdits.present
          ? data.cartonEdits.value
          : this.cartonEdits,
      lineDetails: data.lineDetails.present
          ? data.lineDetails.value
          : this.lineDetails,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptDraftRow(')
          ..write('scope: $scope, ')
          ..write('orderId: $orderId, ')
          ..write('draftId: $draftId, ')
          ..write('snapshot: $snapshot, ')
          ..write('cartonEdits: $cartonEdits, ')
          ..write('lineDetails: $lineDetails')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(scope, orderId, draftId, snapshot, cartonEdits, lineDetails);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReceiptDraftRow &&
          other.scope == this.scope &&
          other.orderId == this.orderId &&
          other.draftId == this.draftId &&
          other.snapshot == this.snapshot &&
          other.cartonEdits == this.cartonEdits &&
          other.lineDetails == this.lineDetails);
}

class ReceiptDraftsCompanion extends UpdateCompanion<ReceiptDraftRow> {
  final Value<String> scope;
  final Value<String> orderId;
  final Value<String> draftId;
  final Value<String> snapshot;
  final Value<String> cartonEdits;
  final Value<String?> lineDetails;
  final Value<int> rowid;
  const ReceiptDraftsCompanion({
    this.scope = const Value.absent(),
    this.orderId = const Value.absent(),
    this.draftId = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.cartonEdits = const Value.absent(),
    this.lineDetails = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReceiptDraftsCompanion.insert({
    required String scope,
    required String orderId,
    required String draftId,
    required String snapshot,
    required String cartonEdits,
    this.lineDetails = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : scope = Value(scope),
       orderId = Value(orderId),
       draftId = Value(draftId),
       snapshot = Value(snapshot),
       cartonEdits = Value(cartonEdits);
  static Insertable<ReceiptDraftRow> custom({
    Expression<String>? scope,
    Expression<String>? orderId,
    Expression<String>? draftId,
    Expression<String>? snapshot,
    Expression<String>? cartonEdits,
    Expression<String>? lineDetails,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (orderId != null) 'order_id': orderId,
      if (draftId != null) 'draft_id': draftId,
      if (snapshot != null) 'snapshot': snapshot,
      if (cartonEdits != null) 'carton_edits': cartonEdits,
      if (lineDetails != null) 'line_details': lineDetails,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReceiptDraftsCompanion copyWith({
    Value<String>? scope,
    Value<String>? orderId,
    Value<String>? draftId,
    Value<String>? snapshot,
    Value<String>? cartonEdits,
    Value<String?>? lineDetails,
    Value<int>? rowid,
  }) {
    return ReceiptDraftsCompanion(
      scope: scope ?? this.scope,
      orderId: orderId ?? this.orderId,
      draftId: draftId ?? this.draftId,
      snapshot: snapshot ?? this.snapshot,
      cartonEdits: cartonEdits ?? this.cartonEdits,
      lineDetails: lineDetails ?? this.lineDetails,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (orderId.present) {
      map['order_id'] = Variable<String>(orderId.value);
    }
    if (draftId.present) {
      map['draft_id'] = Variable<String>(draftId.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (cartonEdits.present) {
      map['carton_edits'] = Variable<String>(cartonEdits.value);
    }
    if (lineDetails.present) {
      map['line_details'] = Variable<String>(lineDetails.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptDraftsCompanion(')
          ..write('scope: $scope, ')
          ..write('orderId: $orderId, ')
          ..write('draftId: $draftId, ')
          ..write('snapshot: $snapshot, ')
          ..write('cartonEdits: $cartonEdits, ')
          ..write('lineDetails: $lineDetails, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LocalReceiptsTable extends LocalReceipts
    with TableInfo<$LocalReceiptsTable, LocalReceiptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LocalReceiptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _orderIdMeta = const VerificationMeta(
    'orderId',
  );
  @override
  late final GeneratedColumn<String> orderId = GeneratedColumn<String>(
    'order_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  @override
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _needsReviewMeta = const VerificationMeta(
    'needsReview',
  );
  @override
  late final GeneratedColumn<bool> needsReview = GeneratedColumn<bool>(
    'needs_review',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("needs_review" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _failureStatusMeta = const VerificationMeta(
    'failureStatus',
  );
  @override
  late final GeneratedColumn<int> failureStatus = GeneratedColumn<int>(
    'failure_status',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _retryableMeta = const VerificationMeta(
    'retryable',
  );
  @override
  late final GeneratedColumn<bool> retryable = GeneratedColumn<bool>(
    'retryable',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("retryable" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    orderId,
    operationId,
    snapshot,
    payload,
    needsReview,
    failureStatus,
    retryable,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'local_receipts';
  @override
  VerificationContext validateIntegrity(
    Insertable<LocalReceiptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('order_id')) {
      context.handle(
        _orderIdMeta,
        orderId.isAcceptableOrUnknown(data['order_id']!, _orderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_orderIdMeta);
    }
    if (data.containsKey('operation_id')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operation_id']!,
          _operationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_operationIdMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('needs_review')) {
      context.handle(
        _needsReviewMeta,
        needsReview.isAcceptableOrUnknown(
          data['needs_review']!,
          _needsReviewMeta,
        ),
      );
    }
    if (data.containsKey('failure_status')) {
      context.handle(
        _failureStatusMeta,
        failureStatus.isAcceptableOrUnknown(
          data['failure_status']!,
          _failureStatusMeta,
        ),
      );
    }
    if (data.containsKey('retryable')) {
      context.handle(
        _retryableMeta,
        retryable.isAcceptableOrUnknown(data['retryable']!, _retryableMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, orderId};
  @override
  LocalReceiptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LocalReceiptRow(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      orderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}order_id'],
      )!,
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation_id'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      needsReview: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}needs_review'],
      )!,
      failureStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}failure_status'],
      ),
      retryable: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}retryable'],
      )!,
    );
  }

  @override
  $LocalReceiptsTable createAlias(String alias) {
    return $LocalReceiptsTable(attachedDatabase, alias);
  }
}

class LocalReceiptRow extends DataClass implements Insertable<LocalReceiptRow> {
  final String ownerScope;
  final String orderId;
  final String operationId;
  final String snapshot;
  final String payload;
  final bool needsReview;
  final int? failureStatus;
  final bool retryable;
  const LocalReceiptRow({
    required this.ownerScope,
    required this.orderId,
    required this.operationId,
    required this.snapshot,
    required this.payload,
    required this.needsReview,
    this.failureStatus,
    required this.retryable,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['order_id'] = Variable<String>(orderId);
    map['operation_id'] = Variable<String>(operationId);
    map['snapshot'] = Variable<String>(snapshot);
    map['payload'] = Variable<String>(payload);
    map['needs_review'] = Variable<bool>(needsReview);
    if (!nullToAbsent || failureStatus != null) {
      map['failure_status'] = Variable<int>(failureStatus);
    }
    map['retryable'] = Variable<bool>(retryable);
    return map;
  }

  LocalReceiptsCompanion toCompanion(bool nullToAbsent) {
    return LocalReceiptsCompanion(
      ownerScope: Value(ownerScope),
      orderId: Value(orderId),
      operationId: Value(operationId),
      snapshot: Value(snapshot),
      payload: Value(payload),
      needsReview: Value(needsReview),
      failureStatus: failureStatus == null && nullToAbsent
          ? const Value.absent()
          : Value(failureStatus),
      retryable: Value(retryable),
    );
  }

  factory LocalReceiptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LocalReceiptRow(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      orderId: serializer.fromJson<String>(json['orderId']),
      operationId: serializer.fromJson<String>(json['operationId']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      payload: serializer.fromJson<String>(json['payload']),
      needsReview: serializer.fromJson<bool>(json['needsReview']),
      failureStatus: serializer.fromJson<int?>(json['failureStatus']),
      retryable: serializer.fromJson<bool>(json['retryable']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'orderId': serializer.toJson<String>(orderId),
      'operationId': serializer.toJson<String>(operationId),
      'snapshot': serializer.toJson<String>(snapshot),
      'payload': serializer.toJson<String>(payload),
      'needsReview': serializer.toJson<bool>(needsReview),
      'failureStatus': serializer.toJson<int?>(failureStatus),
      'retryable': serializer.toJson<bool>(retryable),
    };
  }

  LocalReceiptRow copyWith({
    String? ownerScope,
    String? orderId,
    String? operationId,
    String? snapshot,
    String? payload,
    bool? needsReview,
    Value<int?> failureStatus = const Value.absent(),
    bool? retryable,
  }) => LocalReceiptRow(
    ownerScope: ownerScope ?? this.ownerScope,
    orderId: orderId ?? this.orderId,
    operationId: operationId ?? this.operationId,
    snapshot: snapshot ?? this.snapshot,
    payload: payload ?? this.payload,
    needsReview: needsReview ?? this.needsReview,
    failureStatus: failureStatus.present
        ? failureStatus.value
        : this.failureStatus,
    retryable: retryable ?? this.retryable,
  );
  LocalReceiptRow copyWithCompanion(LocalReceiptsCompanion data) {
    return LocalReceiptRow(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      orderId: data.orderId.present ? data.orderId.value : this.orderId,
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      payload: data.payload.present ? data.payload.value : this.payload,
      needsReview: data.needsReview.present
          ? data.needsReview.value
          : this.needsReview,
      failureStatus: data.failureStatus.present
          ? data.failureStatus.value
          : this.failureStatus,
      retryable: data.retryable.present ? data.retryable.value : this.retryable,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LocalReceiptRow(')
          ..write('ownerScope: $ownerScope, ')
          ..write('orderId: $orderId, ')
          ..write('operationId: $operationId, ')
          ..write('snapshot: $snapshot, ')
          ..write('payload: $payload, ')
          ..write('needsReview: $needsReview, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerScope,
    orderId,
    operationId,
    snapshot,
    payload,
    needsReview,
    failureStatus,
    retryable,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalReceiptRow &&
          other.ownerScope == this.ownerScope &&
          other.orderId == this.orderId &&
          other.operationId == this.operationId &&
          other.snapshot == this.snapshot &&
          other.payload == this.payload &&
          other.needsReview == this.needsReview &&
          other.failureStatus == this.failureStatus &&
          other.retryable == this.retryable);
}

class LocalReceiptsCompanion extends UpdateCompanion<LocalReceiptRow> {
  final Value<String> ownerScope;
  final Value<String> orderId;
  final Value<String> operationId;
  final Value<String> snapshot;
  final Value<String> payload;
  final Value<bool> needsReview;
  final Value<int?> failureStatus;
  final Value<bool> retryable;
  final Value<int> rowid;
  const LocalReceiptsCompanion({
    this.ownerScope = const Value.absent(),
    this.orderId = const Value.absent(),
    this.operationId = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.payload = const Value.absent(),
    this.needsReview = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LocalReceiptsCompanion.insert({
    required String ownerScope,
    required String orderId,
    required String operationId,
    required String snapshot,
    required String payload,
    this.needsReview = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       orderId = Value(orderId),
       operationId = Value(operationId),
       snapshot = Value(snapshot),
       payload = Value(payload);
  static Insertable<LocalReceiptRow> custom({
    Expression<String>? ownerScope,
    Expression<String>? orderId,
    Expression<String>? operationId,
    Expression<String>? snapshot,
    Expression<String>? payload,
    Expression<bool>? needsReview,
    Expression<int>? failureStatus,
    Expression<bool>? retryable,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (orderId != null) 'order_id': orderId,
      if (operationId != null) 'operation_id': operationId,
      if (snapshot != null) 'snapshot': snapshot,
      if (payload != null) 'payload': payload,
      if (needsReview != null) 'needs_review': needsReview,
      if (failureStatus != null) 'failure_status': failureStatus,
      if (retryable != null) 'retryable': retryable,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LocalReceiptsCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? orderId,
    Value<String>? operationId,
    Value<String>? snapshot,
    Value<String>? payload,
    Value<bool>? needsReview,
    Value<int?>? failureStatus,
    Value<bool>? retryable,
    Value<int>? rowid,
  }) {
    return LocalReceiptsCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      orderId: orderId ?? this.orderId,
      operationId: operationId ?? this.operationId,
      snapshot: snapshot ?? this.snapshot,
      payload: payload ?? this.payload,
      needsReview: needsReview ?? this.needsReview,
      failureStatus: failureStatus ?? this.failureStatus,
      retryable: retryable ?? this.retryable,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (orderId.present) {
      map['order_id'] = Variable<String>(orderId.value);
    }
    if (operationId.present) {
      map['operation_id'] = Variable<String>(operationId.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (needsReview.present) {
      map['needs_review'] = Variable<bool>(needsReview.value);
    }
    if (failureStatus.present) {
      map['failure_status'] = Variable<int>(failureStatus.value);
    }
    if (retryable.present) {
      map['retryable'] = Variable<bool>(retryable.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LocalReceiptsCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('orderId: $orderId, ')
          ..write('operationId: $operationId, ')
          ..write('snapshot: $snapshot, ')
          ..write('payload: $payload, ')
          ..write('needsReview: $needsReview, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SyncedReceiptsTable extends SyncedReceipts
    with TableInfo<$SyncedReceiptsTable, SyncedReceipt> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SyncedReceiptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  @override
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _acknowledgmentMeta = const VerificationMeta(
    'acknowledgment',
  );
  @override
  late final GeneratedColumn<String> acknowledgment = GeneratedColumn<String>(
    'acknowledgment',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    operationId,
    ownerScope,
    snapshot,
    payload,
    acknowledgment,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'synced_receipts';
  @override
  VerificationContext validateIntegrity(
    Insertable<SyncedReceipt> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('operation_id')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operation_id']!,
          _operationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_operationIdMeta);
    }
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('acknowledgment')) {
      context.handle(
        _acknowledgmentMeta,
        acknowledgment.isAcceptableOrUnknown(
          data['acknowledgment']!,
          _acknowledgmentMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_acknowledgmentMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {operationId};
  @override
  SyncedReceipt map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SyncedReceipt(
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation_id'],
      )!,
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      acknowledgment: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}acknowledgment'],
      )!,
    );
  }

  @override
  $SyncedReceiptsTable createAlias(String alias) {
    return $SyncedReceiptsTable(attachedDatabase, alias);
  }
}

class SyncedReceipt extends DataClass implements Insertable<SyncedReceipt> {
  final String operationId;
  final String ownerScope;
  final String snapshot;
  final String payload;
  final String acknowledgment;
  const SyncedReceipt({
    required this.operationId,
    required this.ownerScope,
    required this.snapshot,
    required this.payload,
    required this.acknowledgment,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['operation_id'] = Variable<String>(operationId);
    map['owner_scope'] = Variable<String>(ownerScope);
    map['snapshot'] = Variable<String>(snapshot);
    map['payload'] = Variable<String>(payload);
    map['acknowledgment'] = Variable<String>(acknowledgment);
    return map;
  }

  SyncedReceiptsCompanion toCompanion(bool nullToAbsent) {
    return SyncedReceiptsCompanion(
      operationId: Value(operationId),
      ownerScope: Value(ownerScope),
      snapshot: Value(snapshot),
      payload: Value(payload),
      acknowledgment: Value(acknowledgment),
    );
  }

  factory SyncedReceipt.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SyncedReceipt(
      operationId: serializer.fromJson<String>(json['operationId']),
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      payload: serializer.fromJson<String>(json['payload']),
      acknowledgment: serializer.fromJson<String>(json['acknowledgment']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'operationId': serializer.toJson<String>(operationId),
      'ownerScope': serializer.toJson<String>(ownerScope),
      'snapshot': serializer.toJson<String>(snapshot),
      'payload': serializer.toJson<String>(payload),
      'acknowledgment': serializer.toJson<String>(acknowledgment),
    };
  }

  SyncedReceipt copyWith({
    String? operationId,
    String? ownerScope,
    String? snapshot,
    String? payload,
    String? acknowledgment,
  }) => SyncedReceipt(
    operationId: operationId ?? this.operationId,
    ownerScope: ownerScope ?? this.ownerScope,
    snapshot: snapshot ?? this.snapshot,
    payload: payload ?? this.payload,
    acknowledgment: acknowledgment ?? this.acknowledgment,
  );
  SyncedReceipt copyWithCompanion(SyncedReceiptsCompanion data) {
    return SyncedReceipt(
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      payload: data.payload.present ? data.payload.value : this.payload,
      acknowledgment: data.acknowledgment.present
          ? data.acknowledgment.value
          : this.acknowledgment,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SyncedReceipt(')
          ..write('operationId: $operationId, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('snapshot: $snapshot, ')
          ..write('payload: $payload, ')
          ..write('acknowledgment: $acknowledgment')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(operationId, ownerScope, snapshot, payload, acknowledgment);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SyncedReceipt &&
          other.operationId == this.operationId &&
          other.ownerScope == this.ownerScope &&
          other.snapshot == this.snapshot &&
          other.payload == this.payload &&
          other.acknowledgment == this.acknowledgment);
}

class SyncedReceiptsCompanion extends UpdateCompanion<SyncedReceipt> {
  final Value<String> operationId;
  final Value<String> ownerScope;
  final Value<String> snapshot;
  final Value<String> payload;
  final Value<String> acknowledgment;
  final Value<int> rowid;
  const SyncedReceiptsCompanion({
    this.operationId = const Value.absent(),
    this.ownerScope = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.payload = const Value.absent(),
    this.acknowledgment = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SyncedReceiptsCompanion.insert({
    required String operationId,
    required String ownerScope,
    required String snapshot,
    required String payload,
    required String acknowledgment,
    this.rowid = const Value.absent(),
  }) : operationId = Value(operationId),
       ownerScope = Value(ownerScope),
       snapshot = Value(snapshot),
       payload = Value(payload),
       acknowledgment = Value(acknowledgment);
  static Insertable<SyncedReceipt> custom({
    Expression<String>? operationId,
    Expression<String>? ownerScope,
    Expression<String>? snapshot,
    Expression<String>? payload,
    Expression<String>? acknowledgment,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (operationId != null) 'operation_id': operationId,
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (snapshot != null) 'snapshot': snapshot,
      if (payload != null) 'payload': payload,
      if (acknowledgment != null) 'acknowledgment': acknowledgment,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SyncedReceiptsCompanion copyWith({
    Value<String>? operationId,
    Value<String>? ownerScope,
    Value<String>? snapshot,
    Value<String>? payload,
    Value<String>? acknowledgment,
    Value<int>? rowid,
  }) {
    return SyncedReceiptsCompanion(
      operationId: operationId ?? this.operationId,
      ownerScope: ownerScope ?? this.ownerScope,
      snapshot: snapshot ?? this.snapshot,
      payload: payload ?? this.payload,
      acknowledgment: acknowledgment ?? this.acknowledgment,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (operationId.present) {
      map['operation_id'] = Variable<String>(operationId.value);
    }
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (acknowledgment.present) {
      map['acknowledgment'] = Variable<String>(acknowledgment.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SyncedReceiptsCompanion(')
          ..write('operationId: $operationId, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('snapshot: $snapshot, ')
          ..write('payload: $payload, ')
          ..write('acknowledgment: $acknowledgment, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReceivingCursorsTable extends ReceivingCursors
    with TableInfo<$ReceivingCursorsTable, ReceivingCursor> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReceivingCursorsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [scope, position, checkedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'receiving_cursors';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReceivingCursor> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope};
  @override
  ReceivingCursor map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReceivingCursor(
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $ReceivingCursorsTable createAlias(String alias) {
    return $ReceivingCursorsTable(attachedDatabase, alias);
  }
}

class ReceivingCursor extends DataClass implements Insertable<ReceivingCursor> {
  final String scope;
  final int position;
  final DateTime checkedAt;
  const ReceivingCursor({
    required this.scope,
    required this.position,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    map['position'] = Variable<int>(position);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  ReceivingCursorsCompanion toCompanion(bool nullToAbsent) {
    return ReceivingCursorsCompanion(
      scope: Value(scope),
      position: Value(position),
      checkedAt: Value(checkedAt),
    );
  }

  factory ReceivingCursor.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReceivingCursor(
      scope: serializer.fromJson<String>(json['scope']),
      position: serializer.fromJson<int>(json['position']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'position': serializer.toJson<int>(position),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  ReceivingCursor copyWith({
    String? scope,
    int? position,
    DateTime? checkedAt,
  }) => ReceivingCursor(
    scope: scope ?? this.scope,
    position: position ?? this.position,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  ReceivingCursor copyWithCompanion(ReceivingCursorsCompanion data) {
    return ReceivingCursor(
      scope: data.scope.present ? data.scope.value : this.scope,
      position: data.position.present ? data.position.value : this.position,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReceivingCursor(')
          ..write('scope: $scope, ')
          ..write('position: $position, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(scope, position, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReceivingCursor &&
          other.scope == this.scope &&
          other.position == this.position &&
          other.checkedAt == this.checkedAt);
}

class ReceivingCursorsCompanion extends UpdateCompanion<ReceivingCursor> {
  final Value<String> scope;
  final Value<int> position;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const ReceivingCursorsCompanion({
    this.scope = const Value.absent(),
    this.position = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReceivingCursorsCompanion.insert({
    required String scope,
    required int position,
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : scope = Value(scope),
       position = Value(position),
       checkedAt = Value(checkedAt);
  static Insertable<ReceivingCursor> custom({
    Expression<String>? scope,
    Expression<int>? position,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (position != null) 'position': position,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReceivingCursorsCompanion copyWith({
    Value<String>? scope,
    Value<int>? position,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return ReceivingCursorsCompanion(
      scope: scope ?? this.scope,
      position: position ?? this.position,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReceivingCursorsCompanion(')
          ..write('scope: $scope, ')
          ..write('position: $position, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReceiptPhotosTable extends ReceiptPhotos
    with TableInfo<$ReceiptPhotosTable, ReceiptPhoto> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReceiptPhotosTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  @override
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _orderLineIdMeta = const VerificationMeta(
    'orderLineId',
  );
  @override
  late final GeneratedColumn<String> orderLineId = GeneratedColumn<String>(
    'order_line_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _capturedAtMeta = const VerificationMeta(
    'capturedAt',
  );
  @override
  late final GeneratedColumn<DateTime> capturedAt = GeneratedColumn<DateTime>(
    'captured_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entityIdMeta = const VerificationMeta(
    'entityId',
  );
  @override
  late final GeneratedColumn<String> entityId = GeneratedColumn<String>(
    'entity_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reviewReceiptIdMeta = const VerificationMeta(
    'reviewReceiptId',
  );
  @override
  late final GeneratedColumn<String> reviewReceiptId = GeneratedColumn<String>(
    'review_receipt_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileIdMeta = const VerificationMeta('fileId');
  @override
  late final GeneratedColumn<String> fileId = GeneratedColumn<String>(
    'file_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _failureStatusMeta = const VerificationMeta(
    'failureStatus',
  );
  @override
  late final GeneratedColumn<int> failureStatus = GeneratedColumn<int>(
    'failure_status',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _retryableMeta = const VerificationMeta(
    'retryable',
  );
  @override
  late final GeneratedColumn<bool> retryable = GeneratedColumn<bool>(
    'retryable',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("retryable" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerScope,
    operationId,
    orderLineId,
    kind,
    capturedAt,
    entityId,
    reviewReceiptId,
    fileId,
    failureStatus,
    retryable,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'receipt_photos';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReceiptPhoto> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('operation_id')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operation_id']!,
          _operationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_operationIdMeta);
    }
    if (data.containsKey('order_line_id')) {
      context.handle(
        _orderLineIdMeta,
        orderLineId.isAcceptableOrUnknown(
          data['order_line_id']!,
          _orderLineIdMeta,
        ),
      );
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('captured_at')) {
      context.handle(
        _capturedAtMeta,
        capturedAt.isAcceptableOrUnknown(data['captured_at']!, _capturedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_capturedAtMeta);
    }
    if (data.containsKey('entity_id')) {
      context.handle(
        _entityIdMeta,
        entityId.isAcceptableOrUnknown(data['entity_id']!, _entityIdMeta),
      );
    }
    if (data.containsKey('review_receipt_id')) {
      context.handle(
        _reviewReceiptIdMeta,
        reviewReceiptId.isAcceptableOrUnknown(
          data['review_receipt_id']!,
          _reviewReceiptIdMeta,
        ),
      );
    }
    if (data.containsKey('file_id')) {
      context.handle(
        _fileIdMeta,
        fileId.isAcceptableOrUnknown(data['file_id']!, _fileIdMeta),
      );
    }
    if (data.containsKey('failure_status')) {
      context.handle(
        _failureStatusMeta,
        failureStatus.isAcceptableOrUnknown(
          data['failure_status']!,
          _failureStatusMeta,
        ),
      );
    }
    if (data.containsKey('retryable')) {
      context.handle(
        _retryableMeta,
        retryable.isAcceptableOrUnknown(data['retryable']!, _retryableMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ReceiptPhoto map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReceiptPhoto(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation_id'],
      )!,
      orderLineId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}order_line_id'],
      ),
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      capturedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}captured_at'],
      )!,
      entityId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entity_id'],
      ),
      reviewReceiptId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}review_receipt_id'],
      ),
      fileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_id'],
      ),
      failureStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}failure_status'],
      ),
      retryable: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}retryable'],
      )!,
    );
  }

  @override
  $ReceiptPhotosTable createAlias(String alias) {
    return $ReceiptPhotosTable(attachedDatabase, alias);
  }
}

class ReceiptPhoto extends DataClass implements Insertable<ReceiptPhoto> {
  final String id;
  final String ownerScope;
  final String operationId;
  final String? orderLineId;
  final String kind;
  final DateTime capturedAt;
  final String? entityId;
  final String? reviewReceiptId;
  final String? fileId;
  final int? failureStatus;
  final bool retryable;
  const ReceiptPhoto({
    required this.id,
    required this.ownerScope,
    required this.operationId,
    this.orderLineId,
    required this.kind,
    required this.capturedAt,
    this.entityId,
    this.reviewReceiptId,
    this.fileId,
    this.failureStatus,
    required this.retryable,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_scope'] = Variable<String>(ownerScope);
    map['operation_id'] = Variable<String>(operationId);
    if (!nullToAbsent || orderLineId != null) {
      map['order_line_id'] = Variable<String>(orderLineId);
    }
    map['kind'] = Variable<String>(kind);
    map['captured_at'] = Variable<DateTime>(capturedAt);
    if (!nullToAbsent || entityId != null) {
      map['entity_id'] = Variable<String>(entityId);
    }
    if (!nullToAbsent || reviewReceiptId != null) {
      map['review_receipt_id'] = Variable<String>(reviewReceiptId);
    }
    if (!nullToAbsent || fileId != null) {
      map['file_id'] = Variable<String>(fileId);
    }
    if (!nullToAbsent || failureStatus != null) {
      map['failure_status'] = Variable<int>(failureStatus);
    }
    map['retryable'] = Variable<bool>(retryable);
    return map;
  }

  ReceiptPhotosCompanion toCompanion(bool nullToAbsent) {
    return ReceiptPhotosCompanion(
      id: Value(id),
      ownerScope: Value(ownerScope),
      operationId: Value(operationId),
      orderLineId: orderLineId == null && nullToAbsent
          ? const Value.absent()
          : Value(orderLineId),
      kind: Value(kind),
      capturedAt: Value(capturedAt),
      entityId: entityId == null && nullToAbsent
          ? const Value.absent()
          : Value(entityId),
      reviewReceiptId: reviewReceiptId == null && nullToAbsent
          ? const Value.absent()
          : Value(reviewReceiptId),
      fileId: fileId == null && nullToAbsent
          ? const Value.absent()
          : Value(fileId),
      failureStatus: failureStatus == null && nullToAbsent
          ? const Value.absent()
          : Value(failureStatus),
      retryable: Value(retryable),
    );
  }

  factory ReceiptPhoto.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReceiptPhoto(
      id: serializer.fromJson<String>(json['id']),
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      operationId: serializer.fromJson<String>(json['operationId']),
      orderLineId: serializer.fromJson<String?>(json['orderLineId']),
      kind: serializer.fromJson<String>(json['kind']),
      capturedAt: serializer.fromJson<DateTime>(json['capturedAt']),
      entityId: serializer.fromJson<String?>(json['entityId']),
      reviewReceiptId: serializer.fromJson<String?>(json['reviewReceiptId']),
      fileId: serializer.fromJson<String?>(json['fileId']),
      failureStatus: serializer.fromJson<int?>(json['failureStatus']),
      retryable: serializer.fromJson<bool>(json['retryable']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerScope': serializer.toJson<String>(ownerScope),
      'operationId': serializer.toJson<String>(operationId),
      'orderLineId': serializer.toJson<String?>(orderLineId),
      'kind': serializer.toJson<String>(kind),
      'capturedAt': serializer.toJson<DateTime>(capturedAt),
      'entityId': serializer.toJson<String?>(entityId),
      'reviewReceiptId': serializer.toJson<String?>(reviewReceiptId),
      'fileId': serializer.toJson<String?>(fileId),
      'failureStatus': serializer.toJson<int?>(failureStatus),
      'retryable': serializer.toJson<bool>(retryable),
    };
  }

  ReceiptPhoto copyWith({
    String? id,
    String? ownerScope,
    String? operationId,
    Value<String?> orderLineId = const Value.absent(),
    String? kind,
    DateTime? capturedAt,
    Value<String?> entityId = const Value.absent(),
    Value<String?> reviewReceiptId = const Value.absent(),
    Value<String?> fileId = const Value.absent(),
    Value<int?> failureStatus = const Value.absent(),
    bool? retryable,
  }) => ReceiptPhoto(
    id: id ?? this.id,
    ownerScope: ownerScope ?? this.ownerScope,
    operationId: operationId ?? this.operationId,
    orderLineId: orderLineId.present ? orderLineId.value : this.orderLineId,
    kind: kind ?? this.kind,
    capturedAt: capturedAt ?? this.capturedAt,
    entityId: entityId.present ? entityId.value : this.entityId,
    reviewReceiptId: reviewReceiptId.present
        ? reviewReceiptId.value
        : this.reviewReceiptId,
    fileId: fileId.present ? fileId.value : this.fileId,
    failureStatus: failureStatus.present
        ? failureStatus.value
        : this.failureStatus,
    retryable: retryable ?? this.retryable,
  );
  ReceiptPhoto copyWithCompanion(ReceiptPhotosCompanion data) {
    return ReceiptPhoto(
      id: data.id.present ? data.id.value : this.id,
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      orderLineId: data.orderLineId.present
          ? data.orderLineId.value
          : this.orderLineId,
      kind: data.kind.present ? data.kind.value : this.kind,
      capturedAt: data.capturedAt.present
          ? data.capturedAt.value
          : this.capturedAt,
      entityId: data.entityId.present ? data.entityId.value : this.entityId,
      reviewReceiptId: data.reviewReceiptId.present
          ? data.reviewReceiptId.value
          : this.reviewReceiptId,
      fileId: data.fileId.present ? data.fileId.value : this.fileId,
      failureStatus: data.failureStatus.present
          ? data.failureStatus.value
          : this.failureStatus,
      retryable: data.retryable.present ? data.retryable.value : this.retryable,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptPhoto(')
          ..write('id: $id, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('operationId: $operationId, ')
          ..write('orderLineId: $orderLineId, ')
          ..write('kind: $kind, ')
          ..write('capturedAt: $capturedAt, ')
          ..write('entityId: $entityId, ')
          ..write('reviewReceiptId: $reviewReceiptId, ')
          ..write('fileId: $fileId, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    ownerScope,
    operationId,
    orderLineId,
    kind,
    capturedAt,
    entityId,
    reviewReceiptId,
    fileId,
    failureStatus,
    retryable,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReceiptPhoto &&
          other.id == this.id &&
          other.ownerScope == this.ownerScope &&
          other.operationId == this.operationId &&
          other.orderLineId == this.orderLineId &&
          other.kind == this.kind &&
          other.capturedAt == this.capturedAt &&
          other.entityId == this.entityId &&
          other.reviewReceiptId == this.reviewReceiptId &&
          other.fileId == this.fileId &&
          other.failureStatus == this.failureStatus &&
          other.retryable == this.retryable);
}

class ReceiptPhotosCompanion extends UpdateCompanion<ReceiptPhoto> {
  final Value<String> id;
  final Value<String> ownerScope;
  final Value<String> operationId;
  final Value<String?> orderLineId;
  final Value<String> kind;
  final Value<DateTime> capturedAt;
  final Value<String?> entityId;
  final Value<String?> reviewReceiptId;
  final Value<String?> fileId;
  final Value<int?> failureStatus;
  final Value<bool> retryable;
  final Value<int> rowid;
  const ReceiptPhotosCompanion({
    this.id = const Value.absent(),
    this.ownerScope = const Value.absent(),
    this.operationId = const Value.absent(),
    this.orderLineId = const Value.absent(),
    this.kind = const Value.absent(),
    this.capturedAt = const Value.absent(),
    this.entityId = const Value.absent(),
    this.reviewReceiptId = const Value.absent(),
    this.fileId = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReceiptPhotosCompanion.insert({
    required String id,
    required String ownerScope,
    required String operationId,
    this.orderLineId = const Value.absent(),
    required String kind,
    required DateTime capturedAt,
    this.entityId = const Value.absent(),
    this.reviewReceiptId = const Value.absent(),
    this.fileId = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerScope = Value(ownerScope),
       operationId = Value(operationId),
       kind = Value(kind),
       capturedAt = Value(capturedAt);
  static Insertable<ReceiptPhoto> custom({
    Expression<String>? id,
    Expression<String>? ownerScope,
    Expression<String>? operationId,
    Expression<String>? orderLineId,
    Expression<String>? kind,
    Expression<DateTime>? capturedAt,
    Expression<String>? entityId,
    Expression<String>? reviewReceiptId,
    Expression<String>? fileId,
    Expression<int>? failureStatus,
    Expression<bool>? retryable,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (operationId != null) 'operation_id': operationId,
      if (orderLineId != null) 'order_line_id': orderLineId,
      if (kind != null) 'kind': kind,
      if (capturedAt != null) 'captured_at': capturedAt,
      if (entityId != null) 'entity_id': entityId,
      if (reviewReceiptId != null) 'review_receipt_id': reviewReceiptId,
      if (fileId != null) 'file_id': fileId,
      if (failureStatus != null) 'failure_status': failureStatus,
      if (retryable != null) 'retryable': retryable,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReceiptPhotosCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerScope,
    Value<String>? operationId,
    Value<String?>? orderLineId,
    Value<String>? kind,
    Value<DateTime>? capturedAt,
    Value<String?>? entityId,
    Value<String?>? reviewReceiptId,
    Value<String?>? fileId,
    Value<int?>? failureStatus,
    Value<bool>? retryable,
    Value<int>? rowid,
  }) {
    return ReceiptPhotosCompanion(
      id: id ?? this.id,
      ownerScope: ownerScope ?? this.ownerScope,
      operationId: operationId ?? this.operationId,
      orderLineId: orderLineId ?? this.orderLineId,
      kind: kind ?? this.kind,
      capturedAt: capturedAt ?? this.capturedAt,
      entityId: entityId ?? this.entityId,
      reviewReceiptId: reviewReceiptId ?? this.reviewReceiptId,
      fileId: fileId ?? this.fileId,
      failureStatus: failureStatus ?? this.failureStatus,
      retryable: retryable ?? this.retryable,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (operationId.present) {
      map['operation_id'] = Variable<String>(operationId.value);
    }
    if (orderLineId.present) {
      map['order_line_id'] = Variable<String>(orderLineId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (capturedAt.present) {
      map['captured_at'] = Variable<DateTime>(capturedAt.value);
    }
    if (entityId.present) {
      map['entity_id'] = Variable<String>(entityId.value);
    }
    if (reviewReceiptId.present) {
      map['review_receipt_id'] = Variable<String>(reviewReceiptId.value);
    }
    if (fileId.present) {
      map['file_id'] = Variable<String>(fileId.value);
    }
    if (failureStatus.present) {
      map['failure_status'] = Variable<int>(failureStatus.value);
    }
    if (retryable.present) {
      map['retryable'] = Variable<bool>(retryable.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptPhotosCompanion(')
          ..write('id: $id, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('operationId: $operationId, ')
          ..write('orderLineId: $orderLineId, ')
          ..write('kind: $kind, ')
          ..write('capturedAt: $capturedAt, ')
          ..write('entityId: $entityId, ')
          ..write('reviewReceiptId: $reviewReceiptId, ')
          ..write('fileId: $fileId, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReceiptPhotoBytesTable extends ReceiptPhotoBytes
    with TableInfo<$ReceiptPhotoBytesTable, ReceiptPhotoByte> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReceiptPhotoBytesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _photoIdMeta = const VerificationMeta(
    'photoId',
  );
  @override
  late final GeneratedColumn<String> photoId = GeneratedColumn<String>(
    'photo_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jpegMeta = const VerificationMeta('jpeg');
  @override
  late final GeneratedColumn<Uint8List> jpeg = GeneratedColumn<Uint8List>(
    'jpeg',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [photoId, jpeg];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'receipt_photo_bytes';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReceiptPhotoByte> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('photo_id')) {
      context.handle(
        _photoIdMeta,
        photoId.isAcceptableOrUnknown(data['photo_id']!, _photoIdMeta),
      );
    } else if (isInserting) {
      context.missing(_photoIdMeta);
    }
    if (data.containsKey('jpeg')) {
      context.handle(
        _jpegMeta,
        jpeg.isAcceptableOrUnknown(data['jpeg']!, _jpegMeta),
      );
    } else if (isInserting) {
      context.missing(_jpegMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {photoId};
  @override
  ReceiptPhotoByte map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReceiptPhotoByte(
      photoId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}photo_id'],
      )!,
      jpeg: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}jpeg'],
      )!,
    );
  }

  @override
  $ReceiptPhotoBytesTable createAlias(String alias) {
    return $ReceiptPhotoBytesTable(attachedDatabase, alias);
  }
}

class ReceiptPhotoByte extends DataClass
    implements Insertable<ReceiptPhotoByte> {
  final String photoId;
  final Uint8List jpeg;
  const ReceiptPhotoByte({required this.photoId, required this.jpeg});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['photo_id'] = Variable<String>(photoId);
    map['jpeg'] = Variable<Uint8List>(jpeg);
    return map;
  }

  ReceiptPhotoBytesCompanion toCompanion(bool nullToAbsent) {
    return ReceiptPhotoBytesCompanion(
      photoId: Value(photoId),
      jpeg: Value(jpeg),
    );
  }

  factory ReceiptPhotoByte.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReceiptPhotoByte(
      photoId: serializer.fromJson<String>(json['photoId']),
      jpeg: serializer.fromJson<Uint8List>(json['jpeg']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'photoId': serializer.toJson<String>(photoId),
      'jpeg': serializer.toJson<Uint8List>(jpeg),
    };
  }

  ReceiptPhotoByte copyWith({String? photoId, Uint8List? jpeg}) =>
      ReceiptPhotoByte(
        photoId: photoId ?? this.photoId,
        jpeg: jpeg ?? this.jpeg,
      );
  ReceiptPhotoByte copyWithCompanion(ReceiptPhotoBytesCompanion data) {
    return ReceiptPhotoByte(
      photoId: data.photoId.present ? data.photoId.value : this.photoId,
      jpeg: data.jpeg.present ? data.jpeg.value : this.jpeg,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptPhotoByte(')
          ..write('photoId: $photoId, ')
          ..write('jpeg: $jpeg')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(photoId, $driftBlobEquality.hash(jpeg));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReceiptPhotoByte &&
          other.photoId == this.photoId &&
          $driftBlobEquality.equals(other.jpeg, this.jpeg));
}

class ReceiptPhotoBytesCompanion extends UpdateCompanion<ReceiptPhotoByte> {
  final Value<String> photoId;
  final Value<Uint8List> jpeg;
  final Value<int> rowid;
  const ReceiptPhotoBytesCompanion({
    this.photoId = const Value.absent(),
    this.jpeg = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReceiptPhotoBytesCompanion.insert({
    required String photoId,
    required Uint8List jpeg,
    this.rowid = const Value.absent(),
  }) : photoId = Value(photoId),
       jpeg = Value(jpeg);
  static Insertable<ReceiptPhotoByte> custom({
    Expression<String>? photoId,
    Expression<Uint8List>? jpeg,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (photoId != null) 'photo_id': photoId,
      if (jpeg != null) 'jpeg': jpeg,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReceiptPhotoBytesCompanion copyWith({
    Value<String>? photoId,
    Value<Uint8List>? jpeg,
    Value<int>? rowid,
  }) {
    return ReceiptPhotoBytesCompanion(
      photoId: photoId ?? this.photoId,
      jpeg: jpeg ?? this.jpeg,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (photoId.present) {
      map['photo_id'] = Variable<String>(photoId.value);
    }
    if (jpeg.present) {
      map['jpeg'] = Variable<Uint8List>(jpeg.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptPhotoBytesCompanion(')
          ..write('photoId: $photoId, ')
          ..write('jpeg: $jpeg, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DispatchStocksTable extends DispatchStocks
    with TableInfo<$DispatchStocksTable, DispatchStock> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DispatchStocksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [scope, snapshot];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dispatch_stocks';
  @override
  VerificationContext validateIntegrity(
    Insertable<DispatchStock> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope};
  @override
  DispatchStock map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DispatchStock(
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
    );
  }

  @override
  $DispatchStocksTable createAlias(String alias) {
    return $DispatchStocksTable(attachedDatabase, alias);
  }
}

class DispatchStock extends DataClass implements Insertable<DispatchStock> {
  final String scope;
  final String snapshot;
  const DispatchStock({required this.scope, required this.snapshot});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    map['snapshot'] = Variable<String>(snapshot);
    return map;
  }

  DispatchStocksCompanion toCompanion(bool nullToAbsent) {
    return DispatchStocksCompanion(
      scope: Value(scope),
      snapshot: Value(snapshot),
    );
  }

  factory DispatchStock.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DispatchStock(
      scope: serializer.fromJson<String>(json['scope']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'snapshot': serializer.toJson<String>(snapshot),
    };
  }

  DispatchStock copyWith({String? scope, String? snapshot}) => DispatchStock(
    scope: scope ?? this.scope,
    snapshot: snapshot ?? this.snapshot,
  );
  DispatchStock copyWithCompanion(DispatchStocksCompanion data) {
    return DispatchStock(
      scope: data.scope.present ? data.scope.value : this.scope,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DispatchStock(')
          ..write('scope: $scope, ')
          ..write('snapshot: $snapshot')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(scope, snapshot);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DispatchStock &&
          other.scope == this.scope &&
          other.snapshot == this.snapshot);
}

class DispatchStocksCompanion extends UpdateCompanion<DispatchStock> {
  final Value<String> scope;
  final Value<String> snapshot;
  final Value<int> rowid;
  const DispatchStocksCompanion({
    this.scope = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DispatchStocksCompanion.insert({
    required String scope,
    required String snapshot,
    this.rowid = const Value.absent(),
  }) : scope = Value(scope),
       snapshot = Value(snapshot);
  static Insertable<DispatchStock> custom({
    Expression<String>? scope,
    Expression<String>? snapshot,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (snapshot != null) 'snapshot': snapshot,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DispatchStocksCompanion copyWith({
    Value<String>? scope,
    Value<String>? snapshot,
    Value<int>? rowid,
  }) {
    return DispatchStocksCompanion(
      scope: scope ?? this.scope,
      snapshot: snapshot ?? this.snapshot,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DispatchStocksCompanion(')
          ..write('scope: $scope, ')
          ..write('snapshot: $snapshot, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $StockAgeCacheTable extends StockAgeCache
    with TableInfo<$StockAgeCacheTable, StockAgeCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StockAgeCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _scopeMeta = const VerificationMeta('scope');
  @override
  late final GeneratedColumn<String> scope = GeneratedColumn<String>(
    'scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [scope, snapshot, checkedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stock_age_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<StockAgeCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('scope')) {
      context.handle(
        _scopeMeta,
        scope.isAcceptableOrUnknown(data['scope']!, _scopeMeta),
      );
    } else if (isInserting) {
      context.missing(_scopeMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {scope};
  @override
  StockAgeCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StockAgeCacheData(
      scope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}scope'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $StockAgeCacheTable createAlias(String alias) {
    return $StockAgeCacheTable(attachedDatabase, alias);
  }
}

class StockAgeCacheData extends DataClass
    implements Insertable<StockAgeCacheData> {
  final String scope;
  final String snapshot;
  final DateTime checkedAt;
  const StockAgeCacheData({
    required this.scope,
    required this.snapshot,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['scope'] = Variable<String>(scope);
    map['snapshot'] = Variable<String>(snapshot);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  StockAgeCacheCompanion toCompanion(bool nullToAbsent) {
    return StockAgeCacheCompanion(
      scope: Value(scope),
      snapshot: Value(snapshot),
      checkedAt: Value(checkedAt),
    );
  }

  factory StockAgeCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StockAgeCacheData(
      scope: serializer.fromJson<String>(json['scope']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'scope': serializer.toJson<String>(scope),
      'snapshot': serializer.toJson<String>(snapshot),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  StockAgeCacheData copyWith({
    String? scope,
    String? snapshot,
    DateTime? checkedAt,
  }) => StockAgeCacheData(
    scope: scope ?? this.scope,
    snapshot: snapshot ?? this.snapshot,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  StockAgeCacheData copyWithCompanion(StockAgeCacheCompanion data) {
    return StockAgeCacheData(
      scope: data.scope.present ? data.scope.value : this.scope,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StockAgeCacheData(')
          ..write('scope: $scope, ')
          ..write('snapshot: $snapshot, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(scope, snapshot, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StockAgeCacheData &&
          other.scope == this.scope &&
          other.snapshot == this.snapshot &&
          other.checkedAt == this.checkedAt);
}

class StockAgeCacheCompanion extends UpdateCompanion<StockAgeCacheData> {
  final Value<String> scope;
  final Value<String> snapshot;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const StockAgeCacheCompanion({
    this.scope = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StockAgeCacheCompanion.insert({
    required String scope,
    required String snapshot,
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : scope = Value(scope),
       snapshot = Value(snapshot),
       checkedAt = Value(checkedAt);
  static Insertable<StockAgeCacheData> custom({
    Expression<String>? scope,
    Expression<String>? snapshot,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (scope != null) 'scope': scope,
      if (snapshot != null) 'snapshot': snapshot,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StockAgeCacheCompanion copyWith({
    Value<String>? scope,
    Value<String>? snapshot,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return StockAgeCacheCompanion(
      scope: scope ?? this.scope,
      snapshot: snapshot ?? this.snapshot,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (scope.present) {
      map['scope'] = Variable<String>(scope.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StockAgeCacheCompanion(')
          ..write('scope: $scope, ')
          ..write('snapshot: $snapshot, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DispatchDraftsTable extends DispatchDrafts
    with TableInfo<$DispatchDraftsTable, DispatchDraftRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DispatchDraftsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _operationIdMeta = const VerificationMeta(
    'operationId',
  );
  @override
  late final GeneratedColumn<String> operationId = GeneratedColumn<String>(
    'operation_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _requestMeta = const VerificationMeta(
    'request',
  );
  @override
  late final GeneratedColumn<String> request = GeneratedColumn<String>(
    'request',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _acknowledgmentMeta = const VerificationMeta(
    'acknowledgment',
  );
  @override
  late final GeneratedColumn<String> acknowledgment = GeneratedColumn<String>(
    'acknowledgment',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    snapshot,
    operationId,
    request,
    acknowledgment,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'dispatch_drafts';
  @override
  VerificationContext validateIntegrity(
    Insertable<DispatchDraftRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    if (data.containsKey('operation_id')) {
      context.handle(
        _operationIdMeta,
        operationId.isAcceptableOrUnknown(
          data['operation_id']!,
          _operationIdMeta,
        ),
      );
    }
    if (data.containsKey('request')) {
      context.handle(
        _requestMeta,
        request.isAcceptableOrUnknown(data['request']!, _requestMeta),
      );
    }
    if (data.containsKey('acknowledgment')) {
      context.handle(
        _acknowledgmentMeta,
        acknowledgment.isAcceptableOrUnknown(
          data['acknowledgment']!,
          _acknowledgmentMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope};
  @override
  DispatchDraftRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DispatchDraftRow(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
      operationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}operation_id'],
      ),
      request: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}request'],
      ),
      acknowledgment: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}acknowledgment'],
      ),
    );
  }

  @override
  $DispatchDraftsTable createAlias(String alias) {
    return $DispatchDraftsTable(attachedDatabase, alias);
  }
}

class DispatchDraftRow extends DataClass
    implements Insertable<DispatchDraftRow> {
  final String ownerScope;
  final String snapshot;
  final String? operationId;
  final String? request;
  final String? acknowledgment;
  const DispatchDraftRow({
    required this.ownerScope,
    required this.snapshot,
    this.operationId,
    this.request,
    this.acknowledgment,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['snapshot'] = Variable<String>(snapshot);
    if (!nullToAbsent || operationId != null) {
      map['operation_id'] = Variable<String>(operationId);
    }
    if (!nullToAbsent || request != null) {
      map['request'] = Variable<String>(request);
    }
    if (!nullToAbsent || acknowledgment != null) {
      map['acknowledgment'] = Variable<String>(acknowledgment);
    }
    return map;
  }

  DispatchDraftsCompanion toCompanion(bool nullToAbsent) {
    return DispatchDraftsCompanion(
      ownerScope: Value(ownerScope),
      snapshot: Value(snapshot),
      operationId: operationId == null && nullToAbsent
          ? const Value.absent()
          : Value(operationId),
      request: request == null && nullToAbsent
          ? const Value.absent()
          : Value(request),
      acknowledgment: acknowledgment == null && nullToAbsent
          ? const Value.absent()
          : Value(acknowledgment),
    );
  }

  factory DispatchDraftRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DispatchDraftRow(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
      operationId: serializer.fromJson<String?>(json['operationId']),
      request: serializer.fromJson<String?>(json['request']),
      acknowledgment: serializer.fromJson<String?>(json['acknowledgment']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'snapshot': serializer.toJson<String>(snapshot),
      'operationId': serializer.toJson<String?>(operationId),
      'request': serializer.toJson<String?>(request),
      'acknowledgment': serializer.toJson<String?>(acknowledgment),
    };
  }

  DispatchDraftRow copyWith({
    String? ownerScope,
    String? snapshot,
    Value<String?> operationId = const Value.absent(),
    Value<String?> request = const Value.absent(),
    Value<String?> acknowledgment = const Value.absent(),
  }) => DispatchDraftRow(
    ownerScope: ownerScope ?? this.ownerScope,
    snapshot: snapshot ?? this.snapshot,
    operationId: operationId.present ? operationId.value : this.operationId,
    request: request.present ? request.value : this.request,
    acknowledgment: acknowledgment.present
        ? acknowledgment.value
        : this.acknowledgment,
  );
  DispatchDraftRow copyWithCompanion(DispatchDraftsCompanion data) {
    return DispatchDraftRow(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
      operationId: data.operationId.present
          ? data.operationId.value
          : this.operationId,
      request: data.request.present ? data.request.value : this.request,
      acknowledgment: data.acknowledgment.present
          ? data.acknowledgment.value
          : this.acknowledgment,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DispatchDraftRow(')
          ..write('ownerScope: $ownerScope, ')
          ..write('snapshot: $snapshot, ')
          ..write('operationId: $operationId, ')
          ..write('request: $request, ')
          ..write('acknowledgment: $acknowledgment')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerScope, snapshot, operationId, request, acknowledgment);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DispatchDraftRow &&
          other.ownerScope == this.ownerScope &&
          other.snapshot == this.snapshot &&
          other.operationId == this.operationId &&
          other.request == this.request &&
          other.acknowledgment == this.acknowledgment);
}

class DispatchDraftsCompanion extends UpdateCompanion<DispatchDraftRow> {
  final Value<String> ownerScope;
  final Value<String> snapshot;
  final Value<String?> operationId;
  final Value<String?> request;
  final Value<String?> acknowledgment;
  final Value<int> rowid;
  const DispatchDraftsCompanion({
    this.ownerScope = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.operationId = const Value.absent(),
    this.request = const Value.absent(),
    this.acknowledgment = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DispatchDraftsCompanion.insert({
    required String ownerScope,
    required String snapshot,
    this.operationId = const Value.absent(),
    this.request = const Value.absent(),
    this.acknowledgment = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       snapshot = Value(snapshot);
  static Insertable<DispatchDraftRow> custom({
    Expression<String>? ownerScope,
    Expression<String>? snapshot,
    Expression<String>? operationId,
    Expression<String>? request,
    Expression<String>? acknowledgment,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (snapshot != null) 'snapshot': snapshot,
      if (operationId != null) 'operation_id': operationId,
      if (request != null) 'request': request,
      if (acknowledgment != null) 'acknowledgment': acknowledgment,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DispatchDraftsCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? snapshot,
    Value<String?>? operationId,
    Value<String?>? request,
    Value<String?>? acknowledgment,
    Value<int>? rowid,
  }) {
    return DispatchDraftsCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      snapshot: snapshot ?? this.snapshot,
      operationId: operationId ?? this.operationId,
      request: request ?? this.request,
      acknowledgment: acknowledgment ?? this.acknowledgment,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (operationId.present) {
      map['operation_id'] = Variable<String>(operationId.value);
    }
    if (request.present) {
      map['request'] = Variable<String>(request.value);
    }
    if (acknowledgment.present) {
      map['acknowledgment'] = Variable<String>(acknowledgment.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DispatchDraftsCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('snapshot: $snapshot, ')
          ..write('operationId: $operationId, ')
          ..write('request: $request, ')
          ..write('acknowledgment: $acknowledgment, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeliveryNotesTable extends DeliveryNotes
    with TableInfo<$DeliveryNotesTable, DeliveryNote> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeliveryNotesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _capturedAtMeta = const VerificationMeta(
    'capturedAt',
  );
  @override
  late final GeneratedColumn<DateTime> capturedAt = GeneratedColumn<DateTime>(
    'captured_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fileIdMeta = const VerificationMeta('fileId');
  @override
  late final GeneratedColumn<String> fileId = GeneratedColumn<String>(
    'file_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _failureStatusMeta = const VerificationMeta(
    'failureStatus',
  );
  @override
  late final GeneratedColumn<int> failureStatus = GeneratedColumn<int>(
    'failure_status',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _retryableMeta = const VerificationMeta(
    'retryable',
  );
  @override
  late final GeneratedColumn<bool> retryable = GeneratedColumn<bool>(
    'retryable',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("retryable" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    ownerScope,
    capturedAt,
    fileId,
    failureStatus,
    retryable,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'delivery_notes';
  @override
  VerificationContext validateIntegrity(
    Insertable<DeliveryNote> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('captured_at')) {
      context.handle(
        _capturedAtMeta,
        capturedAt.isAcceptableOrUnknown(data['captured_at']!, _capturedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_capturedAtMeta);
    }
    if (data.containsKey('file_id')) {
      context.handle(
        _fileIdMeta,
        fileId.isAcceptableOrUnknown(data['file_id']!, _fileIdMeta),
      );
    }
    if (data.containsKey('failure_status')) {
      context.handle(
        _failureStatusMeta,
        failureStatus.isAcceptableOrUnknown(
          data['failure_status']!,
          _failureStatusMeta,
        ),
      );
    }
    if (data.containsKey('retryable')) {
      context.handle(
        _retryableMeta,
        retryable.isAcceptableOrUnknown(data['retryable']!, _retryableMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DeliveryNote map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeliveryNote(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      capturedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}captured_at'],
      )!,
      fileId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_id'],
      ),
      failureStatus: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}failure_status'],
      ),
      retryable: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}retryable'],
      )!,
    );
  }

  @override
  $DeliveryNotesTable createAlias(String alias) {
    return $DeliveryNotesTable(attachedDatabase, alias);
  }
}

class DeliveryNote extends DataClass implements Insertable<DeliveryNote> {
  final String id;
  final String ownerScope;
  final DateTime capturedAt;
  final String? fileId;
  final int? failureStatus;
  final bool retryable;
  const DeliveryNote({
    required this.id,
    required this.ownerScope,
    required this.capturedAt,
    this.fileId,
    this.failureStatus,
    required this.retryable,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['owner_scope'] = Variable<String>(ownerScope);
    map['captured_at'] = Variable<DateTime>(capturedAt);
    if (!nullToAbsent || fileId != null) {
      map['file_id'] = Variable<String>(fileId);
    }
    if (!nullToAbsent || failureStatus != null) {
      map['failure_status'] = Variable<int>(failureStatus);
    }
    map['retryable'] = Variable<bool>(retryable);
    return map;
  }

  DeliveryNotesCompanion toCompanion(bool nullToAbsent) {
    return DeliveryNotesCompanion(
      id: Value(id),
      ownerScope: Value(ownerScope),
      capturedAt: Value(capturedAt),
      fileId: fileId == null && nullToAbsent
          ? const Value.absent()
          : Value(fileId),
      failureStatus: failureStatus == null && nullToAbsent
          ? const Value.absent()
          : Value(failureStatus),
      retryable: Value(retryable),
    );
  }

  factory DeliveryNote.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeliveryNote(
      id: serializer.fromJson<String>(json['id']),
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      capturedAt: serializer.fromJson<DateTime>(json['capturedAt']),
      fileId: serializer.fromJson<String?>(json['fileId']),
      failureStatus: serializer.fromJson<int?>(json['failureStatus']),
      retryable: serializer.fromJson<bool>(json['retryable']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'ownerScope': serializer.toJson<String>(ownerScope),
      'capturedAt': serializer.toJson<DateTime>(capturedAt),
      'fileId': serializer.toJson<String?>(fileId),
      'failureStatus': serializer.toJson<int?>(failureStatus),
      'retryable': serializer.toJson<bool>(retryable),
    };
  }

  DeliveryNote copyWith({
    String? id,
    String? ownerScope,
    DateTime? capturedAt,
    Value<String?> fileId = const Value.absent(),
    Value<int?> failureStatus = const Value.absent(),
    bool? retryable,
  }) => DeliveryNote(
    id: id ?? this.id,
    ownerScope: ownerScope ?? this.ownerScope,
    capturedAt: capturedAt ?? this.capturedAt,
    fileId: fileId.present ? fileId.value : this.fileId,
    failureStatus: failureStatus.present
        ? failureStatus.value
        : this.failureStatus,
    retryable: retryable ?? this.retryable,
  );
  DeliveryNote copyWithCompanion(DeliveryNotesCompanion data) {
    return DeliveryNote(
      id: data.id.present ? data.id.value : this.id,
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      capturedAt: data.capturedAt.present
          ? data.capturedAt.value
          : this.capturedAt,
      fileId: data.fileId.present ? data.fileId.value : this.fileId,
      failureStatus: data.failureStatus.present
          ? data.failureStatus.value
          : this.failureStatus,
      retryable: data.retryable.present ? data.retryable.value : this.retryable,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryNote(')
          ..write('id: $id, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('capturedAt: $capturedAt, ')
          ..write('fileId: $fileId, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, ownerScope, capturedAt, fileId, failureStatus, retryable);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeliveryNote &&
          other.id == this.id &&
          other.ownerScope == this.ownerScope &&
          other.capturedAt == this.capturedAt &&
          other.fileId == this.fileId &&
          other.failureStatus == this.failureStatus &&
          other.retryable == this.retryable);
}

class DeliveryNotesCompanion extends UpdateCompanion<DeliveryNote> {
  final Value<String> id;
  final Value<String> ownerScope;
  final Value<DateTime> capturedAt;
  final Value<String?> fileId;
  final Value<int?> failureStatus;
  final Value<bool> retryable;
  final Value<int> rowid;
  const DeliveryNotesCompanion({
    this.id = const Value.absent(),
    this.ownerScope = const Value.absent(),
    this.capturedAt = const Value.absent(),
    this.fileId = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeliveryNotesCompanion.insert({
    required String id,
    required String ownerScope,
    required DateTime capturedAt,
    this.fileId = const Value.absent(),
    this.failureStatus = const Value.absent(),
    this.retryable = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       ownerScope = Value(ownerScope),
       capturedAt = Value(capturedAt);
  static Insertable<DeliveryNote> custom({
    Expression<String>? id,
    Expression<String>? ownerScope,
    Expression<DateTime>? capturedAt,
    Expression<String>? fileId,
    Expression<int>? failureStatus,
    Expression<bool>? retryable,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (capturedAt != null) 'captured_at': capturedAt,
      if (fileId != null) 'file_id': fileId,
      if (failureStatus != null) 'failure_status': failureStatus,
      if (retryable != null) 'retryable': retryable,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeliveryNotesCompanion copyWith({
    Value<String>? id,
    Value<String>? ownerScope,
    Value<DateTime>? capturedAt,
    Value<String?>? fileId,
    Value<int?>? failureStatus,
    Value<bool>? retryable,
    Value<int>? rowid,
  }) {
    return DeliveryNotesCompanion(
      id: id ?? this.id,
      ownerScope: ownerScope ?? this.ownerScope,
      capturedAt: capturedAt ?? this.capturedAt,
      fileId: fileId ?? this.fileId,
      failureStatus: failureStatus ?? this.failureStatus,
      retryable: retryable ?? this.retryable,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (capturedAt.present) {
      map['captured_at'] = Variable<DateTime>(capturedAt.value);
    }
    if (fileId.present) {
      map['file_id'] = Variable<String>(fileId.value);
    }
    if (failureStatus.present) {
      map['failure_status'] = Variable<int>(failureStatus.value);
    }
    if (retryable.present) {
      map['retryable'] = Variable<bool>(retryable.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryNotesCompanion(')
          ..write('id: $id, ')
          ..write('ownerScope: $ownerScope, ')
          ..write('capturedAt: $capturedAt, ')
          ..write('fileId: $fileId, ')
          ..write('failureStatus: $failureStatus, ')
          ..write('retryable: $retryable, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeliveryNoteBytesTable extends DeliveryNoteBytes
    with TableInfo<$DeliveryNoteBytesTable, DeliveryNoteByte> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeliveryNoteBytesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _noteIdMeta = const VerificationMeta('noteId');
  @override
  late final GeneratedColumn<String> noteId = GeneratedColumn<String>(
    'note_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _jpegMeta = const VerificationMeta('jpeg');
  @override
  late final GeneratedColumn<Uint8List> jpeg = GeneratedColumn<Uint8List>(
    'jpeg',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [noteId, jpeg];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'delivery_note_bytes';
  @override
  VerificationContext validateIntegrity(
    Insertable<DeliveryNoteByte> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('note_id')) {
      context.handle(
        _noteIdMeta,
        noteId.isAcceptableOrUnknown(data['note_id']!, _noteIdMeta),
      );
    } else if (isInserting) {
      context.missing(_noteIdMeta);
    }
    if (data.containsKey('jpeg')) {
      context.handle(
        _jpegMeta,
        jpeg.isAcceptableOrUnknown(data['jpeg']!, _jpegMeta),
      );
    } else if (isInserting) {
      context.missing(_jpegMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {noteId};
  @override
  DeliveryNoteByte map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeliveryNoteByte(
      noteId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}note_id'],
      )!,
      jpeg: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}jpeg'],
      )!,
    );
  }

  @override
  $DeliveryNoteBytesTable createAlias(String alias) {
    return $DeliveryNoteBytesTable(attachedDatabase, alias);
  }
}

class DeliveryNoteByte extends DataClass
    implements Insertable<DeliveryNoteByte> {
  final String noteId;
  final Uint8List jpeg;
  const DeliveryNoteByte({required this.noteId, required this.jpeg});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['note_id'] = Variable<String>(noteId);
    map['jpeg'] = Variable<Uint8List>(jpeg);
    return map;
  }

  DeliveryNoteBytesCompanion toCompanion(bool nullToAbsent) {
    return DeliveryNoteBytesCompanion(noteId: Value(noteId), jpeg: Value(jpeg));
  }

  factory DeliveryNoteByte.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeliveryNoteByte(
      noteId: serializer.fromJson<String>(json['noteId']),
      jpeg: serializer.fromJson<Uint8List>(json['jpeg']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'noteId': serializer.toJson<String>(noteId),
      'jpeg': serializer.toJson<Uint8List>(jpeg),
    };
  }

  DeliveryNoteByte copyWith({String? noteId, Uint8List? jpeg}) =>
      DeliveryNoteByte(noteId: noteId ?? this.noteId, jpeg: jpeg ?? this.jpeg);
  DeliveryNoteByte copyWithCompanion(DeliveryNoteBytesCompanion data) {
    return DeliveryNoteByte(
      noteId: data.noteId.present ? data.noteId.value : this.noteId,
      jpeg: data.jpeg.present ? data.jpeg.value : this.jpeg,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryNoteByte(')
          ..write('noteId: $noteId, ')
          ..write('jpeg: $jpeg')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(noteId, $driftBlobEquality.hash(jpeg));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeliveryNoteByte &&
          other.noteId == this.noteId &&
          $driftBlobEquality.equals(other.jpeg, this.jpeg));
}

class DeliveryNoteBytesCompanion extends UpdateCompanion<DeliveryNoteByte> {
  final Value<String> noteId;
  final Value<Uint8List> jpeg;
  final Value<int> rowid;
  const DeliveryNoteBytesCompanion({
    this.noteId = const Value.absent(),
    this.jpeg = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeliveryNoteBytesCompanion.insert({
    required String noteId,
    required Uint8List jpeg,
    this.rowid = const Value.absent(),
  }) : noteId = Value(noteId),
       jpeg = Value(jpeg);
  static Insertable<DeliveryNoteByte> custom({
    Expression<String>? noteId,
    Expression<Uint8List>? jpeg,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (noteId != null) 'note_id': noteId,
      if (jpeg != null) 'jpeg': jpeg,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeliveryNoteBytesCompanion copyWith({
    Value<String>? noteId,
    Value<Uint8List>? jpeg,
    Value<int>? rowid,
  }) {
    return DeliveryNoteBytesCompanion(
      noteId: noteId ?? this.noteId,
      jpeg: jpeg ?? this.jpeg,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (noteId.present) {
      map['note_id'] = Variable<String>(noteId.value);
    }
    if (jpeg.present) {
      map['jpeg'] = Variable<Uint8List>(jpeg.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryNoteBytesCompanion(')
          ..write('noteId: $noteId, ')
          ..write('jpeg: $jpeg, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfficeRepliesTable extends OfficeReplies
    with TableInfo<$OfficeRepliesTable, OfficeReplyRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfficeRepliesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reviewIdMeta = const VerificationMeta(
    'reviewId',
  );
  @override
  late final GeneratedColumn<String> reviewId = GeneratedColumn<String>(
    'review_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _issueIdMeta = const VerificationMeta(
    'issueId',
  );
  @override
  late final GeneratedColumn<String> issueId = GeneratedColumn<String>(
    'issue_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _revisionMeta = const VerificationMeta(
    'revision',
  );
  @override
  late final GeneratedColumn<int> revision = GeneratedColumn<int>(
    'revision',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _draftMeta = const VerificationMeta('draft');
  @override
  late final GeneratedColumn<String> draft = GeneratedColumn<String>(
    'draft',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _outgoingMeta = const VerificationMeta(
    'outgoing',
  );
  @override
  late final GeneratedColumn<String> outgoing = GeneratedColumn<String>(
    'outgoing',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _needsRebaseMeta = const VerificationMeta(
    'needsRebase',
  );
  @override
  late final GeneratedColumn<bool> needsRebase = GeneratedColumn<bool>(
    'needs_rebase',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("needs_rebase" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    reviewId,
    issueId,
    revision,
    draft,
    outgoing,
    needsRebase,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'office_replies';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfficeReplyRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('review_id')) {
      context.handle(
        _reviewIdMeta,
        reviewId.isAcceptableOrUnknown(data['review_id']!, _reviewIdMeta),
      );
    } else if (isInserting) {
      context.missing(_reviewIdMeta);
    }
    if (data.containsKey('issue_id')) {
      context.handle(
        _issueIdMeta,
        issueId.isAcceptableOrUnknown(data['issue_id']!, _issueIdMeta),
      );
    } else if (isInserting) {
      context.missing(_issueIdMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    } else if (isInserting) {
      context.missing(_revisionMeta);
    }
    if (data.containsKey('draft')) {
      context.handle(
        _draftMeta,
        draft.isAcceptableOrUnknown(data['draft']!, _draftMeta),
      );
    } else if (isInserting) {
      context.missing(_draftMeta);
    }
    if (data.containsKey('outgoing')) {
      context.handle(
        _outgoingMeta,
        outgoing.isAcceptableOrUnknown(data['outgoing']!, _outgoingMeta),
      );
    }
    if (data.containsKey('needs_rebase')) {
      context.handle(
        _needsRebaseMeta,
        needsRebase.isAcceptableOrUnknown(
          data['needs_rebase']!,
          _needsRebaseMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, reviewId, issueId};
  @override
  OfficeReplyRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfficeReplyRow(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      reviewId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}review_id'],
      )!,
      issueId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}issue_id'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}revision'],
      )!,
      draft: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}draft'],
      )!,
      outgoing: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}outgoing'],
      ),
      needsRebase: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}needs_rebase'],
      )!,
    );
  }

  @override
  $OfficeRepliesTable createAlias(String alias) {
    return $OfficeRepliesTable(attachedDatabase, alias);
  }
}

class OfficeReplyRow extends DataClass implements Insertable<OfficeReplyRow> {
  final String ownerScope;
  final String reviewId;
  final String issueId;
  final int revision;
  final String draft;
  final String? outgoing;
  final bool needsRebase;
  const OfficeReplyRow({
    required this.ownerScope,
    required this.reviewId,
    required this.issueId,
    required this.revision,
    required this.draft,
    this.outgoing,
    required this.needsRebase,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['review_id'] = Variable<String>(reviewId);
    map['issue_id'] = Variable<String>(issueId);
    map['revision'] = Variable<int>(revision);
    map['draft'] = Variable<String>(draft);
    if (!nullToAbsent || outgoing != null) {
      map['outgoing'] = Variable<String>(outgoing);
    }
    map['needs_rebase'] = Variable<bool>(needsRebase);
    return map;
  }

  OfficeRepliesCompanion toCompanion(bool nullToAbsent) {
    return OfficeRepliesCompanion(
      ownerScope: Value(ownerScope),
      reviewId: Value(reviewId),
      issueId: Value(issueId),
      revision: Value(revision),
      draft: Value(draft),
      outgoing: outgoing == null && nullToAbsent
          ? const Value.absent()
          : Value(outgoing),
      needsRebase: Value(needsRebase),
    );
  }

  factory OfficeReplyRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfficeReplyRow(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      reviewId: serializer.fromJson<String>(json['reviewId']),
      issueId: serializer.fromJson<String>(json['issueId']),
      revision: serializer.fromJson<int>(json['revision']),
      draft: serializer.fromJson<String>(json['draft']),
      outgoing: serializer.fromJson<String?>(json['outgoing']),
      needsRebase: serializer.fromJson<bool>(json['needsRebase']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'reviewId': serializer.toJson<String>(reviewId),
      'issueId': serializer.toJson<String>(issueId),
      'revision': serializer.toJson<int>(revision),
      'draft': serializer.toJson<String>(draft),
      'outgoing': serializer.toJson<String?>(outgoing),
      'needsRebase': serializer.toJson<bool>(needsRebase),
    };
  }

  OfficeReplyRow copyWith({
    String? ownerScope,
    String? reviewId,
    String? issueId,
    int? revision,
    String? draft,
    Value<String?> outgoing = const Value.absent(),
    bool? needsRebase,
  }) => OfficeReplyRow(
    ownerScope: ownerScope ?? this.ownerScope,
    reviewId: reviewId ?? this.reviewId,
    issueId: issueId ?? this.issueId,
    revision: revision ?? this.revision,
    draft: draft ?? this.draft,
    outgoing: outgoing.present ? outgoing.value : this.outgoing,
    needsRebase: needsRebase ?? this.needsRebase,
  );
  OfficeReplyRow copyWithCompanion(OfficeRepliesCompanion data) {
    return OfficeReplyRow(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      reviewId: data.reviewId.present ? data.reviewId.value : this.reviewId,
      issueId: data.issueId.present ? data.issueId.value : this.issueId,
      revision: data.revision.present ? data.revision.value : this.revision,
      draft: data.draft.present ? data.draft.value : this.draft,
      outgoing: data.outgoing.present ? data.outgoing.value : this.outgoing,
      needsRebase: data.needsRebase.present
          ? data.needsRebase.value
          : this.needsRebase,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfficeReplyRow(')
          ..write('ownerScope: $ownerScope, ')
          ..write('reviewId: $reviewId, ')
          ..write('issueId: $issueId, ')
          ..write('revision: $revision, ')
          ..write('draft: $draft, ')
          ..write('outgoing: $outgoing, ')
          ..write('needsRebase: $needsRebase')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    ownerScope,
    reviewId,
    issueId,
    revision,
    draft,
    outgoing,
    needsRebase,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfficeReplyRow &&
          other.ownerScope == this.ownerScope &&
          other.reviewId == this.reviewId &&
          other.issueId == this.issueId &&
          other.revision == this.revision &&
          other.draft == this.draft &&
          other.outgoing == this.outgoing &&
          other.needsRebase == this.needsRebase);
}

class OfficeRepliesCompanion extends UpdateCompanion<OfficeReplyRow> {
  final Value<String> ownerScope;
  final Value<String> reviewId;
  final Value<String> issueId;
  final Value<int> revision;
  final Value<String> draft;
  final Value<String?> outgoing;
  final Value<bool> needsRebase;
  final Value<int> rowid;
  const OfficeRepliesCompanion({
    this.ownerScope = const Value.absent(),
    this.reviewId = const Value.absent(),
    this.issueId = const Value.absent(),
    this.revision = const Value.absent(),
    this.draft = const Value.absent(),
    this.outgoing = const Value.absent(),
    this.needsRebase = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfficeRepliesCompanion.insert({
    required String ownerScope,
    required String reviewId,
    required String issueId,
    required int revision,
    required String draft,
    this.outgoing = const Value.absent(),
    this.needsRebase = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       reviewId = Value(reviewId),
       issueId = Value(issueId),
       revision = Value(revision),
       draft = Value(draft);
  static Insertable<OfficeReplyRow> custom({
    Expression<String>? ownerScope,
    Expression<String>? reviewId,
    Expression<String>? issueId,
    Expression<int>? revision,
    Expression<String>? draft,
    Expression<String>? outgoing,
    Expression<bool>? needsRebase,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (reviewId != null) 'review_id': reviewId,
      if (issueId != null) 'issue_id': issueId,
      if (revision != null) 'revision': revision,
      if (draft != null) 'draft': draft,
      if (outgoing != null) 'outgoing': outgoing,
      if (needsRebase != null) 'needs_rebase': needsRebase,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfficeRepliesCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? reviewId,
    Value<String>? issueId,
    Value<int>? revision,
    Value<String>? draft,
    Value<String?>? outgoing,
    Value<bool>? needsRebase,
    Value<int>? rowid,
  }) {
    return OfficeRepliesCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      reviewId: reviewId ?? this.reviewId,
      issueId: issueId ?? this.issueId,
      revision: revision ?? this.revision,
      draft: draft ?? this.draft,
      outgoing: outgoing ?? this.outgoing,
      needsRebase: needsRebase ?? this.needsRebase,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (reviewId.present) {
      map['review_id'] = Variable<String>(reviewId.value);
    }
    if (issueId.present) {
      map['issue_id'] = Variable<String>(issueId.value);
    }
    if (revision.present) {
      map['revision'] = Variable<int>(revision.value);
    }
    if (draft.present) {
      map['draft'] = Variable<String>(draft.value);
    }
    if (outgoing.present) {
      map['outgoing'] = Variable<String>(outgoing.value);
    }
    if (needsRebase.present) {
      map['needs_rebase'] = Variable<bool>(needsRebase.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfficeRepliesCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('reviewId: $reviewId, ')
          ..write('issueId: $issueId, ')
          ..write('revision: $revision, ')
          ..write('draft: $draft, ')
          ..write('outgoing: $outgoing, ')
          ..write('needsRebase: $needsRebase, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfficeInboxCacheTable extends OfficeInboxCache
    with TableInfo<$OfficeInboxCacheTable, OfficeInboxCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfficeInboxCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _snapshotMeta = const VerificationMeta(
    'snapshot',
  );
  @override
  late final GeneratedColumn<String> snapshot = GeneratedColumn<String>(
    'snapshot',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerScope, itemId, snapshot];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'office_inbox_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfficeInboxCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('snapshot')) {
      context.handle(
        _snapshotMeta,
        snapshot.isAcceptableOrUnknown(data['snapshot']!, _snapshotMeta),
      );
    } else if (isInserting) {
      context.missing(_snapshotMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, itemId};
  @override
  OfficeInboxCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfficeInboxCacheData(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      snapshot: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}snapshot'],
      )!,
    );
  }

  @override
  $OfficeInboxCacheTable createAlias(String alias) {
    return $OfficeInboxCacheTable(attachedDatabase, alias);
  }
}

class OfficeInboxCacheData extends DataClass
    implements Insertable<OfficeInboxCacheData> {
  final String ownerScope;
  final String itemId;
  final String snapshot;
  const OfficeInboxCacheData({
    required this.ownerScope,
    required this.itemId,
    required this.snapshot,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['item_id'] = Variable<String>(itemId);
    map['snapshot'] = Variable<String>(snapshot);
    return map;
  }

  OfficeInboxCacheCompanion toCompanion(bool nullToAbsent) {
    return OfficeInboxCacheCompanion(
      ownerScope: Value(ownerScope),
      itemId: Value(itemId),
      snapshot: Value(snapshot),
    );
  }

  factory OfficeInboxCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfficeInboxCacheData(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      itemId: serializer.fromJson<String>(json['itemId']),
      snapshot: serializer.fromJson<String>(json['snapshot']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'itemId': serializer.toJson<String>(itemId),
      'snapshot': serializer.toJson<String>(snapshot),
    };
  }

  OfficeInboxCacheData copyWith({
    String? ownerScope,
    String? itemId,
    String? snapshot,
  }) => OfficeInboxCacheData(
    ownerScope: ownerScope ?? this.ownerScope,
    itemId: itemId ?? this.itemId,
    snapshot: snapshot ?? this.snapshot,
  );
  OfficeInboxCacheData copyWithCompanion(OfficeInboxCacheCompanion data) {
    return OfficeInboxCacheData(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      snapshot: data.snapshot.present ? data.snapshot.value : this.snapshot,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfficeInboxCacheData(')
          ..write('ownerScope: $ownerScope, ')
          ..write('itemId: $itemId, ')
          ..write('snapshot: $snapshot')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerScope, itemId, snapshot);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfficeInboxCacheData &&
          other.ownerScope == this.ownerScope &&
          other.itemId == this.itemId &&
          other.snapshot == this.snapshot);
}

class OfficeInboxCacheCompanion extends UpdateCompanion<OfficeInboxCacheData> {
  final Value<String> ownerScope;
  final Value<String> itemId;
  final Value<String> snapshot;
  final Value<int> rowid;
  const OfficeInboxCacheCompanion({
    this.ownerScope = const Value.absent(),
    this.itemId = const Value.absent(),
    this.snapshot = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfficeInboxCacheCompanion.insert({
    required String ownerScope,
    required String itemId,
    required String snapshot,
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       itemId = Value(itemId),
       snapshot = Value(snapshot);
  static Insertable<OfficeInboxCacheData> custom({
    Expression<String>? ownerScope,
    Expression<String>? itemId,
    Expression<String>? snapshot,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (itemId != null) 'item_id': itemId,
      if (snapshot != null) 'snapshot': snapshot,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfficeInboxCacheCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? itemId,
    Value<String>? snapshot,
    Value<int>? rowid,
  }) {
    return OfficeInboxCacheCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      itemId: itemId ?? this.itemId,
      snapshot: snapshot ?? this.snapshot,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (snapshot.present) {
      map['snapshot'] = Variable<String>(snapshot.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfficeInboxCacheCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('itemId: $itemId, ')
          ..write('snapshot: $snapshot, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfficeInboxStatesTable extends OfficeInboxStates
    with TableInfo<$OfficeInboxStatesTable, OfficeInboxState> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfficeInboxStatesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _partialMeta = const VerificationMeta(
    'partial',
  );
  @override
  late final GeneratedColumn<bool> partial = GeneratedColumn<bool>(
    'partial',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("partial" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _cursorMeta = const VerificationMeta('cursor');
  @override
  late final GeneratedColumn<String> cursor = GeneratedColumn<String>(
    'cursor',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    partial,
    cursor,
    checkedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'office_inbox_states';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfficeInboxState> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('partial')) {
      context.handle(
        _partialMeta,
        partial.isAcceptableOrUnknown(data['partial']!, _partialMeta),
      );
    }
    if (data.containsKey('cursor')) {
      context.handle(
        _cursorMeta,
        cursor.isAcceptableOrUnknown(data['cursor']!, _cursorMeta),
      );
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope};
  @override
  OfficeInboxState map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfficeInboxState(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      partial: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}partial'],
      )!,
      cursor: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cursor'],
      ),
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $OfficeInboxStatesTable createAlias(String alias) {
    return $OfficeInboxStatesTable(attachedDatabase, alias);
  }
}

class OfficeInboxState extends DataClass
    implements Insertable<OfficeInboxState> {
  final String ownerScope;
  final bool partial;
  final String? cursor;
  final DateTime checkedAt;
  const OfficeInboxState({
    required this.ownerScope,
    required this.partial,
    this.cursor,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['partial'] = Variable<bool>(partial);
    if (!nullToAbsent || cursor != null) {
      map['cursor'] = Variable<String>(cursor);
    }
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  OfficeInboxStatesCompanion toCompanion(bool nullToAbsent) {
    return OfficeInboxStatesCompanion(
      ownerScope: Value(ownerScope),
      partial: Value(partial),
      cursor: cursor == null && nullToAbsent
          ? const Value.absent()
          : Value(cursor),
      checkedAt: Value(checkedAt),
    );
  }

  factory OfficeInboxState.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfficeInboxState(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      partial: serializer.fromJson<bool>(json['partial']),
      cursor: serializer.fromJson<String?>(json['cursor']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'partial': serializer.toJson<bool>(partial),
      'cursor': serializer.toJson<String?>(cursor),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  OfficeInboxState copyWith({
    String? ownerScope,
    bool? partial,
    Value<String?> cursor = const Value.absent(),
    DateTime? checkedAt,
  }) => OfficeInboxState(
    ownerScope: ownerScope ?? this.ownerScope,
    partial: partial ?? this.partial,
    cursor: cursor.present ? cursor.value : this.cursor,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  OfficeInboxState copyWithCompanion(OfficeInboxStatesCompanion data) {
    return OfficeInboxState(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      partial: data.partial.present ? data.partial.value : this.partial,
      cursor: data.cursor.present ? data.cursor.value : this.cursor,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfficeInboxState(')
          ..write('ownerScope: $ownerScope, ')
          ..write('partial: $partial, ')
          ..write('cursor: $cursor, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerScope, partial, cursor, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfficeInboxState &&
          other.ownerScope == this.ownerScope &&
          other.partial == this.partial &&
          other.cursor == this.cursor &&
          other.checkedAt == this.checkedAt);
}

class OfficeInboxStatesCompanion extends UpdateCompanion<OfficeInboxState> {
  final Value<String> ownerScope;
  final Value<bool> partial;
  final Value<String?> cursor;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const OfficeInboxStatesCompanion({
    this.ownerScope = const Value.absent(),
    this.partial = const Value.absent(),
    this.cursor = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfficeInboxStatesCompanion.insert({
    required String ownerScope,
    this.partial = const Value.absent(),
    this.cursor = const Value.absent(),
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       checkedAt = Value(checkedAt);
  static Insertable<OfficeInboxState> custom({
    Expression<String>? ownerScope,
    Expression<bool>? partial,
    Expression<String>? cursor,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (partial != null) 'partial': partial,
      if (cursor != null) 'cursor': cursor,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfficeInboxStatesCompanion copyWith({
    Value<String>? ownerScope,
    Value<bool>? partial,
    Value<String?>? cursor,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return OfficeInboxStatesCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      partial: partial ?? this.partial,
      cursor: cursor ?? this.cursor,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (partial.present) {
      map['partial'] = Variable<bool>(partial.value);
    }
    if (cursor.present) {
      map['cursor'] = Variable<String>(cursor.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfficeInboxStatesCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('partial: $partial, ')
          ..write('cursor: $cursor, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfficeReviewCacheTable extends OfficeReviewCache
    with TableInfo<$OfficeReviewCacheTable, OfficeReviewCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfficeReviewCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reviewIdMeta = const VerificationMeta(
    'reviewId',
  );
  @override
  late final GeneratedColumn<String> reviewId = GeneratedColumn<String>(
    'review_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _reviewMeta = const VerificationMeta('review');
  @override
  late final GeneratedColumn<String> review = GeneratedColumn<String>(
    'review',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _receiptMeta = const VerificationMeta(
    'receipt',
  );
  @override
  late final GeneratedColumn<String> receipt = GeneratedColumn<String>(
    'receipt',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    reviewId,
    review,
    receipt,
    checkedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'office_review_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfficeReviewCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('review_id')) {
      context.handle(
        _reviewIdMeta,
        reviewId.isAcceptableOrUnknown(data['review_id']!, _reviewIdMeta),
      );
    } else if (isInserting) {
      context.missing(_reviewIdMeta);
    }
    if (data.containsKey('review')) {
      context.handle(
        _reviewMeta,
        review.isAcceptableOrUnknown(data['review']!, _reviewMeta),
      );
    } else if (isInserting) {
      context.missing(_reviewMeta);
    }
    if (data.containsKey('receipt')) {
      context.handle(
        _receiptMeta,
        receipt.isAcceptableOrUnknown(data['receipt']!, _receiptMeta),
      );
    } else if (isInserting) {
      context.missing(_receiptMeta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, reviewId};
  @override
  OfficeReviewCacheData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfficeReviewCacheData(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      reviewId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}review_id'],
      )!,
      review: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}review'],
      )!,
      receipt: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $OfficeReviewCacheTable createAlias(String alias) {
    return $OfficeReviewCacheTable(attachedDatabase, alias);
  }
}

class OfficeReviewCacheData extends DataClass
    implements Insertable<OfficeReviewCacheData> {
  final String ownerScope;
  final String reviewId;
  final String review;
  final String receipt;
  final DateTime checkedAt;
  const OfficeReviewCacheData({
    required this.ownerScope,
    required this.reviewId,
    required this.review,
    required this.receipt,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['review_id'] = Variable<String>(reviewId);
    map['review'] = Variable<String>(review);
    map['receipt'] = Variable<String>(receipt);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  OfficeReviewCacheCompanion toCompanion(bool nullToAbsent) {
    return OfficeReviewCacheCompanion(
      ownerScope: Value(ownerScope),
      reviewId: Value(reviewId),
      review: Value(review),
      receipt: Value(receipt),
      checkedAt: Value(checkedAt),
    );
  }

  factory OfficeReviewCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfficeReviewCacheData(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      reviewId: serializer.fromJson<String>(json['reviewId']),
      review: serializer.fromJson<String>(json['review']),
      receipt: serializer.fromJson<String>(json['receipt']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'reviewId': serializer.toJson<String>(reviewId),
      'review': serializer.toJson<String>(review),
      'receipt': serializer.toJson<String>(receipt),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  OfficeReviewCacheData copyWith({
    String? ownerScope,
    String? reviewId,
    String? review,
    String? receipt,
    DateTime? checkedAt,
  }) => OfficeReviewCacheData(
    ownerScope: ownerScope ?? this.ownerScope,
    reviewId: reviewId ?? this.reviewId,
    review: review ?? this.review,
    receipt: receipt ?? this.receipt,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  OfficeReviewCacheData copyWithCompanion(OfficeReviewCacheCompanion data) {
    return OfficeReviewCacheData(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      reviewId: data.reviewId.present ? data.reviewId.value : this.reviewId,
      review: data.review.present ? data.review.value : this.review,
      receipt: data.receipt.present ? data.receipt.value : this.receipt,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfficeReviewCacheData(')
          ..write('ownerScope: $ownerScope, ')
          ..write('reviewId: $reviewId, ')
          ..write('review: $review, ')
          ..write('receipt: $receipt, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(ownerScope, reviewId, review, receipt, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfficeReviewCacheData &&
          other.ownerScope == this.ownerScope &&
          other.reviewId == this.reviewId &&
          other.review == this.review &&
          other.receipt == this.receipt &&
          other.checkedAt == this.checkedAt);
}

class OfficeReviewCacheCompanion
    extends UpdateCompanion<OfficeReviewCacheData> {
  final Value<String> ownerScope;
  final Value<String> reviewId;
  final Value<String> review;
  final Value<String> receipt;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const OfficeReviewCacheCompanion({
    this.ownerScope = const Value.absent(),
    this.reviewId = const Value.absent(),
    this.review = const Value.absent(),
    this.receipt = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfficeReviewCacheCompanion.insert({
    required String ownerScope,
    required String reviewId,
    required String review,
    required String receipt,
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       reviewId = Value(reviewId),
       review = Value(review),
       receipt = Value(receipt),
       checkedAt = Value(checkedAt);
  static Insertable<OfficeReviewCacheData> custom({
    Expression<String>? ownerScope,
    Expression<String>? reviewId,
    Expression<String>? review,
    Expression<String>? receipt,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (reviewId != null) 'review_id': reviewId,
      if (review != null) 'review': review,
      if (receipt != null) 'receipt': receipt,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfficeReviewCacheCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? reviewId,
    Value<String>? review,
    Value<String>? receipt,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return OfficeReviewCacheCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      reviewId: reviewId ?? this.reviewId,
      review: review ?? this.review,
      receipt: receipt ?? this.receipt,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (reviewId.present) {
      map['review_id'] = Variable<String>(reviewId.value);
    }
    if (review.present) {
      map['review'] = Variable<String>(review.value);
    }
    if (receipt.present) {
      map['receipt'] = Variable<String>(receipt.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfficeReviewCacheCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('reviewId: $reviewId, ')
          ..write('review: $review, ')
          ..write('receipt: $receipt, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OfficeAcknowledgmentsTable extends OfficeAcknowledgments
    with TableInfo<$OfficeAcknowledgmentsTable, OfficeAcknowledgment> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OfficeAcknowledgmentsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetMeta = const VerificationMeta('target');
  @override
  late final GeneratedColumn<String> target = GeneratedColumn<String>(
    'target',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _commandMeta = const VerificationMeta(
    'command',
  );
  @override
  late final GeneratedColumn<String> command = GeneratedColumn<String>(
    'command',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [ownerScope, target, command];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'office_acknowledgments';
  @override
  VerificationContext validateIntegrity(
    Insertable<OfficeAcknowledgment> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('target')) {
      context.handle(
        _targetMeta,
        target.isAcceptableOrUnknown(data['target']!, _targetMeta),
      );
    } else if (isInserting) {
      context.missing(_targetMeta);
    }
    if (data.containsKey('command')) {
      context.handle(
        _commandMeta,
        command.isAcceptableOrUnknown(data['command']!, _commandMeta),
      );
    } else if (isInserting) {
      context.missing(_commandMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, target};
  @override
  OfficeAcknowledgment map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OfficeAcknowledgment(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      target: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target'],
      )!,
      command: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}command'],
      )!,
    );
  }

  @override
  $OfficeAcknowledgmentsTable createAlias(String alias) {
    return $OfficeAcknowledgmentsTable(attachedDatabase, alias);
  }
}

class OfficeAcknowledgment extends DataClass
    implements Insertable<OfficeAcknowledgment> {
  final String ownerScope;
  final String target;
  final String command;
  const OfficeAcknowledgment({
    required this.ownerScope,
    required this.target,
    required this.command,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['target'] = Variable<String>(target);
    map['command'] = Variable<String>(command);
    return map;
  }

  OfficeAcknowledgmentsCompanion toCompanion(bool nullToAbsent) {
    return OfficeAcknowledgmentsCompanion(
      ownerScope: Value(ownerScope),
      target: Value(target),
      command: Value(command),
    );
  }

  factory OfficeAcknowledgment.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OfficeAcknowledgment(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      target: serializer.fromJson<String>(json['target']),
      command: serializer.fromJson<String>(json['command']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'target': serializer.toJson<String>(target),
      'command': serializer.toJson<String>(command),
    };
  }

  OfficeAcknowledgment copyWith({
    String? ownerScope,
    String? target,
    String? command,
  }) => OfficeAcknowledgment(
    ownerScope: ownerScope ?? this.ownerScope,
    target: target ?? this.target,
    command: command ?? this.command,
  );
  OfficeAcknowledgment copyWithCompanion(OfficeAcknowledgmentsCompanion data) {
    return OfficeAcknowledgment(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      target: data.target.present ? data.target.value : this.target,
      command: data.command.present ? data.command.value : this.command,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OfficeAcknowledgment(')
          ..write('ownerScope: $ownerScope, ')
          ..write('target: $target, ')
          ..write('command: $command')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerScope, target, command);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OfficeAcknowledgment &&
          other.ownerScope == this.ownerScope &&
          other.target == this.target &&
          other.command == this.command);
}

class OfficeAcknowledgmentsCompanion
    extends UpdateCompanion<OfficeAcknowledgment> {
  final Value<String> ownerScope;
  final Value<String> target;
  final Value<String> command;
  final Value<int> rowid;
  const OfficeAcknowledgmentsCompanion({
    this.ownerScope = const Value.absent(),
    this.target = const Value.absent(),
    this.command = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OfficeAcknowledgmentsCompanion.insert({
    required String ownerScope,
    required String target,
    required String command,
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       target = Value(target),
       command = Value(command);
  static Insertable<OfficeAcknowledgment> custom({
    Expression<String>? ownerScope,
    Expression<String>? target,
    Expression<String>? command,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (target != null) 'target': target,
      if (command != null) 'command': command,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OfficeAcknowledgmentsCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? target,
    Value<String>? command,
    Value<int>? rowid,
  }) {
    return OfficeAcknowledgmentsCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      target: target ?? this.target,
      command: command ?? this.command,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (target.present) {
      map['target'] = Variable<String>(target.value);
    }
    if (command.present) {
      map['command'] = Variable<String>(command.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OfficeAcknowledgmentsCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('target: $target, ')
          ..write('command: $command, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReceiptEvidenceCacheTable extends ReceiptEvidenceCache
    with TableInfo<$ReceiptEvidenceCacheTable, ReceiptEvidenceCacheData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReceiptEvidenceCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _ownerScopeMeta = const VerificationMeta(
    'ownerScope',
  );
  @override
  late final GeneratedColumn<String> ownerScope = GeneratedColumn<String>(
    'owner_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _receiptIdMeta = const VerificationMeta(
    'receiptId',
  );
  @override
  late final GeneratedColumn<String> receiptId = GeneratedColumn<String>(
    'receipt_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _manifestMeta = const VerificationMeta(
    'manifest',
  );
  @override
  late final GeneratedColumn<String> manifest = GeneratedColumn<String>(
    'manifest',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _checkedAtMeta = const VerificationMeta(
    'checkedAt',
  );
  @override
  late final GeneratedColumn<DateTime> checkedAt = GeneratedColumn<DateTime>(
    'checked_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    ownerScope,
    receiptId,
    manifest,
    checkedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'receipt_evidence_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReceiptEvidenceCacheData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('owner_scope')) {
      context.handle(
        _ownerScopeMeta,
        ownerScope.isAcceptableOrUnknown(data['owner_scope']!, _ownerScopeMeta),
      );
    } else if (isInserting) {
      context.missing(_ownerScopeMeta);
    }
    if (data.containsKey('receipt_id')) {
      context.handle(
        _receiptIdMeta,
        receiptId.isAcceptableOrUnknown(data['receipt_id']!, _receiptIdMeta),
      );
    } else if (isInserting) {
      context.missing(_receiptIdMeta);
    }
    if (data.containsKey('manifest')) {
      context.handle(
        _manifestMeta,
        manifest.isAcceptableOrUnknown(data['manifest']!, _manifestMeta),
      );
    } else if (isInserting) {
      context.missing(_manifestMeta);
    }
    if (data.containsKey('checked_at')) {
      context.handle(
        _checkedAtMeta,
        checkedAt.isAcceptableOrUnknown(data['checked_at']!, _checkedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_checkedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {ownerScope, receiptId};
  @override
  ReceiptEvidenceCacheData map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReceiptEvidenceCacheData(
      ownerScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}owner_scope'],
      )!,
      receiptId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt_id'],
      )!,
      manifest: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}manifest'],
      )!,
      checkedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}checked_at'],
      )!,
    );
  }

  @override
  $ReceiptEvidenceCacheTable createAlias(String alias) {
    return $ReceiptEvidenceCacheTable(attachedDatabase, alias);
  }
}

class ReceiptEvidenceCacheData extends DataClass
    implements Insertable<ReceiptEvidenceCacheData> {
  final String ownerScope;
  final String receiptId;
  final String manifest;
  final DateTime checkedAt;
  const ReceiptEvidenceCacheData({
    required this.ownerScope,
    required this.receiptId,
    required this.manifest,
    required this.checkedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['owner_scope'] = Variable<String>(ownerScope);
    map['receipt_id'] = Variable<String>(receiptId);
    map['manifest'] = Variable<String>(manifest);
    map['checked_at'] = Variable<DateTime>(checkedAt);
    return map;
  }

  ReceiptEvidenceCacheCompanion toCompanion(bool nullToAbsent) {
    return ReceiptEvidenceCacheCompanion(
      ownerScope: Value(ownerScope),
      receiptId: Value(receiptId),
      manifest: Value(manifest),
      checkedAt: Value(checkedAt),
    );
  }

  factory ReceiptEvidenceCacheData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReceiptEvidenceCacheData(
      ownerScope: serializer.fromJson<String>(json['ownerScope']),
      receiptId: serializer.fromJson<String>(json['receiptId']),
      manifest: serializer.fromJson<String>(json['manifest']),
      checkedAt: serializer.fromJson<DateTime>(json['checkedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'ownerScope': serializer.toJson<String>(ownerScope),
      'receiptId': serializer.toJson<String>(receiptId),
      'manifest': serializer.toJson<String>(manifest),
      'checkedAt': serializer.toJson<DateTime>(checkedAt),
    };
  }

  ReceiptEvidenceCacheData copyWith({
    String? ownerScope,
    String? receiptId,
    String? manifest,
    DateTime? checkedAt,
  }) => ReceiptEvidenceCacheData(
    ownerScope: ownerScope ?? this.ownerScope,
    receiptId: receiptId ?? this.receiptId,
    manifest: manifest ?? this.manifest,
    checkedAt: checkedAt ?? this.checkedAt,
  );
  ReceiptEvidenceCacheData copyWithCompanion(
    ReceiptEvidenceCacheCompanion data,
  ) {
    return ReceiptEvidenceCacheData(
      ownerScope: data.ownerScope.present
          ? data.ownerScope.value
          : this.ownerScope,
      receiptId: data.receiptId.present ? data.receiptId.value : this.receiptId,
      manifest: data.manifest.present ? data.manifest.value : this.manifest,
      checkedAt: data.checkedAt.present ? data.checkedAt.value : this.checkedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptEvidenceCacheData(')
          ..write('ownerScope: $ownerScope, ')
          ..write('receiptId: $receiptId, ')
          ..write('manifest: $manifest, ')
          ..write('checkedAt: $checkedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(ownerScope, receiptId, manifest, checkedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReceiptEvidenceCacheData &&
          other.ownerScope == this.ownerScope &&
          other.receiptId == this.receiptId &&
          other.manifest == this.manifest &&
          other.checkedAt == this.checkedAt);
}

class ReceiptEvidenceCacheCompanion
    extends UpdateCompanion<ReceiptEvidenceCacheData> {
  final Value<String> ownerScope;
  final Value<String> receiptId;
  final Value<String> manifest;
  final Value<DateTime> checkedAt;
  final Value<int> rowid;
  const ReceiptEvidenceCacheCompanion({
    this.ownerScope = const Value.absent(),
    this.receiptId = const Value.absent(),
    this.manifest = const Value.absent(),
    this.checkedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReceiptEvidenceCacheCompanion.insert({
    required String ownerScope,
    required String receiptId,
    required String manifest,
    required DateTime checkedAt,
    this.rowid = const Value.absent(),
  }) : ownerScope = Value(ownerScope),
       receiptId = Value(receiptId),
       manifest = Value(manifest),
       checkedAt = Value(checkedAt);
  static Insertable<ReceiptEvidenceCacheData> custom({
    Expression<String>? ownerScope,
    Expression<String>? receiptId,
    Expression<String>? manifest,
    Expression<DateTime>? checkedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (ownerScope != null) 'owner_scope': ownerScope,
      if (receiptId != null) 'receipt_id': receiptId,
      if (manifest != null) 'manifest': manifest,
      if (checkedAt != null) 'checked_at': checkedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReceiptEvidenceCacheCompanion copyWith({
    Value<String>? ownerScope,
    Value<String>? receiptId,
    Value<String>? manifest,
    Value<DateTime>? checkedAt,
    Value<int>? rowid,
  }) {
    return ReceiptEvidenceCacheCompanion(
      ownerScope: ownerScope ?? this.ownerScope,
      receiptId: receiptId ?? this.receiptId,
      manifest: manifest ?? this.manifest,
      checkedAt: checkedAt ?? this.checkedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (ownerScope.present) {
      map['owner_scope'] = Variable<String>(ownerScope.value);
    }
    if (receiptId.present) {
      map['receipt_id'] = Variable<String>(receiptId.value);
    }
    if (manifest.present) {
      map['manifest'] = Variable<String>(manifest.value);
    }
    if (checkedAt.present) {
      map['checked_at'] = Variable<DateTime>(checkedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReceiptEvidenceCacheCompanion(')
          ..write('ownerScope: $ownerScope, ')
          ..write('receiptId: $receiptId, ')
          ..write('manifest: $manifest, ')
          ..write('checkedAt: $checkedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$WorkerDatabase extends GeneratedDatabase {
  _$WorkerDatabase(QueryExecutor e) : super(e);
  $WorkerDatabaseManager get managers => $WorkerDatabaseManager(this);
  late final $CachedOrdersTable cachedOrders = $CachedOrdersTable(this);
  late final $ReceiptDraftsTable receiptDrafts = $ReceiptDraftsTable(this);
  late final $LocalReceiptsTable localReceipts = $LocalReceiptsTable(this);
  late final $SyncedReceiptsTable syncedReceipts = $SyncedReceiptsTable(this);
  late final $ReceivingCursorsTable receivingCursors = $ReceivingCursorsTable(
    this,
  );
  late final $ReceiptPhotosTable receiptPhotos = $ReceiptPhotosTable(this);
  late final $ReceiptPhotoBytesTable receiptPhotoBytes =
      $ReceiptPhotoBytesTable(this);
  late final $DispatchStocksTable dispatchStocks = $DispatchStocksTable(this);
  late final $StockAgeCacheTable stockAgeCache = $StockAgeCacheTable(this);
  late final $DispatchDraftsTable dispatchDrafts = $DispatchDraftsTable(this);
  late final $DeliveryNotesTable deliveryNotes = $DeliveryNotesTable(this);
  late final $DeliveryNoteBytesTable deliveryNoteBytes =
      $DeliveryNoteBytesTable(this);
  late final $OfficeRepliesTable officeReplies = $OfficeRepliesTable(this);
  late final $OfficeInboxCacheTable officeInboxCache = $OfficeInboxCacheTable(
    this,
  );
  late final $OfficeInboxStatesTable officeInboxStates =
      $OfficeInboxStatesTable(this);
  late final $OfficeReviewCacheTable officeReviewCache =
      $OfficeReviewCacheTable(this);
  late final $OfficeAcknowledgmentsTable officeAcknowledgments =
      $OfficeAcknowledgmentsTable(this);
  late final $ReceiptEvidenceCacheTable receiptEvidenceCache =
      $ReceiptEvidenceCacheTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    cachedOrders,
    receiptDrafts,
    localReceipts,
    syncedReceipts,
    receivingCursors,
    receiptPhotos,
    receiptPhotoBytes,
    dispatchStocks,
    stockAgeCache,
    dispatchDrafts,
    deliveryNotes,
    deliveryNoteBytes,
    officeReplies,
    officeInboxCache,
    officeInboxStates,
    officeReviewCache,
    officeAcknowledgments,
    receiptEvidenceCache,
  ];
}

typedef $$CachedOrdersTableCreateCompanionBuilder =
    CachedOrdersCompanion Function({
      required String scope,
      required String orderId,
      required String snapshot,
      required int position,
      Value<int> rowid,
    });
typedef $$CachedOrdersTableUpdateCompanionBuilder =
    CachedOrdersCompanion Function({
      Value<String> scope,
      Value<String> orderId,
      Value<String> snapshot,
      Value<int> position,
      Value<int> rowid,
    });

class $$CachedOrdersTableFilterComposer
    extends Composer<_$WorkerDatabase, $CachedOrdersTable> {
  $$CachedOrdersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CachedOrdersTableOrderingComposer
    extends Composer<_$WorkerDatabase, $CachedOrdersTable> {
  $$CachedOrdersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CachedOrdersTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $CachedOrdersTable> {
  $$CachedOrdersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get orderId =>
      $composableBuilder(column: $table.orderId, builder: (column) => column);

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);
}

class $$CachedOrdersTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $CachedOrdersTable,
          CachedOrderRow,
          $$CachedOrdersTableFilterComposer,
          $$CachedOrdersTableOrderingComposer,
          $$CachedOrdersTableAnnotationComposer,
          $$CachedOrdersTableCreateCompanionBuilder,
          $$CachedOrdersTableUpdateCompanionBuilder,
          (
            CachedOrderRow,
            BaseReferences<
              _$WorkerDatabase,
              $CachedOrdersTable,
              CachedOrderRow
            >,
          ),
          CachedOrderRow,
          PrefetchHooks Function()
        > {
  $$CachedOrdersTableTableManager(_$WorkerDatabase db, $CachedOrdersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CachedOrdersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CachedOrdersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CachedOrdersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<String> orderId = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CachedOrdersCompanion(
                scope: scope,
                orderId: orderId,
                snapshot: snapshot,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                required String orderId,
                required String snapshot,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => CachedOrdersCompanion.insert(
                scope: scope,
                orderId: orderId,
                snapshot: snapshot,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CachedOrdersTable, CachedOrderRow>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $CachedOrdersTable,
                    CachedOrderRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CachedOrdersTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $CachedOrdersTable,
      CachedOrderRow,
      $$CachedOrdersTableFilterComposer,
      $$CachedOrdersTableOrderingComposer,
      $$CachedOrdersTableAnnotationComposer,
      $$CachedOrdersTableCreateCompanionBuilder,
      $$CachedOrdersTableUpdateCompanionBuilder,
      (
        CachedOrderRow,
        BaseReferences<_$WorkerDatabase, $CachedOrdersTable, CachedOrderRow>,
      ),
      CachedOrderRow,
      PrefetchHooks Function()
    >;
typedef $$ReceiptDraftsTableCreateCompanionBuilder =
    ReceiptDraftsCompanion Function({
      required String scope,
      required String orderId,
      required String draftId,
      required String snapshot,
      required String cartonEdits,
      Value<String?> lineDetails,
      Value<int> rowid,
    });
typedef $$ReceiptDraftsTableUpdateCompanionBuilder =
    ReceiptDraftsCompanion Function({
      Value<String> scope,
      Value<String> orderId,
      Value<String> draftId,
      Value<String> snapshot,
      Value<String> cartonEdits,
      Value<String?> lineDetails,
      Value<int> rowid,
    });

class $$ReceiptDraftsTableFilterComposer
    extends Composer<_$WorkerDatabase, $ReceiptDraftsTable> {
  $$ReceiptDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cartonEdits => $composableBuilder(
    column: $table.cartonEdits,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lineDetails => $composableBuilder(
    column: $table.lineDetails,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReceiptDraftsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $ReceiptDraftsTable> {
  $$ReceiptDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get draftId => $composableBuilder(
    column: $table.draftId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cartonEdits => $composableBuilder(
    column: $table.cartonEdits,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lineDetails => $composableBuilder(
    column: $table.lineDetails,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReceiptDraftsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $ReceiptDraftsTable> {
  $$ReceiptDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get orderId =>
      $composableBuilder(column: $table.orderId, builder: (column) => column);

  GeneratedColumn<String> get draftId =>
      $composableBuilder(column: $table.draftId, builder: (column) => column);

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<String> get cartonEdits => $composableBuilder(
    column: $table.cartonEdits,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lineDetails => $composableBuilder(
    column: $table.lineDetails,
    builder: (column) => column,
  );
}

class $$ReceiptDraftsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $ReceiptDraftsTable,
          ReceiptDraftRow,
          $$ReceiptDraftsTableFilterComposer,
          $$ReceiptDraftsTableOrderingComposer,
          $$ReceiptDraftsTableAnnotationComposer,
          $$ReceiptDraftsTableCreateCompanionBuilder,
          $$ReceiptDraftsTableUpdateCompanionBuilder,
          (
            ReceiptDraftRow,
            BaseReferences<
              _$WorkerDatabase,
              $ReceiptDraftsTable,
              ReceiptDraftRow
            >,
          ),
          ReceiptDraftRow,
          PrefetchHooks Function()
        > {
  $$ReceiptDraftsTableTableManager(
    _$WorkerDatabase db,
    $ReceiptDraftsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReceiptDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReceiptDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReceiptDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<String> orderId = const Value.absent(),
                Value<String> draftId = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<String> cartonEdits = const Value.absent(),
                Value<String?> lineDetails = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptDraftsCompanion(
                scope: scope,
                orderId: orderId,
                draftId: draftId,
                snapshot: snapshot,
                cartonEdits: cartonEdits,
                lineDetails: lineDetails,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                required String orderId,
                required String draftId,
                required String snapshot,
                required String cartonEdits,
                Value<String?> lineDetails = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptDraftsCompanion.insert(
                scope: scope,
                orderId: orderId,
                draftId: draftId,
                snapshot: snapshot,
                cartonEdits: cartonEdits,
                lineDetails: lineDetails,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReceiptDraftsTable, ReceiptDraftRow>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $ReceiptDraftsTable,
                    ReceiptDraftRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReceiptDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $ReceiptDraftsTable,
      ReceiptDraftRow,
      $$ReceiptDraftsTableFilterComposer,
      $$ReceiptDraftsTableOrderingComposer,
      $$ReceiptDraftsTableAnnotationComposer,
      $$ReceiptDraftsTableCreateCompanionBuilder,
      $$ReceiptDraftsTableUpdateCompanionBuilder,
      (
        ReceiptDraftRow,
        BaseReferences<_$WorkerDatabase, $ReceiptDraftsTable, ReceiptDraftRow>,
      ),
      ReceiptDraftRow,
      PrefetchHooks Function()
    >;
typedef $$LocalReceiptsTableCreateCompanionBuilder =
    LocalReceiptsCompanion Function({
      required String ownerScope,
      required String orderId,
      required String operationId,
      required String snapshot,
      required String payload,
      Value<bool> needsReview,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });
typedef $$LocalReceiptsTableUpdateCompanionBuilder =
    LocalReceiptsCompanion Function({
      Value<String> ownerScope,
      Value<String> orderId,
      Value<String> operationId,
      Value<String> snapshot,
      Value<String> payload,
      Value<bool> needsReview,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });

class $$LocalReceiptsTableFilterComposer
    extends Composer<_$WorkerDatabase, $LocalReceiptsTable> {
  $$LocalReceiptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get needsReview => $composableBuilder(
    column: $table.needsReview,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LocalReceiptsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $LocalReceiptsTable> {
  $$LocalReceiptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get orderId => $composableBuilder(
    column: $table.orderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get needsReview => $composableBuilder(
    column: $table.needsReview,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LocalReceiptsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $LocalReceiptsTable> {
  $$LocalReceiptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get orderId =>
      $composableBuilder(column: $table.orderId, builder: (column) => column);

  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<bool> get needsReview => $composableBuilder(
    column: $table.needsReview,
    builder: (column) => column,
  );

  GeneratedColumn<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get retryable =>
      $composableBuilder(column: $table.retryable, builder: (column) => column);
}

class $$LocalReceiptsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $LocalReceiptsTable,
          LocalReceiptRow,
          $$LocalReceiptsTableFilterComposer,
          $$LocalReceiptsTableOrderingComposer,
          $$LocalReceiptsTableAnnotationComposer,
          $$LocalReceiptsTableCreateCompanionBuilder,
          $$LocalReceiptsTableUpdateCompanionBuilder,
          (
            LocalReceiptRow,
            BaseReferences<
              _$WorkerDatabase,
              $LocalReceiptsTable,
              LocalReceiptRow
            >,
          ),
          LocalReceiptRow,
          PrefetchHooks Function()
        > {
  $$LocalReceiptsTableTableManager(
    _$WorkerDatabase db,
    $LocalReceiptsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LocalReceiptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LocalReceiptsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LocalReceiptsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> orderId = const Value.absent(),
                Value<String> operationId = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<bool> needsReview = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalReceiptsCompanion(
                ownerScope: ownerScope,
                orderId: orderId,
                operationId: operationId,
                snapshot: snapshot,
                payload: payload,
                needsReview: needsReview,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String orderId,
                required String operationId,
                required String snapshot,
                required String payload,
                Value<bool> needsReview = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LocalReceiptsCompanion.insert(
                ownerScope: ownerScope,
                orderId: orderId,
                operationId: operationId,
                snapshot: snapshot,
                payload: payload,
                needsReview: needsReview,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LocalReceiptsTable, LocalReceiptRow>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $LocalReceiptsTable,
                    LocalReceiptRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LocalReceiptsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $LocalReceiptsTable,
      LocalReceiptRow,
      $$LocalReceiptsTableFilterComposer,
      $$LocalReceiptsTableOrderingComposer,
      $$LocalReceiptsTableAnnotationComposer,
      $$LocalReceiptsTableCreateCompanionBuilder,
      $$LocalReceiptsTableUpdateCompanionBuilder,
      (
        LocalReceiptRow,
        BaseReferences<_$WorkerDatabase, $LocalReceiptsTable, LocalReceiptRow>,
      ),
      LocalReceiptRow,
      PrefetchHooks Function()
    >;
typedef $$SyncedReceiptsTableCreateCompanionBuilder =
    SyncedReceiptsCompanion Function({
      required String operationId,
      required String ownerScope,
      required String snapshot,
      required String payload,
      required String acknowledgment,
      Value<int> rowid,
    });
typedef $$SyncedReceiptsTableUpdateCompanionBuilder =
    SyncedReceiptsCompanion Function({
      Value<String> operationId,
      Value<String> ownerScope,
      Value<String> snapshot,
      Value<String> payload,
      Value<String> acknowledgment,
      Value<int> rowid,
    });

class $$SyncedReceiptsTableFilterComposer
    extends Composer<_$WorkerDatabase, $SyncedReceiptsTable> {
  $$SyncedReceiptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SyncedReceiptsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $SyncedReceiptsTable> {
  $$SyncedReceiptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SyncedReceiptsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $SyncedReceiptsTable> {
  $$SyncedReceiptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => column,
  );
}

class $$SyncedReceiptsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $SyncedReceiptsTable,
          SyncedReceipt,
          $$SyncedReceiptsTableFilterComposer,
          $$SyncedReceiptsTableOrderingComposer,
          $$SyncedReceiptsTableAnnotationComposer,
          $$SyncedReceiptsTableCreateCompanionBuilder,
          $$SyncedReceiptsTableUpdateCompanionBuilder,
          (
            SyncedReceipt,
            BaseReferences<
              _$WorkerDatabase,
              $SyncedReceiptsTable,
              SyncedReceipt
            >,
          ),
          SyncedReceipt,
          PrefetchHooks Function()
        > {
  $$SyncedReceiptsTableTableManager(
    _$WorkerDatabase db,
    $SyncedReceiptsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SyncedReceiptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SyncedReceiptsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SyncedReceiptsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> operationId = const Value.absent(),
                Value<String> ownerScope = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<String> acknowledgment = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SyncedReceiptsCompanion(
                operationId: operationId,
                ownerScope: ownerScope,
                snapshot: snapshot,
                payload: payload,
                acknowledgment: acknowledgment,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String operationId,
                required String ownerScope,
                required String snapshot,
                required String payload,
                required String acknowledgment,
                Value<int> rowid = const Value.absent(),
              }) => SyncedReceiptsCompanion.insert(
                operationId: operationId,
                ownerScope: ownerScope,
                snapshot: snapshot,
                payload: payload,
                acknowledgment: acknowledgment,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SyncedReceiptsTable, SyncedReceipt>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $SyncedReceiptsTable,
                    SyncedReceipt
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SyncedReceiptsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $SyncedReceiptsTable,
      SyncedReceipt,
      $$SyncedReceiptsTableFilterComposer,
      $$SyncedReceiptsTableOrderingComposer,
      $$SyncedReceiptsTableAnnotationComposer,
      $$SyncedReceiptsTableCreateCompanionBuilder,
      $$SyncedReceiptsTableUpdateCompanionBuilder,
      (
        SyncedReceipt,
        BaseReferences<_$WorkerDatabase, $SyncedReceiptsTable, SyncedReceipt>,
      ),
      SyncedReceipt,
      PrefetchHooks Function()
    >;
typedef $$ReceivingCursorsTableCreateCompanionBuilder =
    ReceivingCursorsCompanion Function({
      required String scope,
      required int position,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$ReceivingCursorsTableUpdateCompanionBuilder =
    ReceivingCursorsCompanion Function({
      Value<String> scope,
      Value<int> position,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$ReceivingCursorsTableFilterComposer
    extends Composer<_$WorkerDatabase, $ReceivingCursorsTable> {
  $$ReceivingCursorsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReceivingCursorsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $ReceivingCursorsTable> {
  $$ReceivingCursorsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReceivingCursorsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $ReceivingCursorsTable> {
  $$ReceivingCursorsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$ReceivingCursorsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $ReceivingCursorsTable,
          ReceivingCursor,
          $$ReceivingCursorsTableFilterComposer,
          $$ReceivingCursorsTableOrderingComposer,
          $$ReceivingCursorsTableAnnotationComposer,
          $$ReceivingCursorsTableCreateCompanionBuilder,
          $$ReceivingCursorsTableUpdateCompanionBuilder,
          (
            ReceivingCursor,
            BaseReferences<
              _$WorkerDatabase,
              $ReceivingCursorsTable,
              ReceivingCursor
            >,
          ),
          ReceivingCursor,
          PrefetchHooks Function()
        > {
  $$ReceivingCursorsTableTableManager(
    _$WorkerDatabase db,
    $ReceivingCursorsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReceivingCursorsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReceivingCursorsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReceivingCursorsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceivingCursorsCompanion(
                scope: scope,
                position: position,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                required int position,
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => ReceivingCursorsCompanion.insert(
                scope: scope,
                position: position,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReceivingCursorsTable, ReceivingCursor>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $ReceivingCursorsTable,
                    ReceivingCursor
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReceivingCursorsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $ReceivingCursorsTable,
      ReceivingCursor,
      $$ReceivingCursorsTableFilterComposer,
      $$ReceivingCursorsTableOrderingComposer,
      $$ReceivingCursorsTableAnnotationComposer,
      $$ReceivingCursorsTableCreateCompanionBuilder,
      $$ReceivingCursorsTableUpdateCompanionBuilder,
      (
        ReceivingCursor,
        BaseReferences<
          _$WorkerDatabase,
          $ReceivingCursorsTable,
          ReceivingCursor
        >,
      ),
      ReceivingCursor,
      PrefetchHooks Function()
    >;
typedef $$ReceiptPhotosTableCreateCompanionBuilder =
    ReceiptPhotosCompanion Function({
      required String id,
      required String ownerScope,
      required String operationId,
      Value<String?> orderLineId,
      required String kind,
      required DateTime capturedAt,
      Value<String?> entityId,
      Value<String?> reviewReceiptId,
      Value<String?> fileId,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });
typedef $$ReceiptPhotosTableUpdateCompanionBuilder =
    ReceiptPhotosCompanion Function({
      Value<String> id,
      Value<String> ownerScope,
      Value<String> operationId,
      Value<String?> orderLineId,
      Value<String> kind,
      Value<DateTime> capturedAt,
      Value<String?> entityId,
      Value<String?> reviewReceiptId,
      Value<String?> fileId,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });

class $$ReceiptPhotosTableFilterComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotosTable> {
  $$ReceiptPhotosTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get orderLineId => $composableBuilder(
    column: $table.orderLineId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reviewReceiptId => $composableBuilder(
    column: $table.reviewReceiptId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileId => $composableBuilder(
    column: $table.fileId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReceiptPhotosTableOrderingComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotosTable> {
  $$ReceiptPhotosTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get orderLineId => $composableBuilder(
    column: $table.orderLineId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entityId => $composableBuilder(
    column: $table.entityId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reviewReceiptId => $composableBuilder(
    column: $table.reviewReceiptId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileId => $composableBuilder(
    column: $table.fileId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReceiptPhotosTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotosTable> {
  $$ReceiptPhotosTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get orderLineId => $composableBuilder(
    column: $table.orderLineId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get entityId =>
      $composableBuilder(column: $table.entityId, builder: (column) => column);

  GeneratedColumn<String> get reviewReceiptId => $composableBuilder(
    column: $table.reviewReceiptId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileId =>
      $composableBuilder(column: $table.fileId, builder: (column) => column);

  GeneratedColumn<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get retryable =>
      $composableBuilder(column: $table.retryable, builder: (column) => column);
}

class $$ReceiptPhotosTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $ReceiptPhotosTable,
          ReceiptPhoto,
          $$ReceiptPhotosTableFilterComposer,
          $$ReceiptPhotosTableOrderingComposer,
          $$ReceiptPhotosTableAnnotationComposer,
          $$ReceiptPhotosTableCreateCompanionBuilder,
          $$ReceiptPhotosTableUpdateCompanionBuilder,
          (
            ReceiptPhoto,
            BaseReferences<_$WorkerDatabase, $ReceiptPhotosTable, ReceiptPhoto>,
          ),
          ReceiptPhoto,
          PrefetchHooks Function()
        > {
  $$ReceiptPhotosTableTableManager(
    _$WorkerDatabase db,
    $ReceiptPhotosTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReceiptPhotosTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReceiptPhotosTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReceiptPhotosTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerScope = const Value.absent(),
                Value<String> operationId = const Value.absent(),
                Value<String?> orderLineId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<DateTime> capturedAt = const Value.absent(),
                Value<String?> entityId = const Value.absent(),
                Value<String?> reviewReceiptId = const Value.absent(),
                Value<String?> fileId = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptPhotosCompanion(
                id: id,
                ownerScope: ownerScope,
                operationId: operationId,
                orderLineId: orderLineId,
                kind: kind,
                capturedAt: capturedAt,
                entityId: entityId,
                reviewReceiptId: reviewReceiptId,
                fileId: fileId,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerScope,
                required String operationId,
                Value<String?> orderLineId = const Value.absent(),
                required String kind,
                required DateTime capturedAt,
                Value<String?> entityId = const Value.absent(),
                Value<String?> reviewReceiptId = const Value.absent(),
                Value<String?> fileId = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptPhotosCompanion.insert(
                id: id,
                ownerScope: ownerScope,
                operationId: operationId,
                orderLineId: orderLineId,
                kind: kind,
                capturedAt: capturedAt,
                entityId: entityId,
                reviewReceiptId: reviewReceiptId,
                fileId: fileId,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReceiptPhotosTable, ReceiptPhoto>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $ReceiptPhotosTable,
                    ReceiptPhoto
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReceiptPhotosTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $ReceiptPhotosTable,
      ReceiptPhoto,
      $$ReceiptPhotosTableFilterComposer,
      $$ReceiptPhotosTableOrderingComposer,
      $$ReceiptPhotosTableAnnotationComposer,
      $$ReceiptPhotosTableCreateCompanionBuilder,
      $$ReceiptPhotosTableUpdateCompanionBuilder,
      (
        ReceiptPhoto,
        BaseReferences<_$WorkerDatabase, $ReceiptPhotosTable, ReceiptPhoto>,
      ),
      ReceiptPhoto,
      PrefetchHooks Function()
    >;
typedef $$ReceiptPhotoBytesTableCreateCompanionBuilder =
    ReceiptPhotoBytesCompanion Function({
      required String photoId,
      required Uint8List jpeg,
      Value<int> rowid,
    });
typedef $$ReceiptPhotoBytesTableUpdateCompanionBuilder =
    ReceiptPhotoBytesCompanion Function({
      Value<String> photoId,
      Value<Uint8List> jpeg,
      Value<int> rowid,
    });

class $$ReceiptPhotoBytesTableFilterComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotoBytesTable> {
  $$ReceiptPhotoBytesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get jpeg => $composableBuilder(
    column: $table.jpeg,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReceiptPhotoBytesTableOrderingComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotoBytesTable> {
  $$ReceiptPhotoBytesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get photoId => $composableBuilder(
    column: $table.photoId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get jpeg => $composableBuilder(
    column: $table.jpeg,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReceiptPhotoBytesTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $ReceiptPhotoBytesTable> {
  $$ReceiptPhotoBytesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get photoId =>
      $composableBuilder(column: $table.photoId, builder: (column) => column);

  GeneratedColumn<Uint8List> get jpeg =>
      $composableBuilder(column: $table.jpeg, builder: (column) => column);
}

class $$ReceiptPhotoBytesTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $ReceiptPhotoBytesTable,
          ReceiptPhotoByte,
          $$ReceiptPhotoBytesTableFilterComposer,
          $$ReceiptPhotoBytesTableOrderingComposer,
          $$ReceiptPhotoBytesTableAnnotationComposer,
          $$ReceiptPhotoBytesTableCreateCompanionBuilder,
          $$ReceiptPhotoBytesTableUpdateCompanionBuilder,
          (
            ReceiptPhotoByte,
            BaseReferences<
              _$WorkerDatabase,
              $ReceiptPhotoBytesTable,
              ReceiptPhotoByte
            >,
          ),
          ReceiptPhotoByte,
          PrefetchHooks Function()
        > {
  $$ReceiptPhotoBytesTableTableManager(
    _$WorkerDatabase db,
    $ReceiptPhotoBytesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReceiptPhotoBytesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReceiptPhotoBytesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReceiptPhotoBytesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> photoId = const Value.absent(),
                Value<Uint8List> jpeg = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptPhotoBytesCompanion(
                photoId: photoId,
                jpeg: jpeg,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String photoId,
                required Uint8List jpeg,
                Value<int> rowid = const Value.absent(),
              }) => ReceiptPhotoBytesCompanion.insert(
                photoId: photoId,
                jpeg: jpeg,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ReceiptPhotoBytesTable, ReceiptPhotoByte>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $ReceiptPhotoBytesTable,
                    ReceiptPhotoByte
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReceiptPhotoBytesTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $ReceiptPhotoBytesTable,
      ReceiptPhotoByte,
      $$ReceiptPhotoBytesTableFilterComposer,
      $$ReceiptPhotoBytesTableOrderingComposer,
      $$ReceiptPhotoBytesTableAnnotationComposer,
      $$ReceiptPhotoBytesTableCreateCompanionBuilder,
      $$ReceiptPhotoBytesTableUpdateCompanionBuilder,
      (
        ReceiptPhotoByte,
        BaseReferences<
          _$WorkerDatabase,
          $ReceiptPhotoBytesTable,
          ReceiptPhotoByte
        >,
      ),
      ReceiptPhotoByte,
      PrefetchHooks Function()
    >;
typedef $$DispatchStocksTableCreateCompanionBuilder =
    DispatchStocksCompanion Function({
      required String scope,
      required String snapshot,
      Value<int> rowid,
    });
typedef $$DispatchStocksTableUpdateCompanionBuilder =
    DispatchStocksCompanion Function({
      Value<String> scope,
      Value<String> snapshot,
      Value<int> rowid,
    });

class $$DispatchStocksTableFilterComposer
    extends Composer<_$WorkerDatabase, $DispatchStocksTable> {
  $$DispatchStocksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DispatchStocksTableOrderingComposer
    extends Composer<_$WorkerDatabase, $DispatchStocksTable> {
  $$DispatchStocksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DispatchStocksTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $DispatchStocksTable> {
  $$DispatchStocksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);
}

class $$DispatchStocksTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $DispatchStocksTable,
          DispatchStock,
          $$DispatchStocksTableFilterComposer,
          $$DispatchStocksTableOrderingComposer,
          $$DispatchStocksTableAnnotationComposer,
          $$DispatchStocksTableCreateCompanionBuilder,
          $$DispatchStocksTableUpdateCompanionBuilder,
          (
            DispatchStock,
            BaseReferences<
              _$WorkerDatabase,
              $DispatchStocksTable,
              DispatchStock
            >,
          ),
          DispatchStock,
          PrefetchHooks Function()
        > {
  $$DispatchStocksTableTableManager(
    _$WorkerDatabase db,
    $DispatchStocksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DispatchStocksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DispatchStocksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DispatchStocksTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DispatchStocksCompanion(
                scope: scope,
                snapshot: snapshot,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                required String snapshot,
                Value<int> rowid = const Value.absent(),
              }) => DispatchStocksCompanion.insert(
                scope: scope,
                snapshot: snapshot,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DispatchStocksTable, DispatchStock>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $DispatchStocksTable,
                    DispatchStock
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DispatchStocksTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $DispatchStocksTable,
      DispatchStock,
      $$DispatchStocksTableFilterComposer,
      $$DispatchStocksTableOrderingComposer,
      $$DispatchStocksTableAnnotationComposer,
      $$DispatchStocksTableCreateCompanionBuilder,
      $$DispatchStocksTableUpdateCompanionBuilder,
      (
        DispatchStock,
        BaseReferences<_$WorkerDatabase, $DispatchStocksTable, DispatchStock>,
      ),
      DispatchStock,
      PrefetchHooks Function()
    >;
typedef $$StockAgeCacheTableCreateCompanionBuilder =
    StockAgeCacheCompanion Function({
      required String scope,
      required String snapshot,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$StockAgeCacheTableUpdateCompanionBuilder =
    StockAgeCacheCompanion Function({
      Value<String> scope,
      Value<String> snapshot,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$StockAgeCacheTableFilterComposer
    extends Composer<_$WorkerDatabase, $StockAgeCacheTable> {
  $$StockAgeCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StockAgeCacheTableOrderingComposer
    extends Composer<_$WorkerDatabase, $StockAgeCacheTable> {
  $$StockAgeCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get scope => $composableBuilder(
    column: $table.scope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StockAgeCacheTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $StockAgeCacheTable> {
  $$StockAgeCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get scope =>
      $composableBuilder(column: $table.scope, builder: (column) => column);

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$StockAgeCacheTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $StockAgeCacheTable,
          StockAgeCacheData,
          $$StockAgeCacheTableFilterComposer,
          $$StockAgeCacheTableOrderingComposer,
          $$StockAgeCacheTableAnnotationComposer,
          $$StockAgeCacheTableCreateCompanionBuilder,
          $$StockAgeCacheTableUpdateCompanionBuilder,
          (
            StockAgeCacheData,
            BaseReferences<
              _$WorkerDatabase,
              $StockAgeCacheTable,
              StockAgeCacheData
            >,
          ),
          StockAgeCacheData,
          PrefetchHooks Function()
        > {
  $$StockAgeCacheTableTableManager(
    _$WorkerDatabase db,
    $StockAgeCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StockAgeCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StockAgeCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StockAgeCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> scope = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StockAgeCacheCompanion(
                scope: scope,
                snapshot: snapshot,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String scope,
                required String snapshot,
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => StockAgeCacheCompanion.insert(
                scope: scope,
                snapshot: snapshot,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StockAgeCacheTable, StockAgeCacheData>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $StockAgeCacheTable,
                    StockAgeCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StockAgeCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $StockAgeCacheTable,
      StockAgeCacheData,
      $$StockAgeCacheTableFilterComposer,
      $$StockAgeCacheTableOrderingComposer,
      $$StockAgeCacheTableAnnotationComposer,
      $$StockAgeCacheTableCreateCompanionBuilder,
      $$StockAgeCacheTableUpdateCompanionBuilder,
      (
        StockAgeCacheData,
        BaseReferences<
          _$WorkerDatabase,
          $StockAgeCacheTable,
          StockAgeCacheData
        >,
      ),
      StockAgeCacheData,
      PrefetchHooks Function()
    >;
typedef $$DispatchDraftsTableCreateCompanionBuilder =
    DispatchDraftsCompanion Function({
      required String ownerScope,
      required String snapshot,
      Value<String?> operationId,
      Value<String?> request,
      Value<String?> acknowledgment,
      Value<int> rowid,
    });
typedef $$DispatchDraftsTableUpdateCompanionBuilder =
    DispatchDraftsCompanion Function({
      Value<String> ownerScope,
      Value<String> snapshot,
      Value<String?> operationId,
      Value<String?> request,
      Value<String?> acknowledgment,
      Value<int> rowid,
    });

class $$DispatchDraftsTableFilterComposer
    extends Composer<_$WorkerDatabase, $DispatchDraftsTable> {
  $$DispatchDraftsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get request => $composableBuilder(
    column: $table.request,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DispatchDraftsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $DispatchDraftsTable> {
  $$DispatchDraftsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get request => $composableBuilder(
    column: $table.request,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DispatchDraftsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $DispatchDraftsTable> {
  $$DispatchDraftsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);

  GeneratedColumn<String> get operationId => $composableBuilder(
    column: $table.operationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get request =>
      $composableBuilder(column: $table.request, builder: (column) => column);

  GeneratedColumn<String> get acknowledgment => $composableBuilder(
    column: $table.acknowledgment,
    builder: (column) => column,
  );
}

class $$DispatchDraftsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $DispatchDraftsTable,
          DispatchDraftRow,
          $$DispatchDraftsTableFilterComposer,
          $$DispatchDraftsTableOrderingComposer,
          $$DispatchDraftsTableAnnotationComposer,
          $$DispatchDraftsTableCreateCompanionBuilder,
          $$DispatchDraftsTableUpdateCompanionBuilder,
          (
            DispatchDraftRow,
            BaseReferences<
              _$WorkerDatabase,
              $DispatchDraftsTable,
              DispatchDraftRow
            >,
          ),
          DispatchDraftRow,
          PrefetchHooks Function()
        > {
  $$DispatchDraftsTableTableManager(
    _$WorkerDatabase db,
    $DispatchDraftsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DispatchDraftsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DispatchDraftsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DispatchDraftsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<String?> operationId = const Value.absent(),
                Value<String?> request = const Value.absent(),
                Value<String?> acknowledgment = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DispatchDraftsCompanion(
                ownerScope: ownerScope,
                snapshot: snapshot,
                operationId: operationId,
                request: request,
                acknowledgment: acknowledgment,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String snapshot,
                Value<String?> operationId = const Value.absent(),
                Value<String?> request = const Value.absent(),
                Value<String?> acknowledgment = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DispatchDraftsCompanion.insert(
                ownerScope: ownerScope,
                snapshot: snapshot,
                operationId: operationId,
                request: request,
                acknowledgment: acknowledgment,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DispatchDraftsTable, DispatchDraftRow>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $DispatchDraftsTable,
                    DispatchDraftRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DispatchDraftsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $DispatchDraftsTable,
      DispatchDraftRow,
      $$DispatchDraftsTableFilterComposer,
      $$DispatchDraftsTableOrderingComposer,
      $$DispatchDraftsTableAnnotationComposer,
      $$DispatchDraftsTableCreateCompanionBuilder,
      $$DispatchDraftsTableUpdateCompanionBuilder,
      (
        DispatchDraftRow,
        BaseReferences<
          _$WorkerDatabase,
          $DispatchDraftsTable,
          DispatchDraftRow
        >,
      ),
      DispatchDraftRow,
      PrefetchHooks Function()
    >;
typedef $$DeliveryNotesTableCreateCompanionBuilder =
    DeliveryNotesCompanion Function({
      required String id,
      required String ownerScope,
      required DateTime capturedAt,
      Value<String?> fileId,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });
typedef $$DeliveryNotesTableUpdateCompanionBuilder =
    DeliveryNotesCompanion Function({
      Value<String> id,
      Value<String> ownerScope,
      Value<DateTime> capturedAt,
      Value<String?> fileId,
      Value<int?> failureStatus,
      Value<bool> retryable,
      Value<int> rowid,
    });

class $$DeliveryNotesTableFilterComposer
    extends Composer<_$WorkerDatabase, $DeliveryNotesTable> {
  $$DeliveryNotesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileId => $composableBuilder(
    column: $table.fileId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DeliveryNotesTableOrderingComposer
    extends Composer<_$WorkerDatabase, $DeliveryNotesTable> {
  $$DeliveryNotesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileId => $composableBuilder(
    column: $table.fileId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get retryable => $composableBuilder(
    column: $table.retryable,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DeliveryNotesTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $DeliveryNotesTable> {
  $$DeliveryNotesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get capturedAt => $composableBuilder(
    column: $table.capturedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get fileId =>
      $composableBuilder(column: $table.fileId, builder: (column) => column);

  GeneratedColumn<int> get failureStatus => $composableBuilder(
    column: $table.failureStatus,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get retryable =>
      $composableBuilder(column: $table.retryable, builder: (column) => column);
}

class $$DeliveryNotesTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $DeliveryNotesTable,
          DeliveryNote,
          $$DeliveryNotesTableFilterComposer,
          $$DeliveryNotesTableOrderingComposer,
          $$DeliveryNotesTableAnnotationComposer,
          $$DeliveryNotesTableCreateCompanionBuilder,
          $$DeliveryNotesTableUpdateCompanionBuilder,
          (
            DeliveryNote,
            BaseReferences<_$WorkerDatabase, $DeliveryNotesTable, DeliveryNote>,
          ),
          DeliveryNote,
          PrefetchHooks Function()
        > {
  $$DeliveryNotesTableTableManager(
    _$WorkerDatabase db,
    $DeliveryNotesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeliveryNotesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeliveryNotesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeliveryNotesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> ownerScope = const Value.absent(),
                Value<DateTime> capturedAt = const Value.absent(),
                Value<String?> fileId = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeliveryNotesCompanion(
                id: id,
                ownerScope: ownerScope,
                capturedAt: capturedAt,
                fileId: fileId,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String ownerScope,
                required DateTime capturedAt,
                Value<String?> fileId = const Value.absent(),
                Value<int?> failureStatus = const Value.absent(),
                Value<bool> retryable = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeliveryNotesCompanion.insert(
                id: id,
                ownerScope: ownerScope,
                capturedAt: capturedAt,
                fileId: fileId,
                failureStatus: failureStatus,
                retryable: retryable,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DeliveryNotesTable, DeliveryNote>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $DeliveryNotesTable,
                    DeliveryNote
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DeliveryNotesTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $DeliveryNotesTable,
      DeliveryNote,
      $$DeliveryNotesTableFilterComposer,
      $$DeliveryNotesTableOrderingComposer,
      $$DeliveryNotesTableAnnotationComposer,
      $$DeliveryNotesTableCreateCompanionBuilder,
      $$DeliveryNotesTableUpdateCompanionBuilder,
      (
        DeliveryNote,
        BaseReferences<_$WorkerDatabase, $DeliveryNotesTable, DeliveryNote>,
      ),
      DeliveryNote,
      PrefetchHooks Function()
    >;
typedef $$DeliveryNoteBytesTableCreateCompanionBuilder =
    DeliveryNoteBytesCompanion Function({
      required String noteId,
      required Uint8List jpeg,
      Value<int> rowid,
    });
typedef $$DeliveryNoteBytesTableUpdateCompanionBuilder =
    DeliveryNoteBytesCompanion Function({
      Value<String> noteId,
      Value<Uint8List> jpeg,
      Value<int> rowid,
    });

class $$DeliveryNoteBytesTableFilterComposer
    extends Composer<_$WorkerDatabase, $DeliveryNoteBytesTable> {
  $$DeliveryNoteBytesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get noteId => $composableBuilder(
    column: $table.noteId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get jpeg => $composableBuilder(
    column: $table.jpeg,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DeliveryNoteBytesTableOrderingComposer
    extends Composer<_$WorkerDatabase, $DeliveryNoteBytesTable> {
  $$DeliveryNoteBytesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get noteId => $composableBuilder(
    column: $table.noteId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get jpeg => $composableBuilder(
    column: $table.jpeg,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DeliveryNoteBytesTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $DeliveryNoteBytesTable> {
  $$DeliveryNoteBytesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get noteId =>
      $composableBuilder(column: $table.noteId, builder: (column) => column);

  GeneratedColumn<Uint8List> get jpeg =>
      $composableBuilder(column: $table.jpeg, builder: (column) => column);
}

class $$DeliveryNoteBytesTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $DeliveryNoteBytesTable,
          DeliveryNoteByte,
          $$DeliveryNoteBytesTableFilterComposer,
          $$DeliveryNoteBytesTableOrderingComposer,
          $$DeliveryNoteBytesTableAnnotationComposer,
          $$DeliveryNoteBytesTableCreateCompanionBuilder,
          $$DeliveryNoteBytesTableUpdateCompanionBuilder,
          (
            DeliveryNoteByte,
            BaseReferences<
              _$WorkerDatabase,
              $DeliveryNoteBytesTable,
              DeliveryNoteByte
            >,
          ),
          DeliveryNoteByte,
          PrefetchHooks Function()
        > {
  $$DeliveryNoteBytesTableTableManager(
    _$WorkerDatabase db,
    $DeliveryNoteBytesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeliveryNoteBytesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeliveryNoteBytesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeliveryNoteBytesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> noteId = const Value.absent(),
                Value<Uint8List> jpeg = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeliveryNoteBytesCompanion(
                noteId: noteId,
                jpeg: jpeg,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String noteId,
                required Uint8List jpeg,
                Value<int> rowid = const Value.absent(),
              }) => DeliveryNoteBytesCompanion.insert(
                noteId: noteId,
                jpeg: jpeg,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DeliveryNoteBytesTable, DeliveryNoteByte>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $DeliveryNoteBytesTable,
                    DeliveryNoteByte
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DeliveryNoteBytesTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $DeliveryNoteBytesTable,
      DeliveryNoteByte,
      $$DeliveryNoteBytesTableFilterComposer,
      $$DeliveryNoteBytesTableOrderingComposer,
      $$DeliveryNoteBytesTableAnnotationComposer,
      $$DeliveryNoteBytesTableCreateCompanionBuilder,
      $$DeliveryNoteBytesTableUpdateCompanionBuilder,
      (
        DeliveryNoteByte,
        BaseReferences<
          _$WorkerDatabase,
          $DeliveryNoteBytesTable,
          DeliveryNoteByte
        >,
      ),
      DeliveryNoteByte,
      PrefetchHooks Function()
    >;
typedef $$OfficeRepliesTableCreateCompanionBuilder =
    OfficeRepliesCompanion Function({
      required String ownerScope,
      required String reviewId,
      required String issueId,
      required int revision,
      required String draft,
      Value<String?> outgoing,
      Value<bool> needsRebase,
      Value<int> rowid,
    });
typedef $$OfficeRepliesTableUpdateCompanionBuilder =
    OfficeRepliesCompanion Function({
      Value<String> ownerScope,
      Value<String> reviewId,
      Value<String> issueId,
      Value<int> revision,
      Value<String> draft,
      Value<String?> outgoing,
      Value<bool> needsRebase,
      Value<int> rowid,
    });

class $$OfficeRepliesTableFilterComposer
    extends Composer<_$WorkerDatabase, $OfficeRepliesTable> {
  $$OfficeRepliesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reviewId => $composableBuilder(
    column: $table.reviewId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get issueId => $composableBuilder(
    column: $table.issueId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get draft => $composableBuilder(
    column: $table.draft,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get needsRebase => $composableBuilder(
    column: $table.needsRebase,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfficeRepliesTableOrderingComposer
    extends Composer<_$WorkerDatabase, $OfficeRepliesTable> {
  $$OfficeRepliesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reviewId => $composableBuilder(
    column: $table.reviewId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get issueId => $composableBuilder(
    column: $table.issueId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get draft => $composableBuilder(
    column: $table.draft,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get needsRebase => $composableBuilder(
    column: $table.needsRebase,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfficeRepliesTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $OfficeRepliesTable> {
  $$OfficeRepliesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reviewId =>
      $composableBuilder(column: $table.reviewId, builder: (column) => column);

  GeneratedColumn<String> get issueId =>
      $composableBuilder(column: $table.issueId, builder: (column) => column);

  GeneratedColumn<int> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  GeneratedColumn<String> get draft =>
      $composableBuilder(column: $table.draft, builder: (column) => column);

  GeneratedColumn<String> get outgoing =>
      $composableBuilder(column: $table.outgoing, builder: (column) => column);

  GeneratedColumn<bool> get needsRebase => $composableBuilder(
    column: $table.needsRebase,
    builder: (column) => column,
  );
}

class $$OfficeRepliesTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $OfficeRepliesTable,
          OfficeReplyRow,
          $$OfficeRepliesTableFilterComposer,
          $$OfficeRepliesTableOrderingComposer,
          $$OfficeRepliesTableAnnotationComposer,
          $$OfficeRepliesTableCreateCompanionBuilder,
          $$OfficeRepliesTableUpdateCompanionBuilder,
          (
            OfficeReplyRow,
            BaseReferences<
              _$WorkerDatabase,
              $OfficeRepliesTable,
              OfficeReplyRow
            >,
          ),
          OfficeReplyRow,
          PrefetchHooks Function()
        > {
  $$OfficeRepliesTableTableManager(
    _$WorkerDatabase db,
    $OfficeRepliesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfficeRepliesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfficeRepliesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfficeRepliesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> reviewId = const Value.absent(),
                Value<String> issueId = const Value.absent(),
                Value<int> revision = const Value.absent(),
                Value<String> draft = const Value.absent(),
                Value<String?> outgoing = const Value.absent(),
                Value<bool> needsRebase = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeRepliesCompanion(
                ownerScope: ownerScope,
                reviewId: reviewId,
                issueId: issueId,
                revision: revision,
                draft: draft,
                outgoing: outgoing,
                needsRebase: needsRebase,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String reviewId,
                required String issueId,
                required int revision,
                required String draft,
                Value<String?> outgoing = const Value.absent(),
                Value<bool> needsRebase = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeRepliesCompanion.insert(
                ownerScope: ownerScope,
                reviewId: reviewId,
                issueId: issueId,
                revision: revision,
                draft: draft,
                outgoing: outgoing,
                needsRebase: needsRebase,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfficeRepliesTable, OfficeReplyRow>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $OfficeRepliesTable,
                    OfficeReplyRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfficeRepliesTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $OfficeRepliesTable,
      OfficeReplyRow,
      $$OfficeRepliesTableFilterComposer,
      $$OfficeRepliesTableOrderingComposer,
      $$OfficeRepliesTableAnnotationComposer,
      $$OfficeRepliesTableCreateCompanionBuilder,
      $$OfficeRepliesTableUpdateCompanionBuilder,
      (
        OfficeReplyRow,
        BaseReferences<_$WorkerDatabase, $OfficeRepliesTable, OfficeReplyRow>,
      ),
      OfficeReplyRow,
      PrefetchHooks Function()
    >;
typedef $$OfficeInboxCacheTableCreateCompanionBuilder =
    OfficeInboxCacheCompanion Function({
      required String ownerScope,
      required String itemId,
      required String snapshot,
      Value<int> rowid,
    });
typedef $$OfficeInboxCacheTableUpdateCompanionBuilder =
    OfficeInboxCacheCompanion Function({
      Value<String> ownerScope,
      Value<String> itemId,
      Value<String> snapshot,
      Value<int> rowid,
    });

class $$OfficeInboxCacheTableFilterComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxCacheTable> {
  $$OfficeInboxCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfficeInboxCacheTableOrderingComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxCacheTable> {
  $$OfficeInboxCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get snapshot => $composableBuilder(
    column: $table.snapshot,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfficeInboxCacheTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxCacheTable> {
  $$OfficeInboxCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get snapshot =>
      $composableBuilder(column: $table.snapshot, builder: (column) => column);
}

class $$OfficeInboxCacheTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $OfficeInboxCacheTable,
          OfficeInboxCacheData,
          $$OfficeInboxCacheTableFilterComposer,
          $$OfficeInboxCacheTableOrderingComposer,
          $$OfficeInboxCacheTableAnnotationComposer,
          $$OfficeInboxCacheTableCreateCompanionBuilder,
          $$OfficeInboxCacheTableUpdateCompanionBuilder,
          (
            OfficeInboxCacheData,
            BaseReferences<
              _$WorkerDatabase,
              $OfficeInboxCacheTable,
              OfficeInboxCacheData
            >,
          ),
          OfficeInboxCacheData,
          PrefetchHooks Function()
        > {
  $$OfficeInboxCacheTableTableManager(
    _$WorkerDatabase db,
    $OfficeInboxCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfficeInboxCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfficeInboxCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfficeInboxCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> snapshot = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeInboxCacheCompanion(
                ownerScope: ownerScope,
                itemId: itemId,
                snapshot: snapshot,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String itemId,
                required String snapshot,
                Value<int> rowid = const Value.absent(),
              }) => OfficeInboxCacheCompanion.insert(
                ownerScope: ownerScope,
                itemId: itemId,
                snapshot: snapshot,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfficeInboxCacheTable, OfficeInboxCacheData>(
                    table,
                  ),
                  BaseReferences<
                    _$WorkerDatabase,
                    $OfficeInboxCacheTable,
                    OfficeInboxCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfficeInboxCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $OfficeInboxCacheTable,
      OfficeInboxCacheData,
      $$OfficeInboxCacheTableFilterComposer,
      $$OfficeInboxCacheTableOrderingComposer,
      $$OfficeInboxCacheTableAnnotationComposer,
      $$OfficeInboxCacheTableCreateCompanionBuilder,
      $$OfficeInboxCacheTableUpdateCompanionBuilder,
      (
        OfficeInboxCacheData,
        BaseReferences<
          _$WorkerDatabase,
          $OfficeInboxCacheTable,
          OfficeInboxCacheData
        >,
      ),
      OfficeInboxCacheData,
      PrefetchHooks Function()
    >;
typedef $$OfficeInboxStatesTableCreateCompanionBuilder =
    OfficeInboxStatesCompanion Function({
      required String ownerScope,
      Value<bool> partial,
      Value<String?> cursor,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$OfficeInboxStatesTableUpdateCompanionBuilder =
    OfficeInboxStatesCompanion Function({
      Value<String> ownerScope,
      Value<bool> partial,
      Value<String?> cursor,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$OfficeInboxStatesTableFilterComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxStatesTable> {
  $$OfficeInboxStatesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get partial => $composableBuilder(
    column: $table.partial,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfficeInboxStatesTableOrderingComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxStatesTable> {
  $$OfficeInboxStatesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get partial => $composableBuilder(
    column: $table.partial,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get cursor => $composableBuilder(
    column: $table.cursor,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfficeInboxStatesTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $OfficeInboxStatesTable> {
  $$OfficeInboxStatesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get partial =>
      $composableBuilder(column: $table.partial, builder: (column) => column);

  GeneratedColumn<String> get cursor =>
      $composableBuilder(column: $table.cursor, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$OfficeInboxStatesTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $OfficeInboxStatesTable,
          OfficeInboxState,
          $$OfficeInboxStatesTableFilterComposer,
          $$OfficeInboxStatesTableOrderingComposer,
          $$OfficeInboxStatesTableAnnotationComposer,
          $$OfficeInboxStatesTableCreateCompanionBuilder,
          $$OfficeInboxStatesTableUpdateCompanionBuilder,
          (
            OfficeInboxState,
            BaseReferences<
              _$WorkerDatabase,
              $OfficeInboxStatesTable,
              OfficeInboxState
            >,
          ),
          OfficeInboxState,
          PrefetchHooks Function()
        > {
  $$OfficeInboxStatesTableTableManager(
    _$WorkerDatabase db,
    $OfficeInboxStatesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfficeInboxStatesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfficeInboxStatesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfficeInboxStatesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<bool> partial = const Value.absent(),
                Value<String?> cursor = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeInboxStatesCompanion(
                ownerScope: ownerScope,
                partial: partial,
                cursor: cursor,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                Value<bool> partial = const Value.absent(),
                Value<String?> cursor = const Value.absent(),
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => OfficeInboxStatesCompanion.insert(
                ownerScope: ownerScope,
                partial: partial,
                cursor: cursor,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfficeInboxStatesTable, OfficeInboxState>(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $OfficeInboxStatesTable,
                    OfficeInboxState
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfficeInboxStatesTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $OfficeInboxStatesTable,
      OfficeInboxState,
      $$OfficeInboxStatesTableFilterComposer,
      $$OfficeInboxStatesTableOrderingComposer,
      $$OfficeInboxStatesTableAnnotationComposer,
      $$OfficeInboxStatesTableCreateCompanionBuilder,
      $$OfficeInboxStatesTableUpdateCompanionBuilder,
      (
        OfficeInboxState,
        BaseReferences<
          _$WorkerDatabase,
          $OfficeInboxStatesTable,
          OfficeInboxState
        >,
      ),
      OfficeInboxState,
      PrefetchHooks Function()
    >;
typedef $$OfficeReviewCacheTableCreateCompanionBuilder =
    OfficeReviewCacheCompanion Function({
      required String ownerScope,
      required String reviewId,
      required String review,
      required String receipt,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$OfficeReviewCacheTableUpdateCompanionBuilder =
    OfficeReviewCacheCompanion Function({
      Value<String> ownerScope,
      Value<String> reviewId,
      Value<String> review,
      Value<String> receipt,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$OfficeReviewCacheTableFilterComposer
    extends Composer<_$WorkerDatabase, $OfficeReviewCacheTable> {
  $$OfficeReviewCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reviewId => $composableBuilder(
    column: $table.reviewId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get review => $composableBuilder(
    column: $table.review,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get receipt => $composableBuilder(
    column: $table.receipt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfficeReviewCacheTableOrderingComposer
    extends Composer<_$WorkerDatabase, $OfficeReviewCacheTable> {
  $$OfficeReviewCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reviewId => $composableBuilder(
    column: $table.reviewId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get review => $composableBuilder(
    column: $table.review,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get receipt => $composableBuilder(
    column: $table.receipt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfficeReviewCacheTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $OfficeReviewCacheTable> {
  $$OfficeReviewCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reviewId =>
      $composableBuilder(column: $table.reviewId, builder: (column) => column);

  GeneratedColumn<String> get review =>
      $composableBuilder(column: $table.review, builder: (column) => column);

  GeneratedColumn<String> get receipt =>
      $composableBuilder(column: $table.receipt, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$OfficeReviewCacheTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $OfficeReviewCacheTable,
          OfficeReviewCacheData,
          $$OfficeReviewCacheTableFilterComposer,
          $$OfficeReviewCacheTableOrderingComposer,
          $$OfficeReviewCacheTableAnnotationComposer,
          $$OfficeReviewCacheTableCreateCompanionBuilder,
          $$OfficeReviewCacheTableUpdateCompanionBuilder,
          (
            OfficeReviewCacheData,
            BaseReferences<
              _$WorkerDatabase,
              $OfficeReviewCacheTable,
              OfficeReviewCacheData
            >,
          ),
          OfficeReviewCacheData,
          PrefetchHooks Function()
        > {
  $$OfficeReviewCacheTableTableManager(
    _$WorkerDatabase db,
    $OfficeReviewCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfficeReviewCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OfficeReviewCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OfficeReviewCacheTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> reviewId = const Value.absent(),
                Value<String> review = const Value.absent(),
                Value<String> receipt = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeReviewCacheCompanion(
                ownerScope: ownerScope,
                reviewId: reviewId,
                review: review,
                receipt: receipt,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String reviewId,
                required String review,
                required String receipt,
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => OfficeReviewCacheCompanion.insert(
                ownerScope: ownerScope,
                reviewId: reviewId,
                review: review,
                receipt: receipt,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$OfficeReviewCacheTable, OfficeReviewCacheData>(
                    table,
                  ),
                  BaseReferences<
                    _$WorkerDatabase,
                    $OfficeReviewCacheTable,
                    OfficeReviewCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfficeReviewCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $OfficeReviewCacheTable,
      OfficeReviewCacheData,
      $$OfficeReviewCacheTableFilterComposer,
      $$OfficeReviewCacheTableOrderingComposer,
      $$OfficeReviewCacheTableAnnotationComposer,
      $$OfficeReviewCacheTableCreateCompanionBuilder,
      $$OfficeReviewCacheTableUpdateCompanionBuilder,
      (
        OfficeReviewCacheData,
        BaseReferences<
          _$WorkerDatabase,
          $OfficeReviewCacheTable,
          OfficeReviewCacheData
        >,
      ),
      OfficeReviewCacheData,
      PrefetchHooks Function()
    >;
typedef $$OfficeAcknowledgmentsTableCreateCompanionBuilder =
    OfficeAcknowledgmentsCompanion Function({
      required String ownerScope,
      required String target,
      required String command,
      Value<int> rowid,
    });
typedef $$OfficeAcknowledgmentsTableUpdateCompanionBuilder =
    OfficeAcknowledgmentsCompanion Function({
      Value<String> ownerScope,
      Value<String> target,
      Value<String> command,
      Value<int> rowid,
    });

class $$OfficeAcknowledgmentsTableFilterComposer
    extends Composer<_$WorkerDatabase, $OfficeAcknowledgmentsTable> {
  $$OfficeAcknowledgmentsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get target => $composableBuilder(
    column: $table.target,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get command => $composableBuilder(
    column: $table.command,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OfficeAcknowledgmentsTableOrderingComposer
    extends Composer<_$WorkerDatabase, $OfficeAcknowledgmentsTable> {
  $$OfficeAcknowledgmentsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get target => $composableBuilder(
    column: $table.target,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get command => $composableBuilder(
    column: $table.command,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OfficeAcknowledgmentsTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $OfficeAcknowledgmentsTable> {
  $$OfficeAcknowledgmentsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get target =>
      $composableBuilder(column: $table.target, builder: (column) => column);

  GeneratedColumn<String> get command =>
      $composableBuilder(column: $table.command, builder: (column) => column);
}

class $$OfficeAcknowledgmentsTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $OfficeAcknowledgmentsTable,
          OfficeAcknowledgment,
          $$OfficeAcknowledgmentsTableFilterComposer,
          $$OfficeAcknowledgmentsTableOrderingComposer,
          $$OfficeAcknowledgmentsTableAnnotationComposer,
          $$OfficeAcknowledgmentsTableCreateCompanionBuilder,
          $$OfficeAcknowledgmentsTableUpdateCompanionBuilder,
          (
            OfficeAcknowledgment,
            BaseReferences<
              _$WorkerDatabase,
              $OfficeAcknowledgmentsTable,
              OfficeAcknowledgment
            >,
          ),
          OfficeAcknowledgment,
          PrefetchHooks Function()
        > {
  $$OfficeAcknowledgmentsTableTableManager(
    _$WorkerDatabase db,
    $OfficeAcknowledgmentsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OfficeAcknowledgmentsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$OfficeAcknowledgmentsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$OfficeAcknowledgmentsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> target = const Value.absent(),
                Value<String> command = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OfficeAcknowledgmentsCompanion(
                ownerScope: ownerScope,
                target: target,
                command: command,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String target,
                required String command,
                Value<int> rowid = const Value.absent(),
              }) => OfficeAcknowledgmentsCompanion.insert(
                ownerScope: ownerScope,
                target: target,
                command: command,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $OfficeAcknowledgmentsTable,
                    OfficeAcknowledgment
                  >(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $OfficeAcknowledgmentsTable,
                    OfficeAcknowledgment
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OfficeAcknowledgmentsTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $OfficeAcknowledgmentsTable,
      OfficeAcknowledgment,
      $$OfficeAcknowledgmentsTableFilterComposer,
      $$OfficeAcknowledgmentsTableOrderingComposer,
      $$OfficeAcknowledgmentsTableAnnotationComposer,
      $$OfficeAcknowledgmentsTableCreateCompanionBuilder,
      $$OfficeAcknowledgmentsTableUpdateCompanionBuilder,
      (
        OfficeAcknowledgment,
        BaseReferences<
          _$WorkerDatabase,
          $OfficeAcknowledgmentsTable,
          OfficeAcknowledgment
        >,
      ),
      OfficeAcknowledgment,
      PrefetchHooks Function()
    >;
typedef $$ReceiptEvidenceCacheTableCreateCompanionBuilder =
    ReceiptEvidenceCacheCompanion Function({
      required String ownerScope,
      required String receiptId,
      required String manifest,
      required DateTime checkedAt,
      Value<int> rowid,
    });
typedef $$ReceiptEvidenceCacheTableUpdateCompanionBuilder =
    ReceiptEvidenceCacheCompanion Function({
      Value<String> ownerScope,
      Value<String> receiptId,
      Value<String> manifest,
      Value<DateTime> checkedAt,
      Value<int> rowid,
    });

class $$ReceiptEvidenceCacheTableFilterComposer
    extends Composer<_$WorkerDatabase, $ReceiptEvidenceCacheTable> {
  $$ReceiptEvidenceCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get manifest => $composableBuilder(
    column: $table.manifest,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReceiptEvidenceCacheTableOrderingComposer
    extends Composer<_$WorkerDatabase, $ReceiptEvidenceCacheTable> {
  $$ReceiptEvidenceCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get manifest => $composableBuilder(
    column: $table.manifest,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get checkedAt => $composableBuilder(
    column: $table.checkedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReceiptEvidenceCacheTableAnnotationComposer
    extends Composer<_$WorkerDatabase, $ReceiptEvidenceCacheTable> {
  $$ReceiptEvidenceCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get ownerScope => $composableBuilder(
    column: $table.ownerScope,
    builder: (column) => column,
  );

  GeneratedColumn<String> get receiptId =>
      $composableBuilder(column: $table.receiptId, builder: (column) => column);

  GeneratedColumn<String> get manifest =>
      $composableBuilder(column: $table.manifest, builder: (column) => column);

  GeneratedColumn<DateTime> get checkedAt =>
      $composableBuilder(column: $table.checkedAt, builder: (column) => column);
}

class $$ReceiptEvidenceCacheTableTableManager
    extends
        RootTableManager<
          _$WorkerDatabase,
          $ReceiptEvidenceCacheTable,
          ReceiptEvidenceCacheData,
          $$ReceiptEvidenceCacheTableFilterComposer,
          $$ReceiptEvidenceCacheTableOrderingComposer,
          $$ReceiptEvidenceCacheTableAnnotationComposer,
          $$ReceiptEvidenceCacheTableCreateCompanionBuilder,
          $$ReceiptEvidenceCacheTableUpdateCompanionBuilder,
          (
            ReceiptEvidenceCacheData,
            BaseReferences<
              _$WorkerDatabase,
              $ReceiptEvidenceCacheTable,
              ReceiptEvidenceCacheData
            >,
          ),
          ReceiptEvidenceCacheData,
          PrefetchHooks Function()
        > {
  $$ReceiptEvidenceCacheTableTableManager(
    _$WorkerDatabase db,
    $ReceiptEvidenceCacheTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReceiptEvidenceCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReceiptEvidenceCacheTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$ReceiptEvidenceCacheTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> ownerScope = const Value.absent(),
                Value<String> receiptId = const Value.absent(),
                Value<String> manifest = const Value.absent(),
                Value<DateTime> checkedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReceiptEvidenceCacheCompanion(
                ownerScope: ownerScope,
                receiptId: receiptId,
                manifest: manifest,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String ownerScope,
                required String receiptId,
                required String manifest,
                required DateTime checkedAt,
                Value<int> rowid = const Value.absent(),
              }) => ReceiptEvidenceCacheCompanion.insert(
                ownerScope: ownerScope,
                receiptId: receiptId,
                manifest: manifest,
                checkedAt: checkedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $ReceiptEvidenceCacheTable,
                    ReceiptEvidenceCacheData
                  >(table),
                  BaseReferences<
                    _$WorkerDatabase,
                    $ReceiptEvidenceCacheTable,
                    ReceiptEvidenceCacheData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReceiptEvidenceCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$WorkerDatabase,
      $ReceiptEvidenceCacheTable,
      ReceiptEvidenceCacheData,
      $$ReceiptEvidenceCacheTableFilterComposer,
      $$ReceiptEvidenceCacheTableOrderingComposer,
      $$ReceiptEvidenceCacheTableAnnotationComposer,
      $$ReceiptEvidenceCacheTableCreateCompanionBuilder,
      $$ReceiptEvidenceCacheTableUpdateCompanionBuilder,
      (
        ReceiptEvidenceCacheData,
        BaseReferences<
          _$WorkerDatabase,
          $ReceiptEvidenceCacheTable,
          ReceiptEvidenceCacheData
        >,
      ),
      ReceiptEvidenceCacheData,
      PrefetchHooks Function()
    >;

class $WorkerDatabaseManager {
  final _$WorkerDatabase _db;
  $WorkerDatabaseManager(this._db);
  $$CachedOrdersTableTableManager get cachedOrders =>
      $$CachedOrdersTableTableManager(_db, _db.cachedOrders);
  $$ReceiptDraftsTableTableManager get receiptDrafts =>
      $$ReceiptDraftsTableTableManager(_db, _db.receiptDrafts);
  $$LocalReceiptsTableTableManager get localReceipts =>
      $$LocalReceiptsTableTableManager(_db, _db.localReceipts);
  $$SyncedReceiptsTableTableManager get syncedReceipts =>
      $$SyncedReceiptsTableTableManager(_db, _db.syncedReceipts);
  $$ReceivingCursorsTableTableManager get receivingCursors =>
      $$ReceivingCursorsTableTableManager(_db, _db.receivingCursors);
  $$ReceiptPhotosTableTableManager get receiptPhotos =>
      $$ReceiptPhotosTableTableManager(_db, _db.receiptPhotos);
  $$ReceiptPhotoBytesTableTableManager get receiptPhotoBytes =>
      $$ReceiptPhotoBytesTableTableManager(_db, _db.receiptPhotoBytes);
  $$DispatchStocksTableTableManager get dispatchStocks =>
      $$DispatchStocksTableTableManager(_db, _db.dispatchStocks);
  $$StockAgeCacheTableTableManager get stockAgeCache =>
      $$StockAgeCacheTableTableManager(_db, _db.stockAgeCache);
  $$DispatchDraftsTableTableManager get dispatchDrafts =>
      $$DispatchDraftsTableTableManager(_db, _db.dispatchDrafts);
  $$DeliveryNotesTableTableManager get deliveryNotes =>
      $$DeliveryNotesTableTableManager(_db, _db.deliveryNotes);
  $$DeliveryNoteBytesTableTableManager get deliveryNoteBytes =>
      $$DeliveryNoteBytesTableTableManager(_db, _db.deliveryNoteBytes);
  $$OfficeRepliesTableTableManager get officeReplies =>
      $$OfficeRepliesTableTableManager(_db, _db.officeReplies);
  $$OfficeInboxCacheTableTableManager get officeInboxCache =>
      $$OfficeInboxCacheTableTableManager(_db, _db.officeInboxCache);
  $$OfficeInboxStatesTableTableManager get officeInboxStates =>
      $$OfficeInboxStatesTableTableManager(_db, _db.officeInboxStates);
  $$OfficeReviewCacheTableTableManager get officeReviewCache =>
      $$OfficeReviewCacheTableTableManager(_db, _db.officeReviewCache);
  $$OfficeAcknowledgmentsTableTableManager get officeAcknowledgments =>
      $$OfficeAcknowledgmentsTableTableManager(_db, _db.officeAcknowledgments);
  $$ReceiptEvidenceCacheTableTableManager get receiptEvidenceCache =>
      $$ReceiptEvidenceCacheTableTableManager(_db, _db.receiptEvidenceCache);
}
