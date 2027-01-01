import 'dart:typed_data';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/photos/receipt_photo_evidence.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_product_drawer.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receiving_photos_drawer.dart';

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

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language compact photo cards preview delete and capture shared paperwork',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final photos = _ReviewPhotos();
        addTearDown(photos.dispose);
        for (var i = 0; i < 2; i++) {
          photos.entries[i] = photos.entries[i].copyWith(
            kind: 'line',
            orderLineId: const Value('line-one'),
            fileId: Value('file-$i'),
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    ReceiptPhotoEvidence(
                      controller: photos,
                      order: fixtureOrder(),
                      orderLineId: 'line-one',
                      entryCards: true,
                      kinds: const [
                        ReceiptPhotoKind.line,
                        ReceiptPhotoKind.cartonLabel,
                        ReceiptPhotoKind.customerMark,
                      ],
                    ),
                    ReceiptPhotoEvidence(
                      controller: photos,
                      order: fixtureOrder(),
                      entryCards: true,
                      kinds: const [
                        ReceiptPhotoKind.supplierReceipt,
                        ReceiptPhotoKind.supplierInvoice,
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final strings = WorkerStrings.of(
          tester.element(find.byType(ReceiptPhotoEvidence).first),
        );
        expect(find.byType(Image), findsNWidgets(2));
        await tester.tap(find.byType(Image).first);
        await tester.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        Navigator.pop(tester.element(find.byType(InteractiveViewer)));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('receiving-photo-delete-first')),
        );
        await tester.pumpAndSettle();
        expect(
          photos.entries.map((p) => p.id),
          containsAll(['second', 'damage']),
        );
        expect(photos.entries.map((p) => p.id), isNot(contains('first')));
        final add = find.byKey(
          const ValueKey('receiving-photo-add-supplierReceipt'),
        );
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        await tester.tap(add);
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.photoLibrary));
        await tester.pumpAndSettle();
        expect(photos.capturedKind, ReceiptPhotoKind.supplierReceipt);
        expect(photos.capturedLine, isNull);
        expect(find.text(strings.supplierReceiptPhoto), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'compact receipt photos card opens a separate drawer and retains product edits',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final photos = _ReviewPhotos()..entries.clear();
      addTearDown(photos.dispose);
      final order = fixtureOrder();
      var saves = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: Scaffold(
            body: ReceivingProductDrawer(
              order: order,
              delivery: ReceiptDraft('draft', order, {}).delivery.first,
              checked: false,
              photos: photos,
              onSave: (_) async {
                saves++;
                return false;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '2');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final conditionStrings = WorkerStrings.of(
        tester.element(find.byType(ReceivingProductDrawer)),
      );
      final condition = find.byKey(const ValueKey('receiving-condition-0'));
      await Scrollable.ensureVisible(tester.element(condition), alignment: .3);
      await tester.pumpAndSettle();
      await tester.tap(condition);
      await tester.pumpAndSettle();
      expect(find.byType(ReceiptPhotoEvidence), findsNothing);
      await tester.tap(
        find.widgetWithText(ChoiceChip, conditionStrings.officeDamaged),
      );
      await tester.pumpAndSettle();
      final damage = tester.widget<ReceiptPhotoEvidence>(
        find.byType(ReceiptPhotoEvidence),
      );
      expect(damage.kinds, [ReceiptPhotoKind.damage]);
      expect(damage.orderLineId, 'line-one');
      expect(damage.order.id, order.id);
      final addDamage = find.byKey(
        const ValueKey('receiving-photo-add-damage'),
      );
      await tester.ensureVisible(addDamage);
      await tester.pumpAndSettle();
      await tester.tap(addDamage);
      await tester.pumpAndSettle();
      await tester.tap(find.text(conditionStrings.photoLibrary));
      await tester.pumpAndSettle();
      expect(photos.capturedKind, ReceiptPhotoKind.damage);
      expect(photos.capturedLine, 'line-one');
      await tester.enterText(
        find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText ==
                  conditionStrings.receivingDamageDetails,
        ),
        'Cracked lid',
      );
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, conditionStrings.done),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Cracked lid'), findsOneWidget);
      final card = find.byKey(const ValueKey('receiving-photos-card'));
      await Scrollable.ensureVisible(tester.element(card), alignment: .3);
      await tester.pumpAndSettle();
      expect(tester.getSize(card).height, lessThanOrEqualTo(72));
      expect(find.byType(ReceiptPhotoEvidence), findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(ReceiptPhotoEvidence), findsWidgets);
      expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(650));
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceiptPhotoEvidence).first),
      );
      await tester.scrollUntilVisible(
        find.text(s.supplierReceiptPhoto),
        200,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text(s.supplierReceiptPhoto), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, s.done));
      await tester.pumpAndSettle();
      expect(find.byType(ReceiptPhotoEvidence), findsNothing);
      expect(saves, 0);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        '2',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'shared review photo drawer separates product unexpected and receipt scopes',
    (tester) async {
      final photos = _ReviewPhotos()..entries.clear();
      addTearDown(photos.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openReceivingPhotos(
                  context,
                  order: fixtureOrder(),
                  controller: photos,
                  products: const [
                    (id: 'line-one', name: 'Ordered item', damaged: true),
                  ],
                  unexpected: const [
                    UnexpectedReceiptItem(
                      id: 'unplanned',
                      kind: 'additional',
                      name: 'Unplanned item',
                      pack: ReceiptPack(1, 2, ReceiptObservation()),
                    ),
                  ],
                ),
                child: const Text('Open photos'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open photos'));
      await tester.pumpAndSettle();
      final scroll = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> capture(String? id, ReceiptPhotoKind kind) async {
        tester.state<ScrollableState>(scroll).position.jumpTo(0);
        await tester.pumpAndSettle();
        final section = find.byWidgetPredicate(
          (w) => w is ReceiptPhotoEvidence && w.orderLineId == id,
        );
        await tester.scrollUntilVisible(section, 180, scrollable: scroll);
        final button = find.descendant(
          of: section,
          matching: find.byKey(ValueKey('receiving-photo-add-${kind.name}')),
        );
        await Scrollable.ensureVisible(tester.element(button), alignment: .3);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(tester.element(section));
        await tester.tap(find.text(s.photoLibrary));
        await tester.pumpAndSettle();
        expect(photos.capturedKind, kind);
        expect(photos.capturedLine, id);
      }

      await capture('line-one', ReceiptPhotoKind.damage);
      await capture('unplanned', ReceiptPhotoKind.line);
      await capture(null, ReceiptPhotoKind.supplierReceipt);
      expect(tester.takeException(), isNull);
    },
  );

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
  ReceiptPhotoKind? capturedKind;
  String? capturedLine;
  @override
  Future<void> capture({
    required ImageSource source,
    required WorkerOrder order,
    required ReceiptPhotoKind kind,
    String? operationId,
    String? orderLineId,
    String? receiptLineId,
  }) async {
    capturedKind = kind;
    capturedLine = orderLineId;
  }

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
