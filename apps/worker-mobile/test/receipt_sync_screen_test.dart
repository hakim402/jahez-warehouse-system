import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;
import 'package:worker_mobile/shared/widgets/worker_photo_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_controller.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_screen.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/receiving/receiving_repository.dart';
import 'package:worker_mobile/features/receiving/screens/receipt_sync_screen.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/customer_delivery_status.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/offline/customer_delivery.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  Future<void> showScreen(
    WidgetTester tester,
    _Sync sync, {
    _Photos? photos,
    _Notes? notes,
    _Receiving? receiving,
    Locale locale = const Locale('en'),
    Size size = const Size(402, 1000),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(sync.dispose);
    if (photos != null) addTearDown(photos.dispose);
    if (notes != null) addTearDown(notes.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        theme: workerTheme(locale),
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ReceiptSyncScreen(
          sync: sync,
          receiving: receiving ?? _Receiving(),
          photos: photos,
          notes: notes,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
    }
    for (var i = 0; finder.evaluate().isEmpty && i < 20; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await tester.pumpAndSettle();
    }
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('keeps receipt, photo and delivery-note retries independent', (
    tester,
  ) async {
    final sync = _Sync();
    final photos = _Photos();
    final notes = _Notes();
    await showScreen(tester, sync, photos: photos, notes: notes);
    expect(find.text('Sync & uploads'), findsWidgets);
    expect(find.textContaining('Last checked at'), findsOneWidget);
    expect(find.textContaining('RCPT-000006'), findsOneWidget);
    expect(find.text('TEST-MARK'), findsNothing);
    await tapVisible(tester, find.byTooltip('More'));
    await tapVisible(tester, find.text('Receipts'));
    expect(find.text('Pending'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
    expect(find.text('Waiting for receipt'), findsOneWidget);
    expect(find.text('Upload interrupted'), findsOneWidget);

    await tapVisible(tester, find.widgetWithText(FilledButton, 'Sync now'));
    expect(sync.calls, 1);
    expect(sync.refreshRequested, isTrue);
    expect(photos.retries, 0);
    expect(notes.retries, 0);
    await tapVisible(tester, find.byKey(const ValueKey('retry-failed')));
    expect(photos.retries, 1);
    expect(sync.calls, 1);
    expect(notes.retries, 0);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Note'));
    await tapVisible(tester, find.widgetWithText(TextButton, 'Retry'));
    expect(notes.retries, 1);
    expect(find.byType(DeliveryNoteScreen), findsNothing);
    expect(photos.retries, 1);
    expect(sync.calls, 1);

    await tapVisible(tester, find.text('Note 7d2a9c10'));
    expect(find.byType(DeliveryNoteScreen), findsOneWidget);
    expect(find.text('Waiting to upload'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sync & uploads').first,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sync & uploads').hitTestable(), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language Photos groups receipt and review evidence with scoped retry',
      (tester) async {
        final draft = CustomerDelivery({
          'clientOperationId': 'customer-operation',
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
        final receipt = LocalReceipt(
          draft.historyOrder,
          draft.payload('yiwu'),
          acknowledgment: ReceiptAcknowledgment.fromJson({
            'id': 'customer-receipt',
            'receiptNo': 'RCPT-CUSTOMER',
            'source': 'customer_delivery',
            'warehouseId': 'yiwu',
            'findings': [],
            'lines': [],
            'stockState': 'held',
          }),
        );
        final sync = _Sync()..entries = [receipt];
        final photos = _Photos()
          ..previewBytes = image.encodeJpg(image.Image(width: 3, height: 4))
          ..entries = [
            ReceiptPhoto(
              id: 'saved',
              ownerScope: 'worker',
              operationId: draft.id,
              orderLineId: 'row',
              kind: 'line',
              capturedAt: DateTime.utc(2026),
              retryable: true,
              fileId: 'file',
            ),
            ReceiptPhoto(
              id: 'review',
              ownerScope: 'worker',
              operationId: 'review-operation',
              orderLineId: 'row',
              reviewReceiptId: 'customer-receipt',
              entityId: 'server-row',
              kind: 'cartonLabel',
              capturedAt: DateTime.utc(2026),
              retryable: true,
              failureStatus: 503,
            ),
            ReceiptPhoto(
              id: 'orphan',
              ownerScope: 'worker',
              operationId: 'orphan-operation',
              kind: 'line',
              capturedAt: DateTime.utc(2026),
              retryable: true,
            ),
          ];
        await showScreen(
          tester,
          sync,
          photos: photos,
          locale: Locale(language),
          size: const Size(402, 874),
          textScale: 2,
        );
        final strings = WorkerStrings.of(
          tester.element(find.byType(ReceiptSyncScreen)),
        );
        await tapVisible(
          tester,
          find.widgetWithText(ChoiceChip, strings.photosTitle),
        );
        tester.view.physicalSize = const Size(320, 874);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text('Ayar Safi'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Ayar Safi'), findsOneWidget);
        expect(find.text('RCPT-CUSTOMER · HK232'), findsOneWidget);
        expect(find.text(strings.syncPhotoGroupCount(3, 2)), findsOneWidget);
        final retry = find.byKey(const ValueKey('retry-review'));
        await tapVisible(tester, retry);
        expect(photos.retriedIds, ['review']);
        expect(sync.calls, 0);
        expect(find.byKey(const ValueKey('retry-saved')), findsNothing);
        await tapVisible(tester, find.text('RCPT-CUSTOMER · HK232'));
        expect(find.byType(CustomerDeliveryStatus), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Photos uses current draft context and keeps missing context visible',
    (tester) async {
      final draft = CustomerDelivery({
        'clientOperationId': 'operation',
        'source': 'customer_delivery',
        'customerName': 'Draft customer',
        'shippingMark': 'DRAFT-MARK',
        'lines': [
          {'receiptLineId': 'row', 'description': 'Printer', 'cartons': 1},
        ],
      });
      final receiving = _Receiving()..drafts = [draft];
      final photos = _Photos();
      await showScreen(tester, _Sync(), photos: photos, receiving: receiving);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
      expect(find.text('Draft customer'), findsOneWidget);
      expect(find.text('LOCAL-OPERATION · DRAFT-MARK'), findsOneWidget);
      receiving.failRead = true;
      photos.refresh();
      await tester.pumpAndSettle();
      expect(find.text('LOCAL-OPERATION'), findsOneWidget);
      expect(find.byKey(const ValueKey('retry-failed')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Photos read failure does not report all photos sent', (
    tester,
  ) async {
    final photos = _Photos()..failRead = true;
    await showScreen(tester, _Sync(), photos: photos);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
    final strings = WorkerStrings.of(
      tester.element(find.byType(ReceiptSyncScreen)),
    );
    expect(find.text(strings.draftStorageError), findsOneWidget);
    expect(find.text(strings.syncPhotosCurrent), findsNothing);
    expect(find.text(strings.syncNoPhotos), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uploaded Photos thumbnail opens the original in a zoom view', (
    tester,
  ) async {
    final photos = _Photos()
      ..previewBytes = image.encodeJpg(image.Image(width: 3, height: 4))
      ..entries = [
        ReceiptPhoto(
          id: 'uploaded-photo',
          ownerScope: 'worker',
          operationId: 'operation',
          kind: 'line',
          fileId: 'private-photo-file',
          capturedAt: DateTime.utc(2026),
          retryable: true,
        ),
      ];
    await showScreen(tester, _Sync(), photos: photos);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
    final thumbnail = find.descendant(
      of: find.byType(WorkerPhotoPreview),
      matching: find.byType(Image),
    );
    expect(thumbnail, findsOneWidget);
    expect(find.text('Uploaded'), findsOneWidget);
    await tapVisible(tester, thumbnail);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(
      find.byTooltip(
        MaterialLocalizations.of(
          tester.element(find.byType(Dialog)),
        ).closeButtonTooltip,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loads current release separately from the held replay', (
    tester,
  ) async {
    final sync = _Sync();
    final receipt = sync.entries.last;
    final original = ReceiptAcknowledgment.fromJson({
      ...receipt.acknowledgment!.toJson(),
      'stockState': 'held',
    });
    sync.entries[1] = LocalReceipt(
      receipt.order,
      receipt.payload,
      acknowledgment: original,
    );
    sync.current = original;
    await showScreen(tester, sync);
    await tapVisible(tester, find.textContaining(receipt.reference));
    expect(find.text('Submitted to office'), findsOneWidget);
    expect(find.textContaining('Held for office review'), findsOneWidget);
    sync.current = ReceiptAcknowledgment.fromJson({
      ...original.toJson(),
      'stockState': 'released',
      'stockMovements': [
        {'cartons': 3},
      ],
    });
    sync.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Released to stock'), findsOneWidget);
    expect(find.text('3 cartons'), findsOneWidget);
    expect(original.stockState, 'held');
  });

  testWidgets('shows an office paperwork request and limited upload success', (
    tester,
  ) async {
    final sync = _Sync();
    final receipt = sync.entries.last;
    final photos = _Photos()
      ..evidenceRequests = [
        (kind: ReceiptPhotoKind.supplierInvoice, receiptLineId: null),
      ];
    await showScreen(tester, sync, photos: photos);
    await tapVisible(tester, find.textContaining(receipt.reference));
    final requested = find.text('Requested by office · Supplier invoice');
    await tester.scrollUntilVisible(requested, 140);
    expect(requested, findsOneWidget);
    expect(find.text('Upload unconfirmed on this device'), findsOneWidget);
    photos.entries.add(
      ReceiptPhoto(
        id: 'private-invoice',
        ownerScope: 'worker',
        operationId: receipt.operationId,
        kind: 'supplierInvoice',
        capturedAt: DateTime.utc(2026),
        retryable: true,
        fileId: 'limited-ack',
        entityId: receipt.acknowledgment!.id,
      ),
    );
    photos.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Upload unconfirmed on this device'), findsNothing);
    expect(find.text('Uploaded'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens receipt details and distinguishes review from failure', (
    tester,
  ) async {
    final sync = _Sync()
      ..entries.addAll([
        _receipt('review', review: true),
        _receipt('failed', failed: true),
      ]);
    await showScreen(tester, sync);
    await tapVisible(tester, find.byTooltip('More'));
    await tapVisible(tester, find.text('Receipts'));
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    await tapVisible(tester, find.textContaining('RCPT-000006'));
    expect(find.text('Receipt synced'), findsOneWidget);
    expect(find.text('Stock updated.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Sync & uploads'), findsWidgets);
    expect(sync.calls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows empty and storage-error states without losing sync action',
    (tester) async {
      final sync = _Sync()..entries.clear();
      final photos = _Photos()..entries.clear();
      final notes = _Notes()..entries.clear();
      await showScreen(tester, sync, photos: photos, notes: notes);
      expect(find.text('No receipts yet'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Photos'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Note'), findsOneWidget);
      sync.failRead = true;
      sync.refresh();
      await tester.pumpAndSettle();
      final strings = WorkerStrings.of(
        tester.element(find.byType(ReceiptSyncScreen)),
      );
      expect(find.text(strings.draftStorageError), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Check again'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'disables receipt sync and photo retry during their active work',
    (tester) async {
      final sync = _Sync();
      final photos = _Photos();
      await showScreen(tester, sync, photos: photos);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
      sync.isBusy = true;
      sync.refresh();
      photos.activeUpload = 'waiting';
      photos.refresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Sync now'))
            .onPressed,
        isNull,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('retry-failed')));
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('retry-failed')))
            .onPressed,
        isNull,
      );
      expect(find.text('Uploading'), findsWidgets);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('does not retry photos rejected for office review', (
    tester,
  ) async {
    final photos = _Photos()
      ..entries = [
        ReceiptPhoto(
          id: 'rejected',
          ownerScope: 'worker',
          operationId: 'operation',
          kind: 'damage',
          capturedAt: DateTime.utc(2026),
          failureStatus: 403,
          retryable: false,
        ),
      ];
    await showScreen(tester, _Sync(), photos: photos);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Photos'));
    expect(find.text('Upload needs review'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
    expect(find.text('Retry photos'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('supports narrow $language layout with enlarged text', (
      tester,
    ) async {
      final sync = _Sync()..entries.add(_receipt('review', review: true));
      await showScreen(
        tester,
        sync,
        photos: _Photos(),
        notes: _Notes(),
        locale: Locale(language),
        size: const Size(320, 740),
        textScale: 1.5,
      );
      final strings = WorkerStrings.of(
        tester.element(find.byType(ReceiptSyncScreen)),
      );
      await tapVisible(
        tester,
        find.widgetWithText(ChoiceChip, strings.syncTabNote),
      );
      await tester.scrollUntilVisible(
        find.text(strings.deliveryNoteReference('7d2a9c10')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        Directionality.of(tester.element(find.byType(ReceiptSyncScreen))),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
    });
  }

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language empty filters use the shared illustrated state', (
      tester,
    ) async {
      final sync = _Sync()..entries.clear();
      final photos = _Photos()..entries.clear();
      final notes = _Notes()..entries.clear();
      await showScreen(
        tester,
        sync,
        photos: photos,
        notes: notes,
        locale: Locale(language),
        size: const Size(320, 740),
        textScale: 1.5,
      );
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceiptSyncScreen)),
      );
      Future<void> expectEmpty(String title) async {
        await tester.scrollUntilVisible(
          find.text(title),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
      }

      await expectEmpty(s.syncNoReceipts);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, s.photosTitle));
      await expectEmpty(s.syncNoPhotos);
      await tapVisible(tester, find.widgetWithText(ChoiceChip, s.syncTabNote));
      await expectEmpty(s.syncNoNotes);
      for (final option in [
        (s.syncFilterReceipts, s.syncNoReceipts),
        (s.workflowPendingOnDevice, s.workflowSyncEmpty),
        (s.syncFilterAttention, s.syncNothingAttention),
      ]) {
        await tapVisible(tester, find.byTooltip(s.syncFilterMore));
        await tapVisible(tester, find.text(option.$1));
        await expectEmpty(option.$2);
        expect(find.text(s.syncReceiptCount(0)), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('attention empty state waits for photo and note results', (
    tester,
  ) async {
    final photos = _Photos();
    final notes = _Notes();
    await showScreen(tester, _Sync(), photos: photos, notes: notes);
    await tapVisible(tester, find.byTooltip('More'));
    await tapVisible(tester, find.text('Needs attention'));
    expect(find.text('Nothing needs attention'), findsNothing);
    expect(find.text('Upload failed'), findsOneWidget);
    photos.entries.clear();
    photos.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsOneWidget);
    notes.entries.add(
      DeliveryNote(
        id: 'failed-note',
        ownerScope: 'worker',
        capturedAt: DateTime.utc(2026),
        retryable: true,
        failureStatus: 503,
      ),
    );
    notes.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsNothing);
    expect(find.text('Upload failed'), findsOneWidget);
    photos.failRead = true;
    notes.entries.removeLast();
    photos.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsNothing);
    final s = WorkerStrings.of(tester.element(find.byType(ReceiptSyncScreen)));
    expect(find.text(s.draftStorageError), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps tablet content constrained and scrollable', (
    tester,
  ) async {
    await showScreen(
      tester,
      _Sync(),
      photos: _Photos(),
      notes: _Notes(),
      size: const Size(820, 1180),
    );
    expect(tester.getSize(find.byType(ListView).first).width, 620);
    expect(find.widgetWithText(ChoiceChip, 'Note'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

LocalReceipt _receipt(
  String id, {
  bool synced = false,
  bool review = false,
  bool failed = false,
}) {
  final order = fixtureOrder();
  final lines = [
    {'orderLineId': 'line-one', 'cartons': 4, 'condition': 'ok'},
  ];
  return LocalReceipt(
    order,
    {'clientOperationId': id, 'lines': lines},
    needsReview: review,
    failureStatus: failed ? 409 : null,
    retryable: !failed,
    acknowledgment: synced
        ? ReceiptAcknowledgment.fromJson({
            'id': 'receipt-id',
            'receiptNo': 'RCPT-000006',
            'orderId': order.id,
            'warehouseId': 'yiwu',
            'orderStatus': 'received',
            'findings': [],
            'lines': lines,
          })
        : null,
  );
}

class _Sync extends ChangeNotifier implements ReceiptSyncController {
  var entries = [_receipt('pending'), _receipt('synced', synced: true)];
  ReceiptAcknowledgment? current;
  @override
  Future<ReceiptAcknowledgment?> currentReceipt(
    ReceiptAcknowledgment ack,
  ) async => current;
  var calls = 0;
  var refreshRequested = false;
  var failRead = false;
  var isBusy = false;

  void refresh() => notifyListeners();

  @override
  bool get busy => isBusy;

  @override
  bool? get lastCheckSucceeded => true;

  @override
  Future<List<LocalReceipt>> history() async {
    if (failRead) throw StateError('Synthetic storage failure');
    return List.of(entries);
  }

  @override
  Future<DateTime?> lastChecked() async => DateTime(2026, 12, 7, 9, 41);

  @override
  Future<bool> sync({bool refreshQueue = false}) async {
    calls++;
    refreshRequested = refreshQueue;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Photos extends ChangeNotifier implements ReceiptPhotoController {
  List<ReceiptEvidenceRequest> evidenceRequests = [];
  @override
  Future<List<ReceiptEvidenceRequest>> requests(
    ReceiptAcknowledgment receipt,
  ) async => evidenceRequests;
  var retries = 0;
  bool failRead = false;
  String? activeUpload;
  var entries = [
    ReceiptPhoto(
      id: 'waiting',
      ownerScope: 'worker',
      operationId: 'operation',
      kind: 'line',
      capturedAt: DateTime.utc(2026),
      retryable: true,
    ),
    ReceiptPhoto(
      id: 'failed',
      ownerScope: 'worker',
      operationId: 'operation',
      kind: 'damage',
      capturedAt: DateTime.utc(2026),
      entityId: 'receipt-line',
      failureStatus: 503,
      retryable: true,
    ),
  ];

  @override
  Future<Uint8List?> preview(ReceiptPhoto photo) async => previewBytes;
  Uint8List? previewBytes;

  void refresh() => notifyListeners();

  @override
  String? get uploadingId => activeUpload;

  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async {
    if (failRead) throw StateError('Synthetic photo read error');
    return operationId == null
        ? entries
        : entries.where((photo) => photo.operationId == operationId).toList();
  }

  @override
  void kick() => retries++;

  final retriedIds = <String>[];
  @override
  Future<void> retryPhoto(String id) async {
    retries++;
    retriedIds.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notes extends ChangeNotifier implements DeliveryNoteController {
  @override
  Future<Uint8List?> preview(DeliveryNote note) async =>
      image.encodeJpg(image.Image(width: 3, height: 4));
  var retries = 0;
  final entries = [
    DeliveryNote(
      id: '7d2a9c10-note',
      ownerScope: 'worker',
      capturedAt: DateTime.utc(2026),
      retryable: true,
    ),
  ];

  @override
  String? get uploadingId => null;

  @override
  Future<List<DeliveryNote>> list() async => entries;

  @override
  void retry() => retries++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Receiving implements ReceivingRepository {
  @override
  String? get warehouseName => null;
  var drafts = <CustomerDelivery>[];
  var failRead = false;
  @override
  bool get active => true;
  @override
  Future<List<CustomerDelivery>> customerDrafts() async {
    if (failRead) throw StateError('Synthetic context failure');
    return drafts;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
