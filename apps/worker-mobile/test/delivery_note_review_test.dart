import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:image_picker/image_picker.dart';
import 'package:worker_mobile/api/delivery_note_status.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_order_editor.dart';
import 'fixtures/receiving_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_controller.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_review.dart';
import 'package:worker_mobile/shared/widgets/worker_photo_preview.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_screen.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_uploads.dart';
import 'package:worker_mobile/features/receiving/receiving_repository.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/worker_database.dart';

void main() {
  testWidgets(
    'submitted photo retries unavailable content and opens zoom view',
    (tester) async {
      var reads = 0;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: Scaffold(
            body: DeliveryNoteReview(
              noteReference: 'preview-note',
              backLabel: 'Done',
              loadPhoto: () async {
                reads++;
                if (reads == 1) throw StateError('Synthetic offline preview');
                return _jpeg(60);
              },
              loadStatus: ({required extract}) async =>
                  DeliveryNoteStatus.fromJson(
                    {
                      'fileId': 'file-a',
                      'warehouseId': 'yiwu',
                      'status': 'cancelled',
                      'order': null,
                    },
                    fileId: 'file-a',
                    warehouseId: 'yiwu',
                  ),
              onRetake: () {},
              onOpenOrder: (_) async => false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final s = WorkerStrings.of(
        tester.element(find.byType(DeliveryNoteReview)),
      );
      await _tapVisible(tester, find.widgetWithText(TextButton, s.retry));
      expect(reads, 2);
      final photo = find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is MemoryImage,
      );
      await tester.ensureVisible(photo);
      await tester.tap(photo);
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(reads, 2);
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
    },
  );

  testWidgets('retries extraction and opens only a still-ready order', (
    tester,
  ) async {
    var status = 'failed';
    var connected = true;
    var retakes = 0;
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: DeliveryNoteReview(
            noteReference: 'QA-01',
            backLabel: 'Done',
            loadStatus: ({required extract}) async {
              if (!connected) throw StateError('offline');
              if (extract) status = 'queued';
              return DeliveryNoteStatus.fromJson(
                {
                  'fileId': 'file-a',
                  'warehouseId': 'yiwu',
                  'status': status,
                  'order': status == 'order_ready'
                      ? {'id': 'order-a', 'orderNo': 'PO-01'}
                      : null,
                },
                fileId: 'file-a',
                warehouseId: 'yiwu',
              );
            },
            onRetake: () => retakes++,
            onOpenOrder: (id) async {
              opened.add(id);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry extraction'));
    await tester.pumpAndSettle();
    expect(find.text('Reading your note'), findsOneWidget);

    Future<void> refreshed() async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    status = 'waiting_for_review';
    await refreshed();
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(find.text('Open order'), findsNothing);

    connected = false;
    await refreshed();
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(
      find.text('Couldn’t refresh the delivery-note status.'),
      findsOneWidget,
    );
    connected = true;
    status = 'order_ready';
    await refreshed();
    expect(find.text('PO-01'), findsOneWidget);
    await _tapVisible(tester, find.text('Open order'));
    expect(opened, ['order-a']);

    status = 'retake_requested';
    await _tapVisible(tester, find.text('Open order'));
    expect(opened, ['order-a']);
    expect(find.text('Photo needs a retake'), findsOneWidget);
    await tester.tap(find.text('Retake photo'));
    expect(retakes, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'opens the receipt editor only for the confirmed order linked to the uploaded note',
    (tester) async {
      var stage = 'waiting_for_review';
      final controller = _CaptureController()
        ..notes = [
          DeliveryNote(
            id: _savedNoteId,
            ownerScope: 'worker',
            capturedAt: DateTime.utc(2026),
            retryable: true,
            fileId: 'uploaded-note',
          ),
        ]
        ..noteStatus = (note) => DeliveryNoteStatus.fromJson(
          {
            'fileId': note.fileId,
            'warehouseId': 'yiwu',
            'status': stage,
            'order': stage == 'order_ready'
                ? {'id': 'linked-order', 'orderNo': 'PO-EXACT'}
                : null,
          },
          fileId: note.fileId!,
          warehouseId: 'yiwu',
        );
      final receiving = _HandoffRepository();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: DeliveryNoteScreen(
            controller: controller,
            receiving: receiving,
            initialNoteId: _savedNoteId,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Waiting for review'), findsOneWidget);
      expect(find.text('Open order'), findsNothing);
      expect(receiving.lookups, isEmpty);
      stage = 'order_ready';
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      await _tapVisible(tester, find.text('Open order'));
      expect(receiving.lookups, ['linked-order']);
      expect(find.byType(ReceiptOrderEditor), findsNothing);
      receiving.order = fixtureOrder('linked-order');
      await _tapVisible(tester, find.text('Open order'));
      expect(
        tester
            .widget<ReceiptOrderEditor>(find.byType(ReceiptOrderEditor))
            .order
            .id,
        'linked-order',
      );
      expect(receiving.lookups, ['linked-order', 'linked-order']);
      await tester.pumpWidget(const SizedBox());
      receiving.controller.dispose();
    },
  );

  for (final language in ['en', 'ar', 'zh']) {
    for (final initial in ['uploaded', 'queued', 'processing']) {
      testWidgets(
        '$language compact $initial progress preserves manual reading and photo zoom',
        (tester) async {
          var stage = initial;
          final calls = <bool>[];
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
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
              home: Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: DeliveryNoteReview(
                      noteReference: 'test-note',
                      capturedAt: DateTime.utc(2026),
                      warehouseName: 'Yiwu',
                      backLabel: 'Done',
                      loadPhoto: () async => _jpeg(70),
                      loadStatus: ({required extract}) async {
                        calls.add(extract);
                        if (extract) stage = 'processing';
                        return DeliveryNoteStatus.fromJson(
                          {
                            'fileId': 'file',
                            'warehouseId': 'yiwu',
                            'status': stage,
                            'order': null,
                          },
                          fileId: 'file',
                          warehouseId: 'yiwu',
                        );
                      },
                      onRetake: () {},
                      onOpenOrder: (_) async => false,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final strings = WorkerStrings.of(
            tester.element(find.byType(DeliveryNoteReview)),
          );
          expect(calls.where((extract) => extract), isEmpty);
          expect(find.text(strings.deliveryNoteOpenOrder), findsNothing);
          if (initial == 'uploaded') {
            expect(find.text(strings.noteReadingTitle), findsNothing);
            await _tapVisible(
              tester,
              _button(strings.deliveryNoteStartExtraction),
            );
            expect(calls.where((extract) => extract), [true]);
          } else {
            expect(find.text(strings.noteReadingTitle), findsOneWidget);
            await _tapVisible(tester, _button(strings.noteCheckStatus));
            expect(calls.where((extract) => extract), isEmpty);
          }
          final preview = find.byType(WorkerPhotoPreview);
          await tester.scrollUntilVisible(
            preview,
            -120,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(preview);
          await tester.pumpAndSettle();
          expect(tester.getSize(preview), const Size(54, 54));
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
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('local note detail keeps upload retry separate from reading', (
    tester,
  ) async {
    final controller = _CaptureController()
      ..notes = [
        DeliveryNote(
          id: _savedNoteId,
          ownerScope: 'worker',
          capturedAt: DateTime.utc(2026),
          retryable: true,
          failureStatus: 503,
        ),
      ];
    await _showCapture(tester, controller, initialNoteId: _savedNoteId);
    final strings = _strings(tester);
    expect(find.text(strings.noteReadingTitle), findsNothing);
    expect(find.text(strings.deliveryNoteStartExtraction), findsNothing);
    await _tapVisible(tester, _button(strings.retryPhoto));
    expect(controller.retries, 1);
    controller.activeUpload = _savedNoteId;
    controller.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text(strings.retryPhoto), findsNothing);
    expect(find.text(strings.noteReadingTitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty capture explains the photo requirement and gates saving', (
    tester,
  ) async {
    final controller = _CaptureController();
    await _showCapture(tester, controller);
    final strings = _strings(tester);

    for (final label in [
      strings.deliveryNote,
      strings.noteCaptureTitle,
      strings.noteCaptureHelp,
      strings.deliveryNotePhoto,
      strings.deliveryNotePhotoRequired,
      strings.noteBeforeSaving,
      strings.noteCorners,
      strings.noteSharp,
      strings.deliveryNoteSavesLocally,
      strings.deliveryNoteUploadsConnected,
      strings.saveDeliveryNote,
      strings.deliveryNoteAddPhotoToContinue,
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(_preview(), findsNothing);
    _expectEnabled(tester, strings.addDeliveryNotePhoto, true);
    _expectEnabled(tester, strings.saveDeliveryNote, false);
    await _tapVisible(tester, _button(strings.saveDeliveryNote));
    expect(controller.saves, isEmpty);
    expect(controller.captures, isEmpty);
    expect(controller.listCalls, 0);
    expect(find.byType(DeliveryNoteUploads), findsNothing);
  });

  testWidgets('dismissing the source chooser does not capture or enable save', (
    tester,
  ) async {
    final controller = _CaptureController();
    await _showCapture(tester, controller);
    final strings = _strings(tester);

    await _tapVisible(tester, _button(strings.addDeliveryNotePhoto));
    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Choose from photos'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(controller.captures, isEmpty);
    expect(controller.saves, isEmpty);
    expect(_preview(), findsNothing);
    expect(find.text(strings.photoUnavailable), findsNothing);
    _expectEnabled(tester, strings.saveDeliveryNote, false);
  });

  testWidgets(
    'preview retakes replace bytes while both cancellations keep them',
    (tester) async {
      final controller = _CaptureController();
      final original = controller.jpeg;
      await _showCapture(tester, controller);
      final strings = _strings(tester);

      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.camera,
      );
      expect(controller.captures, [ImageSource.camera]);
      _expectPreview(tester, original);
      expect(find.text('Add a photo to continue.'), findsNothing);
      _expectEnabled(tester, strings.saveDeliveryNote, true);
      _expectEnabled(tester, strings.retakePhoto, true);

      await _tapVisible(tester, _button(strings.retakePhoto));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(controller.captures, [ImageSource.camera]);
      _expectPreview(tester, original);

      controller.onCapture = (_) async => null;
      await _choosePhoto(tester, strings.retakePhoto, ImageSource.gallery);
      expect(controller.captures, [ImageSource.camera, ImageSource.gallery]);
      _expectPreview(tester, original);
      _expectEnabled(tester, strings.saveDeliveryNote, true);
      expect(find.text(strings.photoUnavailable), findsNothing);

      final replacement = _jpeg(220);
      controller.onCapture = (_) async => replacement;
      await _choosePhoto(tester, strings.retakePhoto, ImageSource.gallery);
      _expectPreview(tester, replacement);
      await _tapVisible(tester, _button(strings.saveDeliveryNote));
      expect(controller.saves.single.jpeg, orderedEquals(replacement));
      expect(controller.saves.single.capturedAt.isUtc, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelling the image picker without a photo keeps saving gated',
    (tester) async {
      final controller = _CaptureController()..onCapture = (_) async => null;
      await _showCapture(tester, controller);
      final strings = _strings(tester);

      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.gallery,
      );
      expect(controller.captures, [ImageSource.gallery]);
      expect(_preview(), findsNothing);
      expect(find.text(strings.photoUnavailable), findsNothing);
      _expectEnabled(tester, strings.addDeliveryNotePhoto, true);
      _expectEnabled(tester, strings.saveDeliveryNote, false);
      expect(controller.saves, isEmpty);
    },
  );

  testWidgets(
    'pending capture disables photo and save actions until it finishes',
    (tester) async {
      final gate = Completer<Uint8List?>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final controller = _CaptureController();
      await _showCapture(tester, controller);
      final strings = _strings(tester);
      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.camera,
      );

      controller.onCapture = (_) => gate.future;
      await _choosePhoto(
        tester,
        strings.retakePhoto,
        ImageSource.gallery,
        settle: false,
      );
      _expectEnabled(tester, strings.retakePhoto, false);
      _expectEnabled(tester, strings.saveDeliveryNote, false);
      _expectPreview(tester, controller.jpeg);
      await _tapVisible(tester, _button(strings.retakePhoto), settle: false);
      await _tapVisible(
        tester,
        _button(strings.saveDeliveryNote),
        settle: false,
      );
      expect(controller.captures, [ImageSource.camera, ImageSource.gallery]);
      expect(controller.saves, isEmpty);
      expect(find.byType(BottomSheet), findsNothing);

      gate.complete(null);
      await tester.pumpAndSettle();
      _expectPreview(tester, controller.jpeg);
      _expectEnabled(tester, strings.retakePhoto, true);
      _expectEnabled(tester, strings.saveDeliveryNote, true);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('capture and storage failures can be retried in $language', (
      tester,
    ) async {
      final controller = _CaptureController()
        ..onCapture = (_) async =>
            throw StateError('synthetic capture failure');
      await _showCapture(
        tester,
        controller,
        locale: Locale(language),
        size: const Size(320, 740),
        textScale: 1.5,
      );
      final strings = _strings(tester);

      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.camera,
      );
      expect(find.text(strings.photoUnavailable), findsOneWidget);
      expect(_preview(), findsNothing);
      _expectEnabled(tester, strings.addDeliveryNotePhoto, true);
      _expectEnabled(tester, strings.saveDeliveryNote, false);
      expect(controller.saves, isEmpty);

      controller.onCapture = (_) async => controller.jpeg;
      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.gallery,
      );
      _expectPreview(tester, controller.jpeg);
      expect(find.text(strings.photoUnavailable), findsNothing);
      _expectEnabled(tester, strings.saveDeliveryNote, true);

      controller.onSave = () async =>
          throw StateError('synthetic storage failure');
      await _tapVisible(tester, _button(strings.saveDeliveryNote));
      expect(find.text(strings.deliveryNoteStorageError), findsOneWidget);
      expect(find.byType(DeliveryNoteUploads), findsNothing);
      _expectPreview(tester, controller.jpeg);
      _expectEnabled(tester, strings.retakePhoto, true);
      _expectEnabled(tester, strings.saveDeliveryNote, true);
      final failedSave = controller.saves.single;

      controller.onSave = () async => _savedNoteId;
      await _tapVisible(tester, _button(strings.saveDeliveryNote));
      expect(controller.saves, hasLength(2));
      expect(controller.saves.last.jpeg, orderedEquals(failedSave.jpeg));
      expect(controller.saves.last.capturedAt, failedSave.capturedAt);
      expect(find.text(strings.deliveryNoteStorageError), findsNothing);
      expect(find.byType(DeliveryNoteUploads), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'capture fits 320x740 at 150% text with a fixed footer in $language',
      (tester) async {
        const size = Size(320, 740);
        final controller = _CaptureController();
        await _showCapture(
          tester,
          controller,
          locale: Locale(language),
          size: size,
          textScale: 1.5,
        );
        final strings = _strings(tester);
        final heading = find.text(strings.deliveryNotePhoto);
        await tester.scrollUntilVisible(
          heading,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(
          Directionality.of(tester.element(heading)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(MediaQuery.textScalerOf(tester.element(heading)).scale(10), 15);
        expect(tester.takeException(), isNull);
        _expectOnScreen(tester, _button(strings.saveDeliveryNote), size);
        _expectEnabled(tester, strings.saveDeliveryNote, false);
        expect(
          find.ancestor(
            of: _button(strings.saveDeliveryNote),
            matching: find.byType(Scrollable),
          ),
          findsNothing,
        );

        await _choosePhoto(
          tester,
          strings.addDeliveryNotePhoto,
          ImageSource.camera,
        );
        _expectPreview(tester, controller.jpeg);
        _expectEnabled(tester, strings.saveDeliveryNote, true);
        expect(tester.takeException(), isNull);
        final footer = [
          find.text(strings.deliveryNoteSavesLocally),
          find.text(strings.deliveryNoteUploadsConnected),
          _button(strings.saveDeliveryNote),
        ];
        final footerRects = [
          for (final finder in footer) tester.getRect(finder),
        ];
        final scrollable = find.byType(Scrollable).first;
        final position = tester.state<ScrollableState>(scrollable).position;
        expect(position.maxScrollExtent, greaterThan(0));
        position.jumpTo(0);
        await tester.pumpAndSettle();
        final before = position.pixels;
        await tester.drag(scrollable, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(before));
        await tester.ensureVisible(_button(strings.retakePhoto));
        await tester.pumpAndSettle();
        _expectOnScreen(tester, _button(strings.retakePhoto), size);
        for (var index = 0; index < footer.length; index++) {
          _expectOnScreen(tester, footer[index], size);
          expect(tester.getRect(footer[index]), footerRects[index]);
        }
        expect(tester.takeException(), isNull);

        await tester.tap(_button(strings.saveDeliveryNote));
        await tester.pumpAndSettle();
        expect(controller.saves, hasLength(1));
        expect(find.byType(DeliveryNoteUploads), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'pending save rejects rapid duplicates and disables both actions',
    (tester) async {
      final gate = Completer<String?>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final controller = _CaptureController()..onSave = () => gate.future;
      await _showCapture(tester, controller);
      final strings = _strings(tester);
      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.camera,
      );
      final save = _button(strings.saveDeliveryNote);
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();

      // Two taps before rebuilding also exercise the state-level busy guard.
      await tester.tap(save);
      await tester.tap(save);
      await tester.pump();
      expect(controller.saves, hasLength(1));
      _expectEnabled(tester, strings.saveDeliveryNote, false);
      _expectEnabled(tester, strings.retakePhoto, false);
      await _tapVisible(tester, save, settle: false);
      await _tapVisible(tester, _button(strings.retakePhoto), settle: false);
      expect(controller.saves, hasLength(1));
      expect(controller.captures, [ImageSource.camera]);
      expect(controller.listCalls, 0);
      _expectPreview(tester, controller.jpeg);

      gate.complete(_savedNoteId);
      await tester.pumpAndSettle();
      expect(controller.saves, hasLength(1));
      expect(find.byType(DeliveryNoteUploads), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'successful save hands the saved note to uploads and hides capture',
    (tester) async {
      final controller = _CaptureController()
        ..notes = [
          DeliveryNote(
            id: 'another-note',
            ownerScope: 'test-owner',
            capturedAt: DateTime.utc(2026, 1, 1),
            retryable: false,
          ),
          DeliveryNote(
            id: _savedNoteId,
            ownerScope: 'test-owner',
            capturedAt: DateTime.utc(2026, 1, 2),
            retryable: true,
          ),
        ];
      await _showCapture(
        tester,
        controller,
        backLabel: 'Back to test receiving',
      );
      final strings = _strings(tester);
      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.gallery,
      );
      await _tapVisible(tester, _button(strings.saveDeliveryNote));

      final uploads = tester.widget<DeliveryNoteUploads>(
        find.byType(DeliveryNoteUploads),
      );
      expect(uploads.controller, same(controller));
      expect(uploads.noteId, _savedNoteId);
      expect(controller.listCalls, greaterThan(0));
      expect(controller.saves.single.jpeg, orderedEquals(controller.jpeg));
      expect(controller.saves.single.capturedAt.isUtc, isTrue);
      expect(find.text(strings.photoWaitingUpload), findsOneWidget);
      expect(find.text(strings.deliveryNoteRejected), findsNothing);
      expect(find.text('Back to test receiving'), findsOneWidget);
      for (final label in [
        strings.noteCaptureTitle,
        strings.addDeliveryNotePhoto,
        strings.retakePhoto,
        strings.saveDeliveryNote,
        'Saves on this device.',
        'Add a photo to continue.',
      ]) {
        expect(find.text(label), findsNothing);
      }
      expect(find.byType(WorkerPhotoPreview), findsOneWidget);
      expect(find.byType(DeliveryNoteReview), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tablet photo card and footer remain centered and at most 620 wide',
    (tester) async {
      const size = Size(1024, 1366);
      final controller = _CaptureController();
      await _showCapture(tester, controller, size: size);
      final strings = _strings(tester);

      void expectCenteredContent() {
        for (final finder in [
          find.byType(Scrollable).first,
          _button(
            _preview().evaluate().isEmpty
                ? strings.addDeliveryNotePhoto
                : strings.retakePhoto,
          ),
          _button(strings.saveDeliveryNote),
        ]) {
          final rect = tester.getRect(finder);
          expect(rect.width, lessThanOrEqualTo(620));
          expect(rect.center.dx, closeTo(size.width / 2, 1));
          _expectOnScreen(tester, finder, size);
        }
        expect(tester.takeException(), isNull);
      }

      expectCenteredContent();
      await _choosePhoto(
        tester,
        strings.addDeliveryNotePhoto,
        ImageSource.camera,
      );
      expectCenteredContent();
      _expectPreview(tester, controller.jpeg);
      _expectEnabled(tester, strings.saveDeliveryNote, true);
      expect(controller.saves, isEmpty);
    },
  );
}

const _savedNoteId = 'saved-note';

Future<void> _showCapture(
  WidgetTester tester,
  _CaptureController controller, {
  Locale locale = const Locale('en'),
  Size size = const Size(390, 844),
  double textScale = 1,
  String? backLabel,
  String? initialNoteId,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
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
      home: DeliveryNoteScreen(
        controller: controller,
        receiving: _UnusedReceivingRepository(),
        backLabel: backLabel,
        initialNoteId: initialNoteId,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(DeliveryNoteScreen)));

Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);

void _expectEnabled(WidgetTester tester, String label, bool enabled) {
  expect(
    tester.widget<ButtonStyleButton>(_button(label)).onPressed,
    enabled ? isNotNull : isNull,
  );
}

Finder _preview() => find.byWidgetPredicate(
  (widget) => widget is Image && widget.image is MemoryImage,
);

void _expectPreview(WidgetTester tester, Uint8List bytes) {
  expect(_preview(), findsOneWidget);
  final preview = tester.widget<Image>(_preview());
  expect((preview.image as MemoryImage).bytes, orderedEquals(bytes));
  expect(preview.semanticLabel, _strings(tester).photoPreview);
}

void _expectOnScreen(WidgetTester tester, Finder finder, Size size) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(size.width));
  expect(rect.bottom, lessThanOrEqualTo(size.height));
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> _tapVisible(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _choosePhoto(
  WidgetTester tester,
  String action,
  ImageSource source, {
  bool settle = true,
}) async {
  final strings = _strings(tester);
  await _tapVisible(tester, _button(action));
  expect(find.text(strings.camera), findsOneWidget);
  expect(find.text(strings.photoLibrary), findsOneWidget);
  await tester.tap(
    find.text(
      source == ImageSource.camera ? strings.camera : strings.photoLibrary,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    // Finish the source sheet transition, not the pending controller operation.
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Uint8List _jpeg(int red) => image.encodeJpg(
  image.Image(width: 2, height: 3)..setPixelRgb(0, 0, red, 0, 0),
);

class _CaptureController extends ChangeNotifier
    implements DeliveryNoteController {
  final jpeg = _jpeg(40);
  final captures = <ImageSource>[];
  final saves = <({Uint8List jpeg, DateTime capturedAt})>[];
  Future<Uint8List?> Function(ImageSource)? onCapture;
  Future<String?> Function()? onSave;
  List<DeliveryNote> notes = [];
  DeliveryNoteStatus Function(DeliveryNote)? noteStatus;

  @override
  Future<Uint8List?> preview(DeliveryNote note) async => jpeg;

  @override
  Future<DeliveryNoteStatus?> status(
    DeliveryNote note, {
    bool extract = false,
  }) async => noteStatus?.call(note);
  int listCalls = 0;

  @override
  Future<Uint8List?> capture(ImageSource source) async {
    captures.add(source);
    return onCapture == null ? jpeg : await onCapture!(source);
  }

  @override
  Future<String?> save(Uint8List jpeg, DateTime capturedAt) async {
    saves.add((jpeg: jpeg, capturedAt: capturedAt));
    return onSave == null ? _savedNoteId : await onSave!();
  }

  @override
  Future<List<DeliveryNote>> list() async {
    listCalls++;
    return notes;
  }

  @override
  String? get uploadingId => activeUpload;
  String? activeUpload;
  int retries = 0;

  @override
  void retry() {
    retries++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected controller call: ${invocation.memberName}',
  );
}

class _UnusedReceivingRepository implements ReceivingRepository {
  @override
  String? get warehouseName => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected receiving call: ${invocation.memberName}',
  );
}

class _HandoffRepository extends _UnusedReceivingRepository {
  WorkerOrder order = fixtureOrder('unrelated-order');
  final lookups = <String>[];
  final controller = _HandoffSync();
  @override
  bool get active => true;
  @override
  ReceiptSyncController get sync => controller;
  @override
  Future<CachedReceiving> read() async => const CachedReceiving([], {});
  @override
  Future<WorkerOrder?> readyOrder(String id) async {
    lookups.add(id);
    return order;
  }
}

class _HandoffSync extends ChangeNotifier implements ReceiptSyncController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
