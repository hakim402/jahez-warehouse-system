import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as image;
import 'package:worker_mobile/shared/widgets/worker_photo_preview.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/customer_delivery_screen.dart';
import 'package:worker_mobile/features/receiving/receiving_repository.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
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
      final other = sample();
      await store.saveCustomerDraft('other', other, () => true);
      expect(
        await store.deleteCustomerDraft('other', 'owner', d.id, () => true),
        isFalse,
      );
      expect(
        await store.deleteCustomerDraft('scope', 'owner', d.id, () => false),
        isFalse,
      );
      expect(await photos.bytes('owner', photo.id), [1, 2]);
      expect(
        await store.deleteCustomerDraft('scope', 'owner', d.id, () => true),
        isTrue,
      );
      expect(await store.customerDrafts('scope'), isEmpty);
      expect(await photos.list('owner'), isEmpty);
      expect(await photos.bytes('owner', photo.id), isNull);
      expect((await store.customerDrafts('other')).single.id, other.id);
      expect(
        await store.deleteCustomerDraft('scope', 'owner', d.id, () => true),
        isFalse,
      );
    },
  );
  test(
    'customer receipt freezes payload, accepts no-order acknowledgment and resolves exact evidence',
    () async {
      final db = WorkerDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final store = ReceivingStore(db);
      final d = sample();
      await store.saveCustomerDraft('scope', d, () => true);
      final frozen = (await store.confirmCustomer(
        'scope',
        'owner',
        'warehouse',
        d.id,
        () => true,
      ))!;
      expect(
        await store.deleteCustomerDraft('scope', 'owner', d.id, () => true),
        isFalse,
      );
      expect(frozen.payload['orderId'], isNull);
      expect(frozen.payload['source'], 'customer_delivery');
      d.lines.last['cartons'] = 3;
      await store.saveCustomerDraft('scope', d, () => true);
      expect(await store.customerDrafts('scope'), isEmpty);
      expect(
        (await store.confirmCustomer(
          'scope',
          'owner',
          'warehouse',
          d.id,
          () => true,
        ))!.payload,
        frozen.payload,
      );
      final second = (frozen.payload['lines'] as List).last as Map;
      final ackJson = <String, Object?>{
        'id': d.id,
        'receiptNo': 'RCPT-000148',
        'source': 'customer_delivery',
        'orderId': null,
        'warehouseId': 'warehouse',
        'orderStatus': null,
        'stockState': 'held',
        'reviewId': 'review',
        'findings': [],
        'stockMovements': [],
        'lines': [
          for (final r in frozen.payload['lines'] as List)
            {
              'id': r['receiptLineId'],
              'orderLineId': null,
              'description': r['description'],
              'cartons': r['cartons'],
              'condition': 'ok',
            },
        ],
      };
      final ack = ReceiptPushResult.fromJson({
        'results': [
          {
            'index': 0,
            'operationId': d.id,
            'status': 'accepted',
            'receipt': ackJson,
          },
        ],
      }, frozen.payload).receipt!;
      expect(
        receiptEvidenceLineId(ack, second['receiptLineId']),
        second['receiptLineId'],
      );
      expect(
        ReceiptAcknowledgment.fromJson(ack.toJson()).source,
        'customer_delivery',
      );
      await store.acceptReceipt('scope', 'owner', d.id, ack, () => true);
      expect(await store.pendingReceipts('owner'), isEmpty);
      expect(
        (await store.receiptHistory('owner')).single.acknowledgment!.stockState,
        'held',
      );
      expect(
        (await store.read('scope', ownerScope: 'owner')).receipts,
        isEmpty,
      );
      final review = WorkerReview({
        'id': 'review',
        'warehouseId': 'warehouse',
        'receiptId': d.id,
        'orderId': null,
        'source': 'customer_delivery',
        'workerId': 'worker',
        'revision': 2,
        'status': 'returned',
        'expectedLines': [],
        'actualRevisions': [
          {
            'lines': [
              {
                'receiptLineId': second['receiptLineId'],
                'observedName': 'Spare USB-C cables',
                'deliveryGoods': {
                  'declaredCartons': 3,
                  'cbmBasis': 'row_total',
                  'cbmValue': 0.804,
                },
              },
            ],
          },
        ],
        'issues': [
          {
            'receiptLineId': second['receiptLineId'],
            'requiredEvidence': ['carton_label', 'receipt_photo'],
          },
        ],
        'history': [],
      });
      expect(
        WorkerReview(review.toJson()).latestLines.single['deliveryGoods'],
        isA<Map>(),
      );
      final requests = readEvidenceRequests(
        review.toJson(),
        reviewId: 'review',
        warehouseId: 'warehouse',
        receiptId: d.id,
      );
      expect(
        requests.map((r) => r.kind),
        containsAll([ReceiptPhotoKind.cartonLabel, ReceiptPhotoKind.line]),
      );
      expect(
        requests.every((r) => r.receiptLineId == second['receiptLineId']),
        isTrue,
      );
    },
  );
  testWidgets(
    'arrival finds a known customer by mark and preserves a carton correction',
    (tester) async {
      final draft = CustomerDelivery.create();
      final repo = _DeliveryRepository(true);
      addTearDown(repo.sync.dispose);
      await _openArrival(tester, draft, repo);
      final checkGoods = find.widgetWithText(FilledButton, 'Next: add goods');
      expect(tester.widget<FilledButton>(checkGoods).onPressed, isNull);

      await tester.tap(find.text('Choose customer'));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('arrival-customer-search'));
      await tester.enterText(search, 'no match');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('No customers match this search.'), findsOneWidget);
      await tester.enterText(search, 'YW-042');
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(repo.searches.last, 'YW-042');
      await tester.tap(find.text('Northline Trading'));
      await tester.pumpAndSettle();
      expect(draft.data['customerId'], 'northline');
      expect(draft.data['shippingMark'], 'YW-042');
      expect(find.text('YW-042'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Shipping mark'),
        'CARTON-01',
      );
      await tester.tap(find.text('Northline Trading'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enter name only'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(draft.data['customerId'], 'northline');

      await tester.tap(find.text('Northline Trading'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Atlas Export'));
      await tester.pumpAndSettle();
      expect(draft.data['customerId'], 'atlas');
      expect(draft.data['shippingMark'], 'CARTON-01');
      expect(
        draft.payload('warehouse').containsKey('_customerShippingMark'),
        isFalse,
      );

      await tester.tap(checkGoods);
      await tester.pumpAndSettle();
      expect(find.text('What arrived?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'arrival accepts a name offline and saves optional transport locally',
    (tester) async {
      final draft = CustomerDelivery.create();
      final repo = _DeliveryRepository(false);
      addTearDown(repo.sync.dispose);
      await _openArrival(tester, draft, repo);
      await tester.tap(find.text('Choose customer'));
      await tester.pumpAndSettle();
      expect(
        find.text('Customer lookup unavailable. Enter a name only.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Enter name only'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('arrival-customer-name')),
        '  Example receiver  ',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this name'));
      await tester.pumpAndSettle();
      expect(draft.data['proposedCustomerName'], 'Example receiver');
      expect(draft.data['customerId'], isNull);
      expect(repo.searches, isEmpty);

      final transport = find.text('Add more details');
      await tester.ensureVisible(transport);
      await tester.pumpAndSettle();
      await tester.tap(transport);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Carrier'),
        'Sample Carrier',
      );
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(draft.data['carrier'], 'Sample Carrier');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'legacy editor draft resumes inline goods and keeps optional packing',
    (tester) async {
      final draft = sample()..data['_draftPage'] = 'editor';
      final repo = _DeliveryRepository(true);
      addTearDown(repo.sync.dispose);
      await _openArrival(tester, draft, repo);
      expect(find.text('What arrived?'), findsOneWidget);
      expect(find.text('Count'), findsNothing);
      final packing = find.text('Packing & measurements').first;
      await tester.ensureVisible(packing);
      await tester.pumpAndSettle();
      await tester.tap(packing);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('delivery-detail-unitsPerCarton')),
        '2',
      );
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(draft.lines.first['unitsPerCarton'], isNull);
      await tester.tap(packing);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('delivery-detail-unitsPerCarton')),
        '2',
      );
      await tester.tap(find.text('Size and weight'));
      await tester.pumpAndSettle();
      expect(find.text('Save measurements'), findsOneWidget);
      await tester.tap(find.text('Save measurements'));
      await tester.pumpAndSettle();
      expect(find.text('What arrived?'), findsOneWidget);
      expect(draft.lines.first['unitsPerCarton'], 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'first inline product survives optional measurement and review without Save row',
    (tester) async {
      final draft = CustomerDelivery.create()
        ..data['proposedCustomerName'] = 'Atlas Export';
      final repo = _DeliveryRepository(true);
      addTearDown(repo.sync.dispose);
      await _openArrival(tester, draft, repo);
      await tester.tap(find.text('Next: add goods'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Product description'),
        'First delivery product',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final packing = find.text('Packing & measurements');
      await tester.ensureVisible(packing);
      await tester.pumpAndSettle();
      await tester.tap(packing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Size and weight'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save measurements'));
      await tester.pumpAndSettle();
      expect(find.text('Save row'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Review delivery'));
      await tester.pumpAndSettle();
      expect(draft.lines.single['description'], 'First delivery product');
      expect(find.text('Packing & measurements · Not added'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('photo picker and saved gallery stay on the selected goods row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final draft = sample()..data['_draftPage'] = 'goods';
    final repo = _DeliveryRepository(true);
    final photos = _RowPhotos(draft);
    addTearDown(repo.sync.dispose);
    addTearDown(photos.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: workerTheme(const Locale('en')),
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: CustomerDeliveryScreen(
          repository: repo,
          photos: photos,
          draft: draft,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.widgetWithText(ListTile, 'Add photo').last;
    await tester.scrollUntilVisible(
      row.hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    final mark = find.widgetWithText(ListTile, 'Customer logo / mark');
    expect(
      find.descendant(of: mark, matching: find.text('1 saved')),
      findsOneWidget,
    );
    final damage = find.widgetWithText(ListTile, 'Damage photo');
    expect(
      find.descendant(of: damage, matching: find.text('Add')),
      findsOneWidget,
    );
    await tester.tap(mark);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Spare USB-C cables'), findsOneWidget);
    expect(photos.previewed, ['mark']);
    expect(tester.takeException(), isNull);
  });
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language Review saved photos include every product and delivery document',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(402, 874));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final draft = sample()..data['_draftPage'] = 'review';
        final repo = _DeliveryRepository(true);
        final photos = _RowPhotos(draft, includeDelivery: true)
          ..previewBytes = image.encodeJpg(image.Image(width: 3, height: 4));
        addTearDown(repo.sync.dispose);
        addTearDown(photos.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            theme: workerTheme(Locale(language)),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: CustomerDeliveryScreen(
              repository: repo,
              photos: photos,
              draft: draft,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(CustomerDeliveryScreen)),
        );
        final saved = find.widgetWithText(
          OutlinedButton,
          s.deliverySavedCount(3),
        );
        await _reveal(tester, saved);
        expect(find.byType(WorkerPhotoPreview), findsWidgets);
        expect(
          photos.previewed.toSet(),
          containsAll(['damage', 'mark', 'document']),
        );
        await tester.tap(saved);
        await tester.pumpAndSettle();
        for (final id in ['damage', 'mark', 'document']) {
          final preview = find.byKey(
            ValueKey<(String, String?, bool)>((id, null, true)),
          );
          await _reveal(tester, preview);
          expect(tester.getSize(preview), const Size(76, 76));
          await tester.tap(preview);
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
        }
        await _reveal(tester, find.text(s.deliveryAddPhoto));
        expect(find.text(s.deliveryAddPhoto), findsOneWidget);
        expect(repo.submits, 0);
        await tester.tap(find.widgetWithText(FilledButton, s.deliveryDone));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilledButton, s.simpleSendOffice),
          findsOneWidget,
        );
        expect(draft.lines.first['description'], 'USB wall chargers');
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x simple three steps retain multiple products and optional details',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final draft = CustomerDelivery.create()
            ..data['proposedCustomerName'] = 'Fixture Customer';
          final repo = _DeliveryRepository(true);
          addTearDown(repo.sync.dispose);
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(language),
              theme: workerTheme(Locale(language)),
              supportedLocales: WorkerStrings.supportedLocales,
              localizationsDelegates: WorkerStrings.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: CustomerDeliveryScreen(
                repository: repo,
                photos: null,
                draft: draft,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(CustomerDeliveryScreen)),
          );
          await tester.tap(find.text(s.simpleNextGoods));
          await tester.pumpAndSettle();
          expect(find.text(s.deliveryCountTab), findsNothing);
          await tester.tap(
            find.widgetWithText(FilledButton, s.simpleReviewTitle),
          );
          await tester.pumpAndSettle();
          expect(find.text(s.deliveryDescriptionRequired), findsOneWidget);
          expect(find.text(s.deliveryCheckRowFail), findsNothing);
          await _reveal(
            tester,
            find.widgetWithText(TextFormField, s.deliveryDescription),
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, s.deliveryDescription),
            'First product',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(find.text(s.deliveryDescriptionRequired), findsNothing);
          final firstId = draft.lines.single['receiptLineId'];
          await _reveal(tester, find.text(s.simpleMoreDetails));
          await tester.tap(find.text(s.simpleMoreDetails));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const ValueKey('delivery-detail-brand')),
            'Fixture Brand',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          final save = find.widgetWithText(FilledButton, s.detailSaveDetails);
          await tester.ensureVisible(save);
          await tester.tap(save);
          await tester.pumpAndSettle();
          await _reveal(tester, find.text(s.simpleAddProduct));
          await tester.tap(find.text(s.simpleAddProduct));
          await tester.pumpAndSettle();
          final descriptions = find.widgetWithText(
            TextFormField,
            s.deliveryDescription,
          );
          // The newly added product is scrolled into view; earlier rows may be offscreen.
          await tester.ensureVisible(descriptions.last);
          await tester.enterText(descriptions.last, 'Second product');
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(FilledButton, s.simpleReviewTitle),
          );
          await tester.pumpAndSettle();
          expect(draft.lines.length, 2);
          expect(draft.lines.first['description'], 'First product');
          expect(draft.lines.first['brand'], 'Fixture Brand');
          expect(draft.lines.first['receiptLineId'], firstId);
          expect(draft.lines.last['description'], 'Second product');
          expect(draft.lines.map((r) => r['receiptLineId']).toSet().length, 2);
          expect(draft.incomplete, isTrue);
          expect(repo.saved!['lines'], draft.data['lines']);
          expect(repo.submits, 0);
          expect(
            find.widgetWithText(FilledButton, s.simpleSendOffice),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final online in [true, false]) {
    testWidgets('V3 review on narrow phone queues once, online=$online', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final d = sample()..data['_draftPage'] = 'review';
      final repo = _DeliveryRepository(online);
      addTearDown(repo.sync.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: workerTheme(const Locale('en')),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: CustomerDeliveryScreen(
            repository: repo,
            photos: null,
            draft: d,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('22 cartons'),
        100,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('22 cartons'), findsOneWidget);
      await tester.tap(
        find.text(online ? 'Send to office' : 'Save on this device'),
      );
      await tester.pumpAndSettle();
      expect(repo.submits, 1);
      expect(find.text('Recorded on device'), findsOneWidget);
      if (online) {
        expect(find.text('RCPT-000148'), findsOneWidget);
        expect(find.text('Office review'), findsOneWidget);
        expect(find.text('Held'), findsWidgets);
      } else {
        expect(find.text('Waiting to send'), findsWidgets);
        expect(find.text('Saved on this device'), findsOneWidget);
        expect(find.text('Back to deliveries'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  final scroll = find.byType(Scrollable).first;
  tester.state<ScrollableState>(scroll).position.jumpTo(0);
  await tester.pumpAndSettle();
  for (var n = 0; finder.evaluate().isEmpty && n < 60; n++) {
    await tester.drag(scroll, const Offset(0, -140));
    await tester.pumpAndSettle();
  }
  expect(finder, findsWidgets);
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _openArrival(
  WidgetTester tester,
  CustomerDelivery draft,
  _DeliveryRepository repo,
) async {
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: workerTheme(const Locale('en')),
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      supportedLocales: WorkerStrings.supportedLocales,
      home: CustomerDeliveryScreen(
        repository: repo,
        photos: null,
        draft: draft,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _DeliveryRepository implements ReceivingRepository {
  _DeliveryRepository(bool online) : sync = _DeliverySync(online);
  @override
  final _DeliverySync sync;
  int submits = 0;
  final searches = <String>[];
  @override
  Future<List<Map<String, Object?>>> customers(String query) async {
    searches.add(query);
    return [
      for (final (id, name, mark) in [
        ('northline', 'Northline Trading', 'YW-042'),
        ('atlas', 'Atlas Export', 'AT-109'),
      ])
        if ('$name $mark'.contains(query))
          {'id': id, 'name': name, 'shippingMark': mark},
    ];
  }

  @override
  bool get active => true;
  @override
  String? get warehouseName => 'Yiwu Warehouse';
  @override
  String? get workerName => 'Lin Wei';
  Map<String, Object?>? saved;
  @override
  Future<void> saveCustomerDraft(CustomerDelivery draft) async {
    saved = (jsonDecode(jsonEncode(draft.data)) as Map).cast<String, Object?>();
  }

  @override
  Future<LocalReceipt?> confirmCustomer(CustomerDelivery d) async {
    submits++;
    final ack = sync.lastCheckSucceeded == true
        ? ReceiptAcknowledgment.fromJson({
            'id': d.id,
            'receiptNo': 'RCPT-000148',
            'source': 'customer_delivery',
            'warehouseId': 'warehouse',
            'orderId': null,
            'orderStatus': null,
            'stockState': 'held',
            'findings': [],
            'lines': [
              for (final line in d.lines)
                {
                  'id': line['receiptLineId'],
                  'cartons': line['cartons'],
                  'condition': 'ok',
                },
            ],
          })
        : null;
    sync.receipt = LocalReceipt(
      d.historyOrder,
      d.payload('warehouse'),
      acknowledgment: ack,
    );
    return sync.receipt;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeliverySync extends ChangeNotifier implements ReceiptSyncController {
  _DeliverySync(this.lastCheckSucceeded);
  @override
  final bool? lastCheckSucceeded;
  @override
  bool get busy => false;
  LocalReceipt? receipt;
  @override
  Future<List<LocalReceipt>> history() async =>
      receipt == null ? [] : [receipt!];
  @override
  Future<ReceiptAcknowledgment?> currentReceipt(
    ReceiptAcknowledgment ack,
  ) async => ack;
  @override
  void kick() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RowPhotos extends ChangeNotifier implements ReceiptPhotoController {
  _RowPhotos(this.draft, {this.includeDelivery = false});
  final bool includeDelivery;
  Uint8List? previewBytes;
  final CustomerDelivery draft;
  final previewed = <String>[];
  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async => [
    for (final (index, id, kind) in [
      (0, 'damage', ReceiptPhotoKind.damage),
      (1, 'mark', ReceiptPhotoKind.customerMark),
    ])
      ReceiptPhoto(
        id: id,
        ownerScope: 'owner',
        operationId: draft.id,
        orderLineId: draft.lines[index]['receiptLineId'] as String,
        kind: kind.name,
        capturedAt: DateTime(2026),
        retryable: false,
      ),
    if (includeDelivery)
      ReceiptPhoto(
        id: 'document',
        ownerScope: 'owner',
        operationId: draft.id,
        kind: ReceiptPhotoKind.supplierReceipt.name,
        capturedAt: DateTime(2026),
        retryable: true,
      ),
  ];
  @override
  Future<Uint8List?> preview(ReceiptPhoto photo) async {
    previewed.add(photo.id);
    return previewBytes;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
