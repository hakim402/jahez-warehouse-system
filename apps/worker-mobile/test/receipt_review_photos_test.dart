import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/photos/receipt_photo_evidence.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  testWidgets('removing a receipt thumbnail keeps the other draft evidence', (
    tester,
  ) async {
    final photos = _ReviewPhotos();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: ReceiptPhotoEvidence(
            controller: photos,
            order: fixtureOrder(),
            kinds: const [ReceiptPhotoKind.receipt],
            compact: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final remove = find.byTooltip('Remove photo');
    expect(photos.requestedOrder, 'order-one');
    expect(remove, findsNWidgets(2));
    expect(tester.getCenter(remove.first).dy, tester.getCenter(remove.last).dy);
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(remove, findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(remove, findsNothing);
    expect(photos.entries.single.kind, 'damage');
    expect(find.text('Add receipt photo'), findsOneWidget);
  });
}

class _ReviewPhotos extends ChangeNotifier implements ReceiptPhotoController {
  final entries = [
    for (final (id, kind) in [
      ('first', 'receipt'),
      ('second', 'receipt'),
      ('damage', 'damage'),
    ])
      ReceiptPhoto(
        id: id,
        ownerScope: 'worker',
        operationId: 'draft',
        kind: kind,
        orderLineId: kind == 'damage' ? 'line-one' : null,
        capturedAt: DateTime.utc(2026),
        retryable: true,
      ),
  ];
  String? requestedOrder;

  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async {
    requestedOrder = orderId;
    return List.of(entries);
  }

  @override
  Future<Uint8List?> bytes(String id) async => null;

  @override
  Future<void> removeDraft(String id) async {
    entries.removeWhere((photo) => photo.id == id);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
