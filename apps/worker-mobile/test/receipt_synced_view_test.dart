import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_status_panel.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x separates receipt sync, office findings and pending photos',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final order = fixtureOrder();
          final lines = [
            {
              'orderLineId': 'line-one',
              'cartons': 4,
              'unitsPerCarton': 2,
              'totalUnits': 8,
              'condition': 'ok',
              'weightKg': 20,
            },
          ];
          final receipt = LocalReceipt(
            order,
            {
              'clientOperationId': 'draft',
              'workerNote': 'Saved receipt note',
              'lines': lines,
            },
            acknowledgment: ReceiptAcknowledgment.fromJson({
              'id': 'receipt-id',
              'receiptNo': 'RCPT-000006',
              'orderId': order.id,
              'warehouseId': 'yiwu',
              'orderStatus': 'received',
              'lines': lines,
              'findings': [
                {'kind': 'measurement'},
              ],
            }),
          );
          final photos = _Photos();
          addTearDown(photos.dispose);
          var done = 0;
          final locale = Locale(language);
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              theme: workerTheme(locale),
              supportedLocales: WorkerStrings.supportedLocales,
              localizationsDelegates: WorkerStrings.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: Scaffold(
                body: ReceiptStatusPanel(
                  initialReceipt: receipt,
                  photos: photos,
                  onDone: () => done++,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(ReceiptStatusPanel)),
          );
          expect(find.text(s.localReceiptSynced), findsOneWidget);
          expect(find.text(s.receiptStockUpdated), findsOneWidget);
          Future<void> show(Finder finder) async {
            for (var i = 0; finder.evaluate().isEmpty && i < 40; i++) {
              await tester.drag(
                find.byType(Scrollable).first,
                const Offset(0, -120),
              );
              await tester.pumpAndSettle();
            }
            expect(finder, findsWidgets);
            await tester.ensureVisible(finder.first);
            await tester.pumpAndSettle();
          }

          await show(find.text(s.receiptOfficeFindings));
          expect(find.text(s.syncedOfficeReviewNeeded), findsOneWidget);
          await show(find.text(s.deliveryNoteText));
          await tester.tap(find.text(s.deliveryNoteText));
          await tester.pumpAndSettle();
          expect(find.byType(SelectableText), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          await tester.tap(find.byType(CloseButton));
          await tester.pumpAndSettle();
          await show(find.text(s.photosStillUploading));
          expect(find.text(s.photosStillUploading), findsOneWidget);
          await show(find.text(s.reviewReceiptPhoto));
          final refresh = find.byTooltip(s.refreshEvidenceRequests);
          await tester.ensureVisible(refresh);
          await tester.pumpAndSettle();
          final before = photos.requestReads;
          await tester.tap(refresh);
          await tester.pumpAndSettle();
          expect(photos.requestReads, before + 1);
          photos.completeUpload();
          await tester.pumpAndSettle();
          expect(find.text(s.photosStillUploading), findsNothing);
          expect(find.textContaining(s.photoUploaded), findsWidgets);
          final back = find.widgetWithText(FilledButton, s.backToReceiving);
          expect(back.hitTestable(), findsOneWidget);
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(done, 1);
          expect(receipt.payload['workerNote'], 'Saved receipt note');
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

class _Photos extends ChangeNotifier implements ReceiptPhotoController {
  final entries = [
    ReceiptPhoto(
      id: 'pending',
      ownerScope: 'worker',
      operationId: 'draft',
      kind: 'receipt',
      capturedAt: DateTime.utc(2026),
      retryable: true,
    ),
    ReceiptPhoto(
      id: 'uploaded',
      ownerScope: 'worker',
      operationId: 'draft',
      kind: 'supplierReceipt',
      fileId: 'file-invoice',
      capturedAt: DateTime.utc(2026),
      retryable: true,
    ),
  ];
  var requestReads = 0;
  void completeUpload() {
    entries[0] = entries[0].copyWith(fileId: const Value('uploaded-receipt'));
    notifyListeners();
  }

  @override
  String? get uploadingId => null;
  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async => List.of(entries);
  @override
  Future<List<ReceiptEvidenceRequest>> requests(
    ReceiptAcknowledgment ack,
  ) async {
    requestReads++;
    return [];
  }

  @override
  Future<ReceiptEvidenceManifest?> evidence(String receiptId) async => null;
  @override
  Future<Uint8List?> preview(ReceiptPhoto photo) async => base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNIaXADAAJ2ASsO52GHAAAAAElFTkSuQmCC',
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
