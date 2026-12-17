import 'dart:typed_data';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/photos/receipt_photo_evidence.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      'supplier paperwork reuses the photo rows and picker in $language',
      (tester) async {
        final photos = _ReviewPhotos()..entries.clear();
        addTearDown(photos.dispose);
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReceiptPhotoEvidence(
                  controller: photos,
                  order: fixtureOrder(),
                  compact: true,
                  kinds: const [
                    ReceiptPhotoKind.receipt,
                    ReceiptPhotoKind.supplierReceipt,
                    ReceiptPhotoKind.supplierInvoice,
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(ReceiptPhotoEvidence));
        final strings = WorkerStrings.of(context);
        expect(find.text(strings.supplierReceiptPhoto), findsOneWidget);
        expect(find.text(strings.supplierInvoicePhoto), findsOneWidget);
        expect(
          Directionality.of(context),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.tap(find.text(strings.supplierInvoicePhoto));
        await tester.pumpAndSettle();
        expect(find.text(strings.photoLibrary), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('expanded product groups evidence under its capture action', (
    tester,
  ) async {
    final photos = _ReviewPhotos();
    photos.entries[2] = photos.entries[2].copyWith(
      fileId: const Value('uploaded-damage'),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: ReceiptPhotoEvidence(
            controller: photos,
            order: fixtureOrder(),
            operationId: 'draft',
            orderLineId: 'line-one',
            kinds: const [
              ReceiptPhotoKind.line,
              ReceiptPhotoKind.piece,
              ReceiptPhotoKind.damage,
            ],
            damageNeeded: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(photos.previewed, ['uploaded-damage']);
    expect(
      tester.getTopLeft(find.byType(Image)).dy,
      greaterThan(tester.getBottomLeft(find.text('Damage photo')).dy),
    );
    expect(find.text('Damage photo needed'), findsNothing);
    expect(find.text('Piece photo'), findsOneWidget);
    await tester.tap(find.text('Item photo'));
    await tester.pumpAndSettle();
    expect(find.text('Choose from photos'), findsOneWidget);
  });

  testWidgets(
    'confirmed gallery loads both uploaded files once across sync notifications',
    (tester) async {
      final photos = _ReviewPhotos();
      for (var i = 0; i < 2; i++) {
        photos.entries[i] = photos.entries[i].copyWith(
          fileId: Value('file-$i'),
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: Scaffold(
            body: ReceiptPhotoEvidence(
              controller: photos,
              order: fixtureOrder(),
              kinds: const [ReceiptPhotoKind.receipt],
              operationId: 'draft',
              compact: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      photos.refresh();
      await tester.pumpAndSettle();
      expect(photos.previewed, ['file-0', 'file-1']);
      expect(find.byType(Image), findsNWidgets(2));
      await tester.tap(find.byType(Image).first);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.byTooltip('Remove photo'), findsNothing);
    },
  );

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
  final previewed = <String?>[];
  void refresh() => notifyListeners();

  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async {
    requestedOrder = orderId;
    return List.of(entries);
  }

  @override
  Future<Uint8List?> preview(ReceiptPhoto photo) async {
    previewed.add(photo.fileId);
    return photo.fileId == null
        ? null
        : base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNIaXADAAJ2ASsO52GHAAAAAElFTkSuQmCC',
          );
  }

  @override
  Future<void> removeDraft(String id) async {
    entries.removeWhere((photo) => photo.id == id);
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
