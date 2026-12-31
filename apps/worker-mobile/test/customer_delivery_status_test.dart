import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/customer_delivery_status.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/customer_delivery.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/offline/worker_database.dart';
import 'package:worker_mobile/shared/widgets/worker_photo_preview.dart';

void main() {
  for (final locale in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$locale ${scale}x status shows saved photo and keeps pending delivery distinct',
        (tester) async {
          final sync = _Sync();
          final photos = _Photos();
          addTearDown(sync.dispose);
          addTearDown(photos.dispose);
          await _pump(tester, sync, photos, locale, scale);
          final s = WorkerStrings.of(
            tester.element(find.byType(CustomerDeliveryStatus)),
          );
          expect(find.text(s.deliveryStatusSaved), findsOneWidget);
          await _reveal(tester, find.text('Ayar Safi'));
          expect(find.text('Ayar Safi'), findsOneWidget);
          expect(find.text(s.deliveryTimelineSubmitted), findsNothing);
          expect(
            find.text(s.deliveryShippingMarkValue('HK232')),
            findsOneWidget,
          );
          await _reveal(tester, find.byType(WorkerPhotoPreview));
          expect(
            tester.getSize(find.byType(WorkerPhotoPreview)),
            const Size(52, 52),
          );
          expect(photos.operationId, 'local-status');
          await tester.tap(find.byType(WorkerPhotoPreview));
          await tester.pumpAndSettle();
          expect(find.byType(InteractiveViewer), findsOneWidget);
          await tester.tap(
            find.byTooltip(
              MaterialLocalizations.of(
                tester.element(find.byType(Dialog)),
              ).closeButtonTooltip,
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(FilledButton, s.deliveryDone),
            findsOneWidget,
          );
          expect(sync.kicks, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final released in [false, true]) {
    testWidgets('Acknowledged status keeps released=$released state', (
      tester,
    ) async {
      final sync = _Sync(
        ack: ReceiptAcknowledgment.fromJson({
          'id': 'receipt',
          'receiptNo': 'RCPT-1',
          'source': 'customer_delivery',
          'warehouseId': 'warehouse',
          'stockState': released ? 'released' : 'held',
          'findings': [],
          'lines': [],
        }),
      );
      final photos = _Photos(uploaded: true);
      addTearDown(sync.dispose);
      addTearDown(photos.dispose);
      await _pump(tester, sync, photos, 'en', 1);
      final s = WorkerStrings.of(
        tester.element(find.byType(CustomerDeliveryStatus)),
      );
      expect(find.text(s.deliveryStatusSaved), findsNothing);
      await _reveal(tester, find.byType(WorkerPhotoPreview));
      expect(find.text(s.photoUploaded), findsOneWidget);
      expect(find.text(s.deliveryStatusWaiting), findsNothing);
      if (released) {
        await _reveal(tester, find.text(s.deliveryTimelineReleased).first);
        expect(find.text(s.deliveryHeldLabel), findsNothing);
      } else {
        await _reveal(tester, find.text(s.deliveryHeldLabel));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Failed receipt and photo retain independent retry actions', (
    tester,
  ) async {
    final sync = _Sync(failed: true);
    final photos = _Photos(failed: true);
    addTearDown(sync.dispose);
    addTearDown(photos.dispose);
    await _pump(tester, sync, photos, 'en', 2);
    final s = WorkerStrings.of(
      tester.element(find.byType(CustomerDeliveryStatus)),
    );
    await _reveal(tester, find.text(s.deliveryRetryPhoto));
    await tester.tap(find.text(s.deliveryRetryPhoto));
    expect(photos.retried, ['photo']);
    await tester.tap(find.widgetWithText(TextButton, s.deliverySyncWhenOnline));
    expect(sync.kicks, 1);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(
  WidgetTester tester,
  _Sync sync,
  _Photos photos,
  String locale,
  double scale,
) async {
  await tester.binding.setSurfaceSize(const Size(402, 874));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(locale),
      theme: workerTheme(Locale(locale)),
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      supportedLocales: WorkerStrings.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: CustomerDeliveryStatus(
        initial: sync.receipt,
        sync: sync,
        photos: photos,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  final scroll = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scroll).position.jumpTo(0);
  await tester.pumpAndSettle();
  for (var n = 0; finder.evaluate().isEmpty && n < 35; n++) {
    await tester.drag(scroll, const Offset(0, -180));
    await tester.pumpAndSettle();
  }
  expect(finder, findsWidgets);
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

class _Sync extends ChangeNotifier implements ReceiptSyncController {
  _Sync({ReceiptAcknowledgment? ack, bool failed = false}) {
    final draft = CustomerDelivery({
      'clientOperationId': 'local-status',
      'source': 'customer_delivery',
      'receivedAt': '2026-12-31T16:37:00Z',
      'customerName': 'Ayar Safi',
      'shippingMark': 'HK232',
      'lines': [
        {
          'receiptLineId': 'row',
          'description': 'Printer',
          'cartons': 3,
          'condition': 'ok',
        },
      ],
    });
    receipt = LocalReceipt(
      draft.historyOrder,
      draft.payload('warehouse'),
      acknowledgment: ack,
      failureStatus: failed ? 503 : null,
    );
  }
  late final LocalReceipt receipt;
  int kicks = 0;
  @override
  bool get busy => false;
  @override
  Future<List<LocalReceipt>> history() async => [receipt];
  @override
  Future<ReceiptAcknowledgment?> currentReceipt(
    ReceiptAcknowledgment ack,
  ) async => ack;
  @override
  void kick() {
    kicks++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Photos extends ChangeNotifier implements ReceiptPhotoController {
  _Photos({this.uploaded = false, this.failed = false});
  final bool uploaded;
  final bool failed;
  String? operationId;
  final retried = <String>[];
  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async {
    this.operationId = operationId;
    return [
      ReceiptPhoto(
        id: 'photo',
        ownerScope: 'owner',
        operationId: 'local-status',
        orderLineId: 'row',
        kind: 'line',
        capturedAt: DateTime(2026),
        retryable: true,
        fileId: uploaded ? 'file' : null,
        failureStatus: failed ? 503 : null,
      ),
    ];
  }

  @override
  Future<Uint8List?> preview(ReceiptPhoto photo) async =>
      image.encodeJpg(image.Image(width: 3, height: 4));
  @override
  Future<void> retryPhoto(String id) async {
    retried.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
