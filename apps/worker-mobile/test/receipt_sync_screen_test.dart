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
    final repository = receiving ?? _Receiving();
    repository.sync = sync;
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
          receiving: repository,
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

  Future<void> type(WidgetTester tester, String label) async {
    await tapVisible(tester, find.byIcon(Icons.tune));
    await tester.ensureVisible(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('compact toolbar and history drawer in $language', (
      tester,
    ) async {
      final sync = _Sync()..entries.clear();
      await showScreen(
        tester,
        sync,
        locale: Locale(language),
        size: const Size(320, 740),
        textScale: 1.5,
      );
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceiptSyncScreen)),
      );
      expect(find.text(s.deliveryHomeTitle), findsNothing);
      expect(find.text(s.workerOrderReceipts), findsNothing);
      final waiting = find.byKey(const ValueKey('sync-filter-waiting'));
      final attention = find.byKey(const ValueKey('sync-filter-attention'));
      expect(tester.getCenter(waiting).dy, tester.getCenter(attention).dy);
      expect(find.text(s.syncCompactAllSynced), findsOneWidget);
      await tapVisible(
        tester,
        find.widgetWithText(FilledButton, s.syncCheckAgain),
      );
      expect(sync.calls, 1);
      expect(sync.refreshRequested, isTrue);
      await tapVisible(tester, find.byTooltip(s.receiveHistory));
      expect(find.text(s.deliveryHomeTitle), findsOneWidget);
      expect(find.text(s.workerOrderReceipts), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(s.workerOrderReceipts));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text(s.workerOrderReceipts), findsOneWidget);
      expect(find.text(s.syncNoReceipts), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'pending tasks keep receipts, photo and delivery-note retries independent',
    (tester) async {
      final sync = _Sync();
      final photos = _Photos();
      final notes = _Notes();
      await showScreen(tester, sync, photos: photos, notes: notes);
      expect(find.textContaining('RCPT-000006'), findsNothing);
      expect(find.text('Recently synced'), findsNothing);
      await type(tester, 'Photos');
      expect(find.text('Waiting for receipt'), findsWidgets);
      await tapVisible(tester, find.widgetWithText(FilledButton, 'Sync now'));
      expect(sync.calls, 1);
      expect(photos.retries, 0);
      expect(notes.retries, 0);
      await tapVisible(tester, find.byKey(const ValueKey('retry-failed')));
      expect(photos.retriedIds, ['failed']);
      expect(sync.calls, 1);
      expect(notes.retries, 0);
      await type(tester, 'Note');
      await tapVisible(tester, find.widgetWithText(TextButton, 'Retry'));
      expect(notes.retries, 1);
      expect(photos.retries, 1);
      expect(sync.calls, 1);
      await tapVisible(tester, find.text('Note 7d2a9c10'));
      expect(find.byType(DeliveryNoteScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'order history retains completed PO receipt details outside pending work',
    (tester) async {
      final sync = _Sync()
        ..entries.addAll([
          _receipt('review', review: true),
          _receipt('failed', failed: true),
        ]);
      await showScreen(tester, sync);
      expect(find.textContaining('RCPT-000006'), findsNothing);
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);
      await tapVisible(tester, find.byTooltip('History'));
      await tester.tap(find.text('Order receipts'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.textContaining('RCPT-000006'));
      expect(find.text('Receipt synced'), findsOneWidget);
      expect(find.text('Stock updated.'), findsOneWidget);
      expect(sync.calls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language pending photos retain receipt scope and retry at large text',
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
          ..entries = [
            ReceiptPhoto(
              id: 'saved',
              ownerScope: 'worker',
              operationId: draft.id,
              orderLineId: 'row',
              kind: 'line',
              capturedAt: DateTime.utc(2026),
              fileId: 'file',
              retryable: true,
            ),
            ReceiptPhoto(
              id: 'review',
              ownerScope: 'worker',
              operationId: 'review-operation',
              orderLineId: 'row',
              reviewReceiptId: 'customer-receipt',
              entityId: 'row',
              kind: 'cartonLabel',
              capturedAt: DateTime.utc(2026),
              failureStatus: 503,
              retryable: true,
            ),
            ReceiptPhoto(
              id: 'orphan',
              ownerScope: 'worker',
              operationId: 'orphan',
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
          size: const Size(320, 874),
          textScale: 1.5,
        );
        final s = WorkerStrings.of(
          tester.element(find.byType(ReceiptSyncScreen)),
        );
        await type(tester, s.photosTitle);
        await tester.scrollUntilVisible(
          find.text('Ayar Safi'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('RCPT-CUSTOMER · HK232'), findsOneWidget);
        expect(find.text(s.syncPhotoGroupCount(2, 2)), findsOneWidget);
        expect(find.byKey(const ValueKey('retry-saved')), findsNothing);
        await tapVisible(tester, find.byKey(const ValueKey('retry-review')));
        expect(photos.retriedIds, ['review']);
        expect(sync.calls, 0);
        await tapVisible(tester, find.text('RCPT-CUSTOMER · HK232'));
        expect(find.byType(CustomerDeliveryStatus), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets(
      '$language empty type and status filters stay honest at 320px',
      (tester) async {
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
        for (final label in [
          s.photosTitle,
          s.syncTabNote,
          s.syncFilterReceipts,
          s.workerReplies,
          s.workerAllTypes,
        ]) {
          await type(tester, label);
          await tester.scrollUntilVisible(
            find.text(s.workflowSyncEmpty),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(s.workflowSyncEmpty), findsOneWidget);
        }
        await tapVisible(
          tester,
          find.byKey(const ValueKey('sync-filter-attention')),
        );
        await tester.scrollUntilVisible(
          find.text(s.syncNothingAttention),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(s.syncNothingAttention), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'photo preview zoom works for pending attachments and completed uploads stay in history',
    (tester) async {
      final photos = _Photos()
        ..previewBytes = image.encodeJpg(image.Image(width: 3, height: 4))
        ..entries = [
          ReceiptPhoto(
            id: 'pending',
            ownerScope: 'worker',
            operationId: 'operation',
            kind: 'line',
            capturedAt: DateTime.utc(2026),
            retryable: true,
          ),
          ReceiptPhoto(
            id: 'uploaded',
            retryable: true,
            ownerScope: 'worker',
            operationId: 'operation',
            kind: 'damage',
            fileId: 'file',
            capturedAt: DateTime.utc(2026),
          ),
        ];
      await showScreen(tester, _Sync(), photos: photos);
      await type(tester, 'Photos');
      expect(find.text('Uploaded'), findsNothing);
      final thumbnail = find.descendant(
        of: find.byType(WorkerPhotoPreview),
        matching: find.byType(Image),
      );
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
    },
  );

  testWidgets('busy sync and active upload disable their own retry controls', (
    tester,
  ) async {
    final sync = _Sync();
    final photos = _Photos();
    await showScreen(tester, sync, photos: photos);
    await type(tester, 'Photos');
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
    expect(find.byType(LinearProgressIndicator), findsWidgets);
  });

  testWidgets('attention empty state waits for unreadable attachment sources', (
    tester,
  ) async {
    final sync = _Sync();
    final photos = _Photos();
    final notes = _Notes();
    await showScreen(tester, sync, photos: photos, notes: notes);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('sync-filter-attention')),
    );
    expect(find.text('Nothing needs attention'), findsNothing);
    photos.entries.clear();
    photos.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsOneWidget);
    photos.failRead = true;
    photos.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Nothing needs attention'), findsNothing);
    expect(find.text('All up to date'), findsNothing);
    final s = WorkerStrings.of(tester.element(find.byType(ReceiptSyncScreen)));
    expect(find.text(s.draftStorageError), findsOneWidget);
  });

  testWidgets('nonretryable uploads stay visible for office review', (
    tester,
  ) async {
    final photos = _Photos()
      ..entries = [
        ReceiptPhoto(
          id: 'rejected',
          ownerScope: 'worker',
          operationId: 'op',
          kind: 'damage',
          capturedAt: DateTime.utc(2026),
          failureStatus: 403,
          retryable: false,
        ),
      ];
    await showScreen(tester, _Sync(), photos: photos);
    await type(tester, 'Photos');
    expect(find.text('Upload needs review'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
  });

  testWidgets(
    'saved drafts still label their pending evidence without a posted receipt',
    (tester) async {
      final draft = CustomerDelivery({
        'clientOperationId': 'operation',
        'source': 'customer_delivery',
        'receivedAt': '2026-12-31T16:37:00Z',
        'customerName': 'Draft customer',
        'lines': [
          {
            'receiptLineId': 'row',
            'description': 'Printer',
            'cartons': 1,
            'condition': 'ok',
          },
        ],
      });
      final repo = _Receiving()..drafts = [draft];
      final photos = _Photos();
      await showScreen(tester, _Sync(), photos: photos, receiving: repo);
      await type(tester, 'Photos');
      expect(find.text('Draft customer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'storage failure keeps refresh available and unknown counts honest',
    (tester) async {
      final sync = _Sync()..failRead = true;
      await showScreen(tester, sync);
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceiptSyncScreen)),
      );
      expect(find.text(s.draftStorageError), findsOneWidget);
      expect(find.text(s.syncCompactAllSynced), findsNothing);
      await tapVisible(tester, find.widgetWithText(FilledButton, s.syncNow));
      expect(sync.calls, 1);
    },
  );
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
  late _Sync sync;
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
