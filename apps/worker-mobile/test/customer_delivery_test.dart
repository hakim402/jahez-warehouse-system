import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/offline/customer_delivery.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

CustomerDelivery sample() {
  final draft = CustomerDelivery.create();
  draft.data['proposedCustomerName'] = 'Atlas Export';
  draft.lines.addAll([
    {
      ...CustomerDelivery.newLine(),
      'description': 'USB wall chargers',
      'cartons': 20,
      'cbmBasis': 'row_total',
      'cbmValue': 3.32,
    },
    {
      ...CustomerDelivery.newLine(),
      'description': 'Spare USB-C cables',
      'cartons': 2,
      'declaredCartons': 3,
      'cbmBasis': 'row_total',
      'cbmValue': 0.804,
    },
  ]);
  return draft;
}

void main() {
  test('measurement basis uses actual counts and unknown stays unknown', () {
    final d = sample();
    expect(d.valid, isTrue);
    expect(d.cartons, 22);
    expect(d.cbm, closeTo(4.124, 1e-9));
    final row = d.lines.last;
    row.addAll({'cbmBasis': 'per_carton', 'cbmValue': 0.402});
    expect(d.cbm, closeTo(4.124, 1e-9));
    row.remove('cbmValue');
    row.addAll({
      'cbmBasis': 'per_carton_dimensions',
      'lengthCm': 100,
      'widthCm': 60,
      'heightCm': 67,
    });
    expect(d.cbm, closeTo(4.124, 1e-9));
    row.remove('cbmBasis');
    expect(d.incomplete, isTrue);
    expect(d.cbm, 3.32);
  });
  test(
    'direct draft and photo ids stay scoped and excluded from PO queue',
    () async {
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = ReceivingStore(db);
      final photos = ReceiptPhotoStore(db);
      final d = sample();
      await store.saveCustomerDraft('scope', d, () => true);
      final restored = (await store.customerDrafts('scope')).single;
      expect(restored.id, d.id);
      expect(
        restored.lines.last['receiptLineId'],
        d.lines.last['receiptLineId'],
      );
      expect(await store.customerDrafts('other'), isEmpty);
      expect((await store.read('scope')).drafts, isEmpty);
      await photos.addCustomerEvidence(
        scope: 'scope',
        owner: 'owner',
        operationId: d.id,
        lineId: d.lines.last['receiptLineId'] as String,
        kind: ReceiptPhotoKind.piece,
        jpeg: Uint8List.fromList([1, 2]),
        active: () => true,
      );
      final photo = (await photos.list('owner')).single;
      expect(photo.orderLineId, d.lines.last['receiptLineId']);
      expect(await photos.list('other'), isEmpty);
      expect(await photos.bytes('owner', photo.id), [1, 2]);
    },
  );
}
