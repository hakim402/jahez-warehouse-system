import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/worker_config.dart';
import 'package:worker_mobile/features/office_requests/office_inbox_screen.dart';
import 'package:worker_mobile/features/office_requests/office_request_screen.dart';
import 'package:worker_mobile/features/office_requests/office_request_labels.dart';
import 'package:worker_mobile/features/office_requests/office_reply_screen.dart';
import 'package:worker_mobile/shared/widgets/worker_basis_selector.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/features/office_requests/office_requests.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/offline/receipt_photo_store.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/office_reply_store.dart';
import 'package:worker_mobile/offline/worker_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late WorkerDatabase db;
  late OfficeReplyStore store;
  late _Session session;
  late OfficeRequests requests;
  setUp(() {
    db = WorkerDatabase(NativeDatabase.memory());
    store = OfficeReplyStore(db);
    session = _Session();
    requests = OfficeRequests(session, store);
  });
  tearDown(() async {
    requests.dispose();
    await db.close();
  });

  testWidgets(
    'reply drawers cancel without changing the draft and save atomically',
    (tester) async {
      session.customerDelivery = true;
      await tester.runAsync(requests.load);
      final data = await tester.runAsync(() => requests.detail('review'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: OfficeReplyScreen(
            requests: requests,
            review: data!.$1,
            receipt: data.$2,
            issueId: 'issue',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final s = WorkerStrings.of(
        tester.element(find.byType(OfficeReplyScreen)),
      );
      Future<void> product() async {
        await tester.scrollUntilVisible(
          find.text(s.requestProductDetails),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.text(s.requestProductDetails)),
          alignment: 0.4,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.requestProductDetails));
        await tester.pumpAndSettle();
      }

      Finder model() => find.byWidgetPredicate((w) {
        if (w is! TextFormField || w.key is! ValueKey) return false;
        final key = (w.key as ValueKey).value;
        return key is (String, String, int) && key.$2 == 'modelNo';
      });
      await product();
      await tester.ensureVisible(model());
      await tester.enterText(model(), 'Discard me');
      tester.testTextInput.hide();
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      await product();
      expect(
        tester.widget<TextFormField>(model()).initialValue,
        isNot('Discard me'),
      );
      await tester.ensureVisible(model());
      await tester.enterText(model(), 'Saved model');
      tester.testTextInput.hide();
      await tester.tap(find.text(s.save));
      await tester.pumpAndSettle();
      final saved = await tester.runAsync(
        () => store.read(requests.key('review', 'issue')),
      );
      expect(
        (jsonDecode(saved!.draft)['edits'] as Map)['pack']['modelNo'],
        'Saved model',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all replies require a note and invalid quantities identify their field',
    (tester) async {
      session.customerDelivery = true;
      await tester.runAsync(requests.load);
      final data = await tester.runAsync(() => requests.detail('review'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: OfficeReplyScreen(
            requests: requests,
            review: data!.$1,
            receipt: data.$2,
            issueId: 'issue',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final s = WorkerStrings.of(
        tester.element(find.byType(OfficeReplyScreen)),
      );
      expect(find.text(s.deliveryRequired), findsOneWidget);
      final send = find.widgetWithText(FilledButton, s.officeSend);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      final note = find.byWidgetPredicate(
        (w) => w is TextField && w.maxLength == 2000,
      );
      await tester.enterText(note, 'Count checked');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final cartons = find.byWidgetPredicate(
        (w) =>
            w is TextFormField &&
            w.key is ValueKey &&
            (w.key as ValueKey).value == ('pack', 'cartons', 0),
      );
      await tester.scrollUntilVisible(
        cartons,
        120,
        scrollable: find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await Scrollable.ensureVisible(tester.element(cartons), alignment: 0.4);
      await tester.enterText(cartons, '1.2');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      expect(find.text(s.workerInvalidValue), findsWidgets);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      expect(session.accepted, 0);
    },
  );

  testWidgets(
    'Needs reply includes an opened old request and supports search',
    (tester) async {
      session.opened.add('notice');
      await tester.runAsync(requests.load);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: OfficeInboxScreen(requests: requests),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('RCPT-001'), findsOneWidget);
      expect(find.text('Arrival time'), findsNothing);
      await tester.enterText(find.byType(TextField), 'not-a-receipt');
      await tester.pumpAndSettle();
      expect(find.text('RCPT-001'), findsNothing);
      await tester.enterText(find.byType(TextField), 'rcpt-001');
      await tester.pumpAndSettle();
      expect(find.text('RCPT-001'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('multiple issues retain overview and issue selection', (
    tester,
  ) async {
    session.customerDelivery = true;
    session.multipleIssues = true;
    await tester.runAsync(requests.load);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: OfficeRequestScreen(
          requests: requests,
          notification: WorkerInboxItem({...session.notice, 'issueId': null}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = WorkerStrings.of(
      tester.element(find.byType(OfficeRequestScreen)),
    );
    expect(find.text(s.reviewOpenRequest), findsOneWidget);
    expect(find.text(s.officeReply), findsNothing);
    await tester.tap(find.text(s.reviewOpenRequest));
    await tester.pumpAndSettle();
    expect(find.text(s.officeReply), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('purchase order reply also requires a note before sending', (
    tester,
  ) async {
    await tester.runAsync(requests.load);
    final data = await tester.runAsync(() => requests.detail('review'));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: OfficeReplyScreen(
          requests: requests,
          review: data!.$1,
          receipt: data.$2,
          issueId: 'issue',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = WorkerStrings.of(tester.element(find.byType(OfficeReplyScreen)));
    expect(find.text(s.deliveryRequired), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, s.officeSend))
          .onPressed,
      isNull,
    );
    expect(session.accepted, 0);
  });

  testWidgets(
    'total-only packing remains editable without inventing a pack size',
    (tester) async {
      session.customerDelivery = true;
      await tester.runAsync(requests.load);
      final data = await tester.runAsync(() => requests.detail('review'));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: OfficeReplyScreen(
            requests: requests,
            review: data!.$1,
            receipt: data.$2,
            issueId: 'issue',
          ),
        ),
      );
      await tester.pumpAndSettle();
      final s = WorkerStrings.of(
        tester.element(find.byType(OfficeReplyScreen)),
      );
      final scroll = find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text(s.countOnly),
        120,
        scrollable: scroll,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(s.countOnly)),
        alignment: .4,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.countOnly));
      await tester.pumpAndSettle();
      final total = find.byWidgetPredicate(
        (w) =>
            w is TextFormField &&
            w.key is ValueKey &&
            (w.key as ValueKey).value == ('pack', 'totalUnits', 1),
      );
      await tester.ensureVisible(total);
      expect(tester.widget<TextFormField>(total).initialValue, '80');
      await tester.enterText(total, '95');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final saved = await tester.runAsync(
        () => store.read(requests.key('review', 'issue')),
      );
      final values = (jsonDecode(saved!.draft)['edits'] as Map)['pack'];
      expect(values['totalUnits'], '95');
      expect(values['unitsPerCarton'], '');
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language single issue receipt opens the request without duplicate navigation',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        session.customerDelivery = true;
        await tester.runAsync(requests.load);
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: OfficeRequestScreen(
              requests: requests,
              notification: WorkerInboxItem({
                ...session.notice,
                'issueId': null,
              }),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(OfficeRequestScreen)),
        );
        expect(find.text(s.workflowReceiptReview), findsOneWidget);
        expect(find.text(s.reviewOpenRequest), findsNothing);
        expect(find.text('Please recount.'), findsOneWidget);
        expect(find.text(s.officeReply), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Blue chargers'),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(s.deliverySummaryGoods), findsOneWidget);
        expect(
          session.viewCommands.any((command) => command['issueId'] == 'issue'),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language reply redesign preserves quantity autosave and missing photo gate',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        session.customerDelivery = true;
        await tester.runAsync(requests.load);
        final data = await tester.runAsync(() => requests.detail('review'));
        final photos = _ReplyLayoutPhotos();
        addTearDown(photos.dispose);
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
            home: OfficeReplyScreen(
              requests: requests,
              review: data!.$1,
              receipt: data.$2,
              issueId: 'issue',
              photos: photos,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(OfficeReplyScreen));
        final strings = WorkerStrings.of(context);
        final mainScroll = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        expect(find.text(strings.replyUpdateHint), findsOneWidget);
        expect(find.text(strings.reviewOfficeRequest), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, strings.officeSend),
              )
              .onPressed,
          isNull,
        );
        final quantity = find.byWidgetPredicate(
          (widget) =>
              widget is TextFormField &&
              widget.key is ValueKey &&
              (widget.key as ValueKey).value == ('pack', 'cartons', 0),
        );
        await tester.scrollUntilVisible(quantity, 120, scrollable: mainScroll);
        await tester.enterText(quantity, '3');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(find.text('120'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text(strings.sizeAndWeight),
          120,
          scrollable: mainScroll,
        );
        await tester.tap(find.text(strings.sizeAndWeight));
        await tester.pumpAndSettle();
        final dropdowns = find.byType(WorkerBasisSelector);
        expect(dropdowns, findsNWidgets(2));
        await tester.ensureVisible(dropdowns.first);
        await tester.pumpAndSettle();
        await tester.tap(dropdowns.first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text(strings.deliveryBasisDimensions).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.deliveryBasisDimensions).last);
        await tester.pumpAndSettle();
        Finder drawerField(String name) => find.byWidgetPredicate(
          (w) =>
              w is TextFormField &&
              w.key is ValueKey &&
              (w.key as ValueKey).value == ('pack', name, 0),
        );
        for (final pair in [
          ('lengthCm', '100'),
          ('widthCm', '1500'),
          ('heightCm', '80'),
        ]) {
          await tester.ensureVisible(drawerField(pair.$1));
          await tester.enterText(drawerField(pair.$1), pair.$2);
          await tester.pump();
        }
        tester.testTextInput.hide();
        await tester.ensureVisible(dropdowns.last);
        await tester.tap(dropdowns.last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.text(strings.deliveryBasisPerCarton).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.deliveryBasisPerCarton).last);
        await tester.pumpAndSettle();
        await tester.ensureVisible(drawerField('weightValue'));
        await tester.enterText(drawerField('weightValue'), '40');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(find.text('36 CBM'), findsOneWidget);
        expect(find.text('120 kg'), findsOneWidget);
        await tester.tap(find.text(strings.save));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(strings.requestProductDetails),
          120,
          scrollable: mainScroll,
        );
        await tester.tap(find.text(strings.requestProductDetails));
        await tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is TextFormField &&
                w.key is ValueKey &&
                (w.key as ValueKey).value == ('pack', 'totalUnits', 1),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('120'),
          ),
          findsOneWidget,
        );
        final modelField = find.byWidgetPredicate(
          (w) =>
              w is TextFormField &&
              w.key is ValueKey &&
              (w.key as ValueKey).value == ('pack', 'modelNo', 1),
        );
        await tester.ensureVisible(modelField);
        await tester.enterText(modelField, 'Updated model');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(strings.officeDamaged));
        await tester.tap(find.text(strings.officeDamaged));
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.save));
        await tester.pumpAndSettle();

        final note = find.byWidgetPredicate(
          (w) => w is TextField && w.maxLength == 2000,
        );
        await tester.scrollUntilVisible(note, -120, scrollable: mainScroll);
        await tester.enterText(note, 'Count checked');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, strings.officeSend),
              )
              .onPressed,
          isNull,
        );
        await tester.scrollUntilVisible(
          find.text(strings.officeAddPhoto),
          120,
          scrollable: mainScroll,
        );
        final addPhoto = find.widgetWithText(
          OutlinedButton,
          strings.officeAddPhoto,
        );
        await tester.ensureVisible(addPhoto);
        await tester.pumpAndSettle();
        await tester.tap(addPhoto);
        await tester.pumpAndSettle();
        expect(find.text(strings.photoLibrary), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'fresh cache stores only logistics fields and safe photo references',
    () async {
      await requests.load();
      await requests.detail('review');
      final row = (await db.select(db.officeReviewCache).get()).single;
      final raw = '${row.review} ${row.receipt}';
      for (final secret in [
        'cost',
        'price',
        'accessToken',
        'secret',
        'password',
        'email',
        'phone',
        'javascript:',
      ]) {
        expect(raw, isNot(contains(secret)));
      }
      final cached = (await store.requests.detail(
        requests.owner,
        'review',
        () => true,
      ))!;
      expect(cached.review.latestLines.single['unexpectedKind'], 'unknown');
      expect(cached.review.latestLines.single['observedName'], 'Blue chargers');
      expect(cached.review.products['product']!.nameFor('zh'), '充电器');
      expect(cached.review.products['product']!.photoUrl, isNull);
      expect(cached.review.issues.single['requiredEvidence'], ['piece_photo']);
      expect(cached.review.viewed, isFalse);
      expect(cached.review.history.single['actorName'], session.reviewerName);
      expect(cached.review.history.single['actorId'], 'reviewer');
      expect(cached.review.history.single['revision'], 2);
      expect(cached.receipt.number, 'RCPT-001');
    },
  );

  test(
    'v7 upgrade retains drafts, immutable replies and cached order rows',
    () async {
      final directory = await Directory.systemTemp.createTemp('office-v7');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      var legacy = WorkerDatabase(NativeDatabase(file));
      final old = OfficeReplyStore(legacy);
      final key = requests.key('review', 'issue');
      await old.save(key, 2, {'note': 'keep', 'edits': {}});
      final command = await old.freeze(key, 2, 'keep', []);
      await legacy.customStatement(
        "INSERT INTO cached_orders VALUES ('scope', 'order', '{}', 0)",
      );
      await legacy.close();
      final sqlite = sqlite3.open(file.path);
      sqlite.execute(
        'DROP TABLE office_inbox_cache; DROP TABLE office_inbox_states; DROP TABLE office_review_cache; DROP TABLE office_acknowledgments; PRAGMA user_version=7;',
      );
      sqlite.close();
      legacy = WorkerDatabase(NativeDatabase(file));
      addTearDown(legacy.close);
      expect((await OfficeReplyStore(legacy).read(key))!.outgoing, command);
      expect(await legacy.select(legacy.cachedOrders).get(), hasLength(1));
      expect(await legacy.select(legacy.officeReviewCache).get(), isEmpty);
      expect(
        (await legacy.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version'),
        10,
      );
    },
  );

  test(
    'cached inbox, detail, views and exact reply survive offline database restart',
    () async {
      final directory = await Directory.systemTemp.createTemp('office-restart');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/worker.sqlite');
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      store = OfficeReplyStore(db);
      requests.dispose();
      requests = OfficeRequests(session, store);
      await requests.load();
      final (review, _) = await requests.detail('review');
      final synced = requests.lastSynced;
      session.unavailable = true;
      await requests.open(requests.items['notice']!);
      await requests.view(review, null);
      await requests.view(review, 'issue');
      expect(requests.items['notice']!.opened, isFalse);
      expect(
        (await store.requests.pending(requests.owner, () => true)),
        hasLength(3),
      );
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'Counted offline', 'edits': {}});
      final command = await store.freeze(key, 2, 'Counted offline', []);
      await expectLater(
        requests.send(key, command),
        throwsA(isA<ApiFailure>()),
      );
      requests.dispose();
      await db.close();
      db = WorkerDatabase(NativeDatabase(file));
      store = OfficeReplyStore(db);
      requests = OfficeRequests(session, store);
      await requests.load();
      expect(requests.offline, isTrue);
      expect(
        requests.lastSynced!.millisecondsSinceEpoch ~/ 1000,
        synced!.millisecondsSinceEpoch ~/ 1000,
      );
      expect(requests.items, hasLength(2));
      final (cached, receipt) = await requests.detail('review');
      expect(cached.revision, 2);
      expect(cached.history.single['actorName'], session.reviewerName);
      expect(cached.history.single['actorId'], 'reviewer');
      expect(cached.history.single['revision'], 2);
      expect(cached.viewed, isFalse);
      expect(receipt.lines.single['observedName'], 'Blue chargers');
      expect(requests.cachedDetails, contains('review'));
      expect((await store.read(key))!.outgoing, command);
      session.unavailable = false;
      session.reviewerName = 'Updated reviewer 王明';
      await Future.wait([
        requests.replayPending(() => true),
        requests.replayPending(() => true),
      ]);
      expect(session.replyCommands, [command]);
      expect(session.accepted, 1);
      expect(session.opened, contains('notice'));
      expect(session.viewCommands, hasLength(2));
      expect(await store.requests.pending(requests.owner, () => true), isEmpty);
      expect(await store.read(key), isNull);
      final (refreshed, _) = await requests.detail('review');
      expect(refreshed.history.single['actorName'], session.reviewerName);
      expect(
        refreshed.history.single['actorId'],
        cached.history.single['actorId'],
      );
      expect(
        refreshed.history.single['revision'],
        cached.history.single['revision'],
      );
    },
  );

  test(
    'cross-device evidence manifest caches safely and invalidates on denial',
    () async {
      session.evidenceManifest = {
        'receiptId': 'receipt',
        'warehouseId': _warehouse,
        'entries': [
          {
            'id': 'file-1',
            'uploadId': 'upload-1',
            'purpose': 'piece_photo',
            'entityType': 'receipt_line',
            'entityId': 'line',
            'contentType': 'image/jpeg',
            'sizeBytes': 12,
            'sha256': 'ab',
            'createdAt': '2026-12-25T08:00:00Z',
          },
          {'id': 'bad'},
        ],
        'issues': [
          {
            'issueId': 'issue',
            'receiptLineId': 'line',
            'status': 'returned',
            'required': [
              {'purpose': 'piece_photo', 'fulfilled': true},
              {'purpose': 'damage_photo', 'fulfilled': false},
            ],
          },
          {'issueId': 'ignored'},
        ],
        'supplierPaperwork': {'uploaded': true},
        'nextCursor': null,
      };
      final photos = ReceiptPhotoController(
        session,
        ReceiptPhotoStore(db),
        ReceiptSyncController(session, ReceivingStore(db)),
      );
      final manifest = await photos.evidence('receipt');
      expect(manifest!.entries, hasLength(1));
      expect(manifest.entries.single.uploadId, 'upload-1');
      expect(manifest.entriesFor('piece_photo', 'line'), hasLength(1));
      expect(manifest.entriesFor('piece_photo', null), isEmpty);
      expect(manifest.fulfilled('issue', 'piece_photo'), isTrue);
      expect(manifest.fulfilled('issue', 'damage_photo'), isFalse);
      expect(manifest.supplierPaperworkUploaded, isTrue);
      expect(manifest.fromCache, isFalse);
      session.unavailable = true;
      final cached = await photos.evidence('receipt');
      expect(cached!.fromCache, isTrue);
      expect(cached.entries.single.id, 'file-1');
      expect(cached.fulfilled('issue', 'piece_photo'), isTrue);
      session.unavailable = false;
      session.evidenceStatus = 404;
      await expectLater(photos.evidence('receipt'), throwsA(isA<ApiFailure>()));
      session.unavailable = true;
      await expectLater(photos.evidence('receipt'), throwsA(isA<ApiFailure>()));
      photos.dispose();
    },
  );

  test(
    'legacy v8 cached history without a name remains readable offline',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      final json = review.toJson();
      reviewRows(json['history']).single.remove('actorName');
      await db.customStatement(
        'UPDATE office_review_cache SET review = ? WHERE owner_scope = ? AND review_id = ?',
        [jsonEncode(json), requests.owner, 'review'],
      );
      requests.dispose();
      requests = OfficeRequests(session, store);
      session.unavailable = true;
      await requests.load();
      final (cached, _) = await requests.detail('review');
      expect(cached.history.single.containsKey('actorName'), isFalse);
      expect(cached.history.single['actorId'], 'reviewer');
      expect(cached.history.single['revision'], 2);
    },
  );

  test(
    'malformed or blank actor names cannot enter the logistics cache',
    () async {
      final (review, _) = await requests.detail('review');
      for (final value in [
        null,
        '',
        '  ',
        12,
        true,
        {'phone': 'secret'},
      ]) {
        final json = review.toJson();
        reviewRows(json['history']).single['actorName'] = value;
        final safe = WorkerReview(json).toJson();
        expect(reviewRows(safe['history']).single['actorName'], isNull);
        expect(jsonEncode(safe), isNot(contains('secret')));
      }
    },
  );

  for (final status in [403, 404]) {
    test(
      '$status detail denial removes linked snapshots, inbox and private drafts',
      () async {
        await requests.load();
        await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'private'});
        session.reviewFailure = ApiFailure(status);
        await expectLater(
          requests.detail('review'),
          throwsA(isA<ApiFailure>()),
        );
        expect(
          await store.requests.detail(requests.owner, 'review', () => true),
          isNull,
        );
        expect(requests.items.keys, ['message']);
        expect(await store.read(key), isNull);
        expect(requests.offline, isFalse);
      },
    );
    test(
      '$status reply denial after revalidation removes private request data',
      () async {
        await requests.load();
        final (review, _) = await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'private'});
        final command = await store.freeze(key, 2, 'private', []);
        session.unavailable = true;
        await requests.view(review, 'issue');
        session.unavailable = false;
        session.replyFailure = ApiFailure(status);
        await expectLater(
          requests.send(key, command),
          throwsA(isA<ApiFailure>()),
        );
        expect(
          await store.requests.detail(requests.owner, 'review', () => true),
          isNull,
        );
        expect(requests.items.keys, ['message']);
        expect(await store.read(key), isNull);
        expect(
          await store.requests.pending(requests.owner, () => true),
          isEmpty,
        );
        expect(session.accepted, 0);
        expect(requests.offline, isFalse);
      },
    );
    test(
      '$status inbox denial purges the cache instead of falling back',
      () async {
        await requests.load();
        await requests.detail('review');
        session.inboxFailure = ApiFailure(status);
        await requests.load();
        expect(requests.items, isEmpty);
        expect(requests.lastSynced, isNull);
        expect(requests.offline, isFalse);
        expect(await db.select(db.officeReviewCache).get(), isEmpty);
      },
    );
  }

  test(
    'sign-out purge clears private cache and editable drafts without losing frozen replies',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      final key = requests.key('review', 'issue');
      final editable = requests.key('review', 'other');
      await store.save(editable, 2, {'note': 'private'});
      await store.save(key, 2, {'note': 'sent'});
      final command = await store.freeze(key, 2, 'sent', []);
      session.unavailable = true;
      await requests.view(review, 'issue');
      await store.purgeEditable();
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
      expect(await db.select(db.officeReviewCache).get(), isEmpty);
      expect(await db.select(db.officeAcknowledgments).get(), isEmpty);
      expect(await store.read(editable), isNull);
      expect((await store.read(key))!.outgoing, command);
    },
  );

  for (final scope in [
    'other-worker',
    'other-tenant',
    'other-warehouse',
    'other-region',
  ]) {
    test(
      '$scope cannot read the previous owner cache or send their command',
      () async {
        await requests.load();
        await requests.detail('review');
        final key = requests.key('review', 'issue');
        await store.save(key, 2, {'note': 'keep'});
        final command = await store.freeze(key, 2, 'keep', []);
        session.owner = scope;
        session.scope = '$scope-session';
        final peer = OfficeRequests(session, store);
        addTearDown(peer.dispose);
        session.unavailable = true;
        await peer.load();
        expect(peer.items, isEmpty);
        await expectLater(peer.detail('review'), throwsA(isA<ApiFailure>()));
        expect(await store.pending(peer.owner), isEmpty);
        await expectLater(peer.send(key, command), throwsA(isA<ApiFailure>()));
        await expectLater(
          requests.detail('review'),
          throwsA(isA<ApiFailure>()),
        );
      },
    );
  }

  test(
    'late inbox response cannot repopulate cleared cache after switch',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      session.beforeInbox = () async {
        started.complete();
        await release.future;
      };
      final load = requests.load();
      await started.future;
      session.scope = 'new-session';
      session.owner = 'new-owner';
      await store.purgeEditable();
      release.complete();
      await load;
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
      expect(await db.select(db.officeInboxStates).get(), isEmpty);
    },
  );

  test(
    'late detail response cannot repopulate cleared cache after switch',
    () async {
      final started = Completer<void>();
      final release = Completer<void>();
      session.beforeReceipt = () async {
        started.complete();
        await release.future;
      };
      final detail = requests.detail('review');
      await started.future;
      session.scope = 'new-session';
      await store.purgeEditable();
      release.complete();
      await expectLater(detail, throwsA(isA<ApiFailure>()));
      expect(await db.select(db.officeReviewCache).get(), isEmpty);
    },
  );

  test(
    'guarded transaction rolls back a write when the active session changes',
    () async {
      var checks = 0;
      await expectLater(
        store.requests.saveInbox(requests.owner, [
          WorkerInboxItem(session.message),
        ], () => ++checks < 2),
        throwsA(isA<ApiFailure>()),
      );
      expect(await db.select(db.officeInboxCache).get(), isEmpty);
    },
  );

  test(
    'lost reply response retries the original payload after a later Office revision',
    () async {
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'exact'});
      final command = await store.freeze(key, 2, 'exact', []);
      session.loseResponse = true;
      await expectLater(
        requests.send(key, command),
        throwsA(isA<ApiFailure>()),
      );
      expect(session.accepted, 1);
      session.revision = 7;
      await Future.wait([
        requests.replayPending(() => true),
        requests.send(key, command),
      ]);
      expect(session.replyCommands, [command, command]);
      expect(session.accepted, 1);
      expect(await store.read(key), isNull);
    },
  );

  test(
    'stale reply retains the draft and requires explicit fresh review before submission',
    () async {
      final key = requests.key('review', 'issue');
      final draft = {
        'note': 'offline',
        'edits': {
          'pack': {'cartons': '2'},
        },
      };
      await store.save(key, 2, draft);
      final command = await store.freeze(key, 2, 'offline', []);
      session.revision = 3;
      await requests.replayPending(() => true);
      final saved = (await store.read(key))!;
      expect(saved.needsRebase, isTrue);
      expect(jsonDecode(saved.draft), draft);
      expect(saved.outgoing, isNull);
      await expectLater(store.freeze(key, 3, 'offline', []), throwsStateError);
      final (latest, _) = await requests.detail('review', requireOnline: true);
      await store.save(key, latest.revision, draft, rebase: true);
      final fresh = await store.freeze(key, 3, 'offline', []);
      expect(fresh, isNot(command));
      await requests.send(key, fresh);
      expect(session.accepted, 1);
    },
  );

  test(
    'partial pages merge duplicate IDs and remove definitively inaccessible old items',
    () async {
      session.pages = {
        'first': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
        'next': WorkerInboxPage({
          'items': [
            session.notice,
            {...session.message, 'id': 'old'},
          ],
          'nextCursor': null,
        }),
      };
      await requests.load();
      await requests.load(more: true);
      expect(requests.items.keys, ['notice', 'old']);
      session.removed.add('old');
      await requests.load();
      expect(requests.items.keys, ['notice']);
      expect(requests.partial, isTrue);
      expect(requests.cursor, 'next');
    },
  );

  test(
    'repeated cursors stop pagination without claiming complete results',
    () async {
      session.pages = {
        'first': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
        'next': WorkerInboxPage({
          'items': [session.notice],
          'nextCursor': 'next',
        }),
      };
      await requests.load();
      await requests.load(more: true);
      expect(requests.cursor, isNull);
      expect(requests.failed, isTrue);
      expect(requests.partial, isTrue);
      requests.dispose();
      requests = OfficeRequests(session, store);
      session.unavailable = true;
      await requests.load();
      expect(requests.partial, isTrue);
    },
  );

  test(
    'offline acknowledgments reuse stable IDs and never invent server viewed/opened timestamps',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      session.unavailable = true;
      await requests.open(requests.items['message']!);
      await requests.view(review, null);
      await requests.view(review, 'issue');
      final commands = await store.requests.pending(requests.owner, () => true);
      await requests.view(review, 'issue');
      expect(
        (await store.requests.pending(
          requests.owner,
          () => true,
        )).map((row) => row.command),
        commands.map((row) => row.command),
      );
      expect(requests.items['message']!.opened, isFalse);
      expect((await requests.detail('review')).$1.viewed, isFalse);
      session.unavailable = false;
      await requests.replayPending(() => true);
      expect(
        session.viewCommands.map((value) => value['clientOperationId']),
        commands
            .where((row) => row.target.startsWith('view:'))
            .map(
              (row) => (jsonDecode(row.command) as Map)['clientOperationId'],
            ),
      );
    },
  );

  test(
    'stale queued view refreshes without deleting a correction draft',
    () async {
      await requests.load();
      final (review, _) = await requests.detail('review');
      session.unavailable = true;
      await requests.view(review, 'issue');
      final key = requests.key('review', 'issue');
      await store.save(key, 2, {'note': 'Recounted offline', 'edits': {}});
      session.unavailable = false;
      session.revision = 3;
      session.viewFailure = const ApiFailure(409, 'STALE_REVIEW');
      await requests.replayPending(() => true);
      expect(await store.requests.pending(requests.owner, () => true), isEmpty);
      expect(
        (await store.requests.detail(
          requests.owner,
          'review',
          () => true,
        ))!.review.revision,
        3,
      );
      expect((await store.read(key))!.revision, 2);
      expect(requests.cachedDetails, isEmpty);
      expect(requests.offline, isFalse);
    },
  );

  for (final status in [403, 404]) {
    testWidgets(
      'live $status closes a saved correction and purges its private data',
      (tester) async {
        late WorkerReview review;
        late ReceiptAcknowledgment receipt;
        await tester.runAsync(() async {
          await requests.load();
          final detail = await requests.detail('review');
          review = detail.$1;
          receipt = detail.$2;
          await store.save(requests.key('review', 'issue'), 1, {
            'note': 'Private draft',
            'edits': {},
          });
          session.reviewFailure = ApiFailure(status);
        });
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => OfficeReplyScreen(
                        requests: requests,
                        review: review,
                        receipt: receipt,
                        issueId: 'issue',
                      ),
                    ),
                  ),
                  child: const Text('Open saved correction'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open saved correction'));
        await tester.pumpAndSettle();
        expect(find.byType(OfficeReplyScreen), findsNothing);
        await tester.runAsync(() async {
          expect(await db.select(db.officeReviewCache).get(), isEmpty);
          expect(await store.read(requests.key('review', 'issue')), isNull);
        });
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language named full history and approval wrap at 320px', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      session.history = _namedHistory;
      session.status = 'approved';
      await tester.runAsync(() async {
        await requests.load();
        await requests.detail('review');
        session.unavailable = true;
        await requests.load();
      });
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.35)),
            child: child!,
          ),
          home: OfficeRequestScreen(
            requests: requests,
            notification: WorkerInboxItem({...session.notice, 'issueId': null}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OfficeRequestScreen));
      final s = WorkerStrings.of(context);
      expect(
        Directionality.of(context),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      expect(find.textContaining(_ownerName), findsWidgets);
      final review = await tester.runAsync(
        () => store.requests.detail(requests.owner, 'review', () => true),
      );
      for (final value in [
        null,
        '',
        '  ',
        12,
        {'phone': 'secret'},
      ]) {
        expect(
          reviewActor(s, review!.review, {
            'actorId': 'legacy-office',
            'actorName': value,
          }),
          s.officeStaff,
        );
      }
      expect(
        reviewActor(s, review!.review, {
          'actorId': 'worker',
          'actorName': 'Never show self name',
        }),
        s.officeWorker,
      );
      expect(reviewActor(s, review.review, {'actorId': null}), s.officeSystem);
      expect(reviewActor(s, review.review, {'actorId': ''}), s.officeSystem);
      await tester.scrollUntilVisible(find.text(s.workflowFullHistory), 150);
      await Scrollable.ensureVisible(
        tester.element(find.text(s.workflowFullHistory)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.workflowFullHistory));
      await tester.pumpAndSettle();
      for (final (index, action) in [
        s.officeSubmitted,
        s.officeOpenedReview,
        s.officeReturnedAction,
        s.officeReplied,
        s.officeIdentityResolved,
        s.officeResolvedAction,
        s.officeReassigned,
        s.officeApprovedAction,
      ].indexed) {
        await tester.scrollUntilVisible(
          find.text(action),
          index == 0 ? 150 : -150,
        );
        await tester.ensureVisible(find.text(action));
        await tester.pumpAndSettle();
        final event = _namedHistory[index];
        final metadata = reviewEventMetadata(context, review.review, event);
        expect(find.text(metadata), findsWidgets);
        expect(metadata, contains(s.officeRevision(event['revision'] as int)));
        expect(
          metadata,
          contains(
            MaterialLocalizations.of(context).formatShortDate(
              DateTime.parse(event['createdAt'] as String).toLocal(),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
      expect(find.textContaining('Never show self name'), findsNothing);
      expect(find.textContaining('legacy-office'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    testWidgets(
      '$language cached question and reply preserve named reviewer context',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        session.reviewerName = _reviewerName;
        late WorkerReview review;
        late ReceiptAcknowledgment receipt;
        await tester.runAsync(() async {
          await requests.load();
          final detail = await requests.detail('review');
          review = detail.$1;
          receipt = detail.$2;
          session.unavailable = true;
          await requests.load();
        });
        Widget app(Widget screen) => MaterialApp(
          locale: Locale(language),
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.35)),
            child: child!,
          ),
          home: screen,
        );
        await tester.pumpWidget(
          app(
            OfficeRequestScreen(
              requests: requests,
              notification: requests.items['notice']!,
            ),
          ),
        );
        await tester.pumpAndSettle();
        final metadata = reviewEventMetadata(
          tester.element(find.byType(OfficeRequestScreen)),
          review,
          review.question('issue')!,
        );
        await tester.scrollUntilVisible(find.text(metadata), 150);
        expect(find.text(metadata), findsWidgets);
        expect(find.text('Please recount.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(
          app(
            OfficeReplyScreen(
              requests: requests,
              review: review,
              receipt: receipt,
              issueId: 'issue',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text(metadata), 120);
        expect(find.text(metadata), findsOneWidget);
        expect(find.text('Please recount.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '$language cached inbox, message, correction and reply fit 320px offline',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.runAsync(() async {
          await requests.load();
          await requests.detail('review');
          session.unavailable = true;
          await requests.load();
        });
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.35)),
              child: child!,
            ),
            home: OfficeInboxScreen(requests: requests),
          ),
        );
        await tester.pumpAndSettle();
        final strings = WorkerStrings.of(
          tester.element(find.byType(OfficeInboxScreen)),
        );
        expect(find.text(strings.officeOffline), findsOneWidget);
        expect(
          find.textContaining(strings.officeLastSynced('').trim()),
          findsOneWidget,
        );
        await tester.tap(find.text(strings.officeAll));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Arrival time'),
          100,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Arrival time'));
        await tester.pumpAndSettle();
        expect(find.text('Please confirm arrival.'), findsOneWidget);
        expect(requests.items['message']!.opened, isFalse);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(strings.officeUpdate),
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text(strings.officeUpdate).first);
        await tester.pumpAndSettle();
        expect(find.byType(OfficeRequestScreen), findsOneWidget);
        expect(find.text(strings.officeCachedDetail), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('80'),
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('80'), findsWidgets);
        await tester.tap(find.text(strings.officeReply));
        await tester.pumpAndSettle();
        expect(find.byType(OfficeReplyScreen), findsOneWidget);
        final note = find.byWidgetPredicate(
          (widget) => widget is TextField && widget.maxLength == 2000,
        );
        await tester.scrollUntilVisible(
          note,
          150,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.enterText(note, 'Counted offline');
        await tester.pumpAndSettle();
        await tester.tap(find.text(strings.officeSend));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(strings.workflowReplyQueued),
          -150,
          scrollable: find
              .descendant(
                of: find.byType(OfficeReplyScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text(strings.workflowReplyQueued), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
    testWidgets(
      '$language uncached offline inbox is not a false empty success',
      (tester) async {
        session.unavailable = true;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: OfficeInboxScreen(requests: requests),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(OfficeInboxScreen)),
        );
        expect(find.text(s.officeNoCached), findsOneWidget);
        expect(find.text(s.officeNoRequests), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

const _warehouse = WorkerConfig.yiwuWarehouseId;
const _reviewerName = 'Alexandra Office Reviewer 王明 عبدالرحمن الطويل';
const _ownerName = 'Sam Warehouse Owner 李华 المسؤول عن المراجعة';
final _namedHistory = <ReviewJson>[
  for (final (index, action) in [
    'opened',
    'viewed',
    'returned',
    'replied',
    'identity_resolved',
    'resolved',
    'reassigned',
    'approved',
  ].indexed)
    {
      'id': 'history-$index',
      'action': action,
      'actorId': switch (index) {
        0 || 3 => 'worker',
        1 || 2 => 'reviewer',
        5 => 'legacy-office',
        6 => null,
        _ => 'owner',
      },
      'actorName': switch (index) {
        0 || 3 => 'Never show self name',
        1 || 2 => _reviewerName,
        5 => '  ',
        6 => null,
        _ => _ownerName,
      },
      'issueId': index == 2 || index == 3 || index == 5 ? 'issue' : null,
      'revision': index + 1,
      'createdAt': '2026-12-25T08:0$index:00Z',
    },
];

class _Session extends Fake implements SessionController {
  String scope = 'region-tenant-worker-warehouse-session';
  String owner = 'region-tenant-worker-warehouse';
  bool unavailable = false;
  ApiFailure? reviewFailure;
  ApiFailure? inboxFailure;
  ApiFailure? viewFailure;
  ApiFailure? replyFailure;
  Future<void> Function()? beforeInbox;
  Future<void> Function()? beforeReceipt;
  Map<String, WorkerInboxPage>? pages;
  int revision = 2;
  String status = 'returned';
  bool customerDelivery = false;
  bool multipleIssues = false;
  String reviewerName = 'Office reviewer 王明';
  List<ReviewJson>? history;
  Map<String, Object?>? evidenceManifest;
  int? evidenceStatus;
  int accepted = 0;
  bool loseResponse = false;
  final opened = <String>{};
  final removed = <String>{};
  final viewCommands = <ReviewJson>[];
  final replyCommands = <String>[];
  final applied = <String>{};
  @override
  String get receivingScope => scope;
  @override
  String get receivingOwnerScope => owner;
  @override
  WorkerConfig get config =>
      const WorkerConfig(apiBaseUrl: 'https://test.invalid');
  @override
  Warehouse? get warehouse => null;

  ReviewJson get notice => {
    'id': 'notice',
    'warehouseId': _warehouse,
    'kind': 'returned',
    'reviewId': 'review',
    'issueId': 'issue',
    'createdAt': '2026-12-25T08:00:00Z',
    if (opened.contains('notice')) 'openedAt': '2026-12-25T08:30:00Z',
  };
  ReviewJson get message => {
    'id': 'message',
    'warehouseId': _warehouse,
    'kind': 'message',
    'subject': 'Arrival time',
    'message': 'Please confirm arrival.',
    'senderName': 'Office',
    'createdAt': '2026-12-25T08:01:00Z',
    if (opened.contains('message')) 'openedAt': '2026-12-25T08:30:00Z',
    'price': 'secret',
  };
  static const line = <String, Object?>{
    'id': 'pack',
    'receiptLineId': 'pack',
    'orderLineId': null,
    'productId': 'product',
    'unexpectedKind': 'unknown',
    'observedName': 'Blue chargers',
    'cartons': 2,
    'unitsPerCarton': 40,
    'totalUnits': 80,
    'condition': 'ok',
    'price': 'secret',
  };
  void check() {
    if (unavailable) throw const ApiFailure();
  }

  @override
  void addListener(void Function() listener) {}

  @override
  void removeListener(void Function() listener) {}

  @override
  Future<ReceiptEvidenceManifest> fetchReceiptEvidence(
    String scope,
    String receiptId,
  ) async {
    if (evidenceStatus != null) throw ApiFailure(evidenceStatus!);
    if (unavailable) throw const ApiFailure();
    final manifest = ReceiptEvidenceManifest.fromJson(
      evidenceManifest,
      receiptId: receiptId,
      syncedAt: DateTime.utc(2026, 12, 25),
    );
    if (manifest == null) throw const ApiFailure(409);
    return manifest;
  }

  @override
  Future<WorkerInboxPage> fetchOfficeInbox(
    String scope, {
    String? after,
  }) async {
    await beforeInbox?.call();
    check();
    if (inboxFailure != null) throw inboxFailure!;
    return pages?[after ?? 'first'] ??
        WorkerInboxPage({
          'items': [notice, message],
          'nextCursor': null,
        });
  }

  @override
  Future<WorkerInboxItem> inboxItem(String scope, String id) async {
    check();
    if (removed.contains(id)) throw const ApiFailure(404);
    return WorkerInboxItem(id == 'notice' ? notice : {...message, 'id': id});
  }

  @override
  Future<WorkerInboxItem> openOfficeRequest(String scope, String id) async {
    check();
    if (removed.contains(id)) throw const ApiFailure(404);
    opened.add(id);
    return WorkerInboxItem(id == 'notice' ? notice : {...message, 'id': id});
  }

  @override
  Future<WorkerReview> fetchOfficeReview(String scope, String id) async {
    check();
    if (reviewFailure != null) throw reviewFailure!;
    return WorkerReview({
      'id': 'review',
      'warehouseId': _warehouse,
      'receiptId': 'receipt',
      'orderId': customerDelivery ? null : 'order',
      if (customerDelivery) 'source': 'customer_delivery',
      'workerId': 'worker',
      'revision': revision,
      'status': status,
      'expectedLines': [],
      'actualRevisions': [
        {
          'revision': 1,
          'lines': [line],
          'cost': 'secret',
        },
      ],
      'issues': [
        if (multipleIssues)
          {
            'id': 'second',
            'kind': 'quantity_mismatch',
            'status': 'returned',
            'receiptLineId': 'pack',
          },
        {
          'id': 'issue',
          'kind': 'unknown_product',
          'status': 'returned',
          'receiptLineId': 'pack',
          'requiredEvidence': ['piece_photo', 'password'],
          'expected': {'cost': 'secret'},
        },
      ],
      'history':
          history ??
          [
            {
              'id': 'event',
              'action': 'returned',
              'issueId': 'issue',
              'note': 'Please recount.',
              'actorId': 'reviewer',
              'actorName': reviewerName,
              'revision': 2,
              'createdAt': '2026-12-25T08:00:00Z',
              'accessToken': 'secret',
              'email': 'secret',
              'phone': 'secret',
            },
          ],
      'products': [
        {
          'id': 'product',
          'nameEn': 'Charger',
          'nameCn': '充电器',
          'nameAr': 'شاحن',
          'photoUrl': 'javascript:secret',
          'price': 'secret',
        },
      ],
      'password': 'secret',
    });
  }

  @override
  Future<ReceiptAcknowledgment> fetchOfficeReceipt(
    String scope,
    WorkerReview review,
  ) async {
    await beforeReceipt?.call();
    check();
    return ReceiptAcknowledgment.fromJson({
      'id': 'receipt',
      'receiptNo': 'RCPT-001',
      'orderId': customerDelivery ? null : 'order',
      if (customerDelivery) 'source': 'customer_delivery',
      'warehouseId': _warehouse,
      'orderStatus': 'received',
      'stockState': 'held',
      'findings': [],
      'lines': [line],
      'approvedLines': [
        {
          'id': 'pack',
          'cartons': 2,
          'product': {
            'nameEn': 'Charger',
            'photoUrl': 'javascript:secret',
            'cost': 'secret',
          },
        },
      ],
      'cost': 'secret',
    });
  }

  @override
  Future<ReviewJson> writeOfficeReview(
    String scope,
    String id, {
    required bool reply,
    required ReviewJson command,
  }) async {
    check();
    if (!reply) {
      if (viewFailure != null) throw viewFailure!;
      viewCommands.add(command);
      return {'id': id, 'revision': revision};
    }
    if (replyFailure != null) throw replyFailure!;
    final raw = jsonEncode(command);
    replyCommands.add(raw);
    final operation = command['clientOperationId'] as String;
    if (applied.contains(operation)) return {'id': id, 'revision': revision};
    if (command['expectedRevision'] != revision) {
      throw const ApiFailure(409, 'STALE_REVIEW');
    }
    applied.add(operation);
    accepted++;
    revision++;
    if (loseResponse) {
      loseResponse = false;
      throw const ApiFailure(503);
    }
    return {'id': id, 'revision': revision};
  }
}

class _ReplyLayoutPhotos extends ChangeNotifier
    implements ReceiptPhotoController {
  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async => [];
  @override
  Future<ReceiptEvidenceManifest?> evidence(String receiptId) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
