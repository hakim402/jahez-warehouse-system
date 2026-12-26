import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/delivery_note_status.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/session_screen.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_review.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/worker_status_view.dart';

void main() {
  for (final phase in [SessionPhase.storageBlocked, SessionPhase.blocked]) {
    testWidgets('storage failure in $phase keeps the permitted callbacks', (
      tester,
    ) async {
      final session = _Session(phase, SessionIssue.storage);
      addTearDown(session.dispose);
      await _show(tester, SessionScreen(session: session));
      final strings = _strings(tester);

      expect(find.byType(WorkerStatusView), findsOneWidget);
      expect(find.text(strings.storageAccessTitle), findsOneWidget);
      expect(find.text(strings.storageAccessMessage), findsOneWidget);
      expect(find.text(strings.storageError), findsNothing);
      expect(
        sessionIssueText(strings, SessionIssue.storage),
        strings.storageError,
      );
      _expectDecorativeIllustration(tester, 'status-error.png');
      await _tapVisible(tester, _button(strings.retry));
      expect(session.retries, 1);
      expect(session.signOuts, 0);

      if (phase == SessionPhase.storageBlocked) {
        expect(find.text(strings.switchWorker), findsNothing);
        expect(_buttons(), findsOneWidget);
      } else {
        expect(_buttons(), findsNWidgets(2));
        await _tapVisible(tester, _button(strings.switchWorker));
        expect(session.signOuts, 1);
        expect(session.retries, 1);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final entry in [
    (SessionPhase.blocked, SessionIssue.unavailable),
    (SessionPhase.storageBlocked, SessionIssue.privateData),
  ]) {
    testWidgets('non-storage issue ${entry.$2} keeps the existing screen', (
      tester,
    ) async {
      final session = _Session(entry.$1, entry.$2);
      addTearDown(session.dispose);
      await _show(tester, SessionScreen(session: session));
      final strings = _strings(tester);

      expect(find.byType(WorkerStatusView), findsNothing);
      expect(find.text(sessionIssueText(strings, entry.$2)!), findsOneWidget);
      await _tapVisible(tester, _button(strings.retry));
      expect(session.retries, 1);
      expect(
        find.text(strings.switchWorker),
        entry.$1 == SessionPhase.blocked ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets(
    'expired session explains recovery and only dismisses to sign-in',
    (tester) async {
      final session = _Session(SessionPhase.expired, null);
      addTearDown(session.dispose);
      await _show(tester, SessionScreen(session: session));
      final strings = _strings(tester);

      expect(find.byType(WorkerStatusView), findsOneWidget);
      expect(find.byType(SessionFrame), findsNothing);
      expect(strings.sessionEndedBadge, 'Session ended');
      expect(find.text(strings.sessionEndedBadge), findsOneWidget);
      expect(find.text(strings.signInAgain), findsOneWidget);
      expect(find.text(strings.sessionEnded), findsOneWidget);
      expect(find.text(strings.sharedDeviceProtection), findsOneWidget);
      expect(find.text(strings.sessionIdleProtection(15)), findsOneWidget);
      _expectDecorativeIllustration(tester, 'session-recovery.png');
      expect(
        tester
            .widget<WorkerStatusView>(find.byType(WorkerStatusView))
            .illustration,
        'assets/brand/session-recovery.png',
      );
      expect(_buttons(), findsOneWidget);
      expect(find.text(strings.retry), findsNothing);
      expect(find.text(strings.switchWorker), findsNothing);
      final action = _button(strings.goToSignIn);
      expect(tester.widget(action), isA<FilledButton>());
      expect(
        find.descendant(of: action, matching: find.byIcon(Icons.arrow_back)),
        findsOneWidget,
      );
      _expectEnabled(tester, strings.goToSignIn, true);
      expect(session.dismissals, 0);
      await _tapVisible(tester, action);
      expect(session.dismissals, 1);
      expect(session.retries, 0);
      expect(session.signOuts, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final minutes in [1, 7]) {
    testWidgets('expired guidance uses the configured $minutes-minute limit', (
      tester,
    ) async {
      final session = _Session(
        SessionPhase.expired,
        null,
        idleLimit: Duration(minutes: minutes),
      );
      addTearDown(session.dispose);
      await _show(tester, SessionScreen(session: session));
      final strings = _strings(tester);
      final guidance = strings.sessionIdleProtection(minutes);

      expect(find.text(guidance), findsOneWidget);
      expect(
        guidance,
        'Jahez signs out after $minutes '
        '${minutes == 1 ? 'minute' : 'minutes'} of inactivity.',
      );
      expect(find.text(strings.sessionIdleProtection(15)), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final phase in [
    SessionPhase.starting,
    SessionPhase.signingIn,
    SessionPhase.checking,
    SessionPhase.signingOut,
  ]) {
    testWidgets('$phase shows the loading bar without the wordmark', (
      tester,
    ) async {
      final session = _Session(phase, null);
      addTearDown(session.dispose);
      await _show(tester, SessionScreen(session: session), settle: false);
      await tester.pump(const Duration(milliseconds: 100));
      final strings = _strings(tester);

      expect(find.text('JAHEZ'), findsNothing);
      expect(find.byType(WorkerStatusView), findsNothing);
      final bar = find.byKey(const ValueKey('session-loading-bar'));
      expect(bar, findsOneWidget);
      expect(tester.getSize(bar), const Size(150, 5));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.text(
          phase == SessionPhase.signingOut
              ? strings.signOut
              : strings.checkingSession,
        ),
        findsOneWidget,
      );
      expect(find.text(strings.sessionEndedBadge), findsNothing);
      expect(find.text(strings.signInAgain), findsNothing);
      expect(_buttons(), findsNothing);
      expect(session.dismissals, 0);
      expect(session.retries, 0);
      expect(session.signOuts, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ready order revalidates its id and rejects duplicate requests', (
    tester,
  ) async {
    final loader = _StatusLoader(DeliveryNoteStage.orderReady);
    final validation = Completer<DeliveryNoteStatus?>();
    final opening = Completer<bool>();
    addTearDown(() {
      if (!validation.isCompleted) validation.complete();
      if (!opening.isCompleted) opening.complete(false);
    });
    loader.onOpen = (_) => opening.future;
    await _show(tester, Scaffold(body: loader.review()));
    final strings = _strings(tester);
    final open = _button(strings.deliveryNoteOpenOrder);
    expect(find.text('PO-QA-01'), findsOneWidget);
    expect(loader.extracts, [false]);

    loader.onLoad = () => validation.future;
    await _reveal(tester, open);
    // Two taps before rebuilding must still submit only once.
    await tester.tap(open);
    await tester.tap(open);
    await tester.pump();
    expect(loader.extracts, [false, false]);
    expect(loader.opened, isEmpty);
    _expectEnabled(tester, strings.deliveryNoteOpenOrder, false);
    await _tapVisible(tester, open, settle: false);
    await tester.pump(const Duration(seconds: 6));
    expect(loader.extracts, [false, false]);

    loader.onLoad = null;
    validation.complete(loader.current);
    await tester.pump();
    await tester.pump();
    expect(loader.opened, ['order-qa-a']);
    _expectEnabled(tester, strings.deliveryNoteOpenOrder, false);
    await _tapVisible(tester, open, settle: false);
    await tester.pump(const Duration(seconds: 6));
    expect(loader.opened, ['order-qa-a']);
    expect(loader.extracts, [false, false]);

    opening.complete(true);
    await tester.pumpAndSettle();
    _expectEnabled(tester, strings.deliveryNoteOpenOrder, true);
    expect(find.text(strings.deliveryNoteOrderUnavailable), findsNothing);
    expect(loader.opened, ['order-qa-a']);
    expect(loader.extracts.every((extract) => !extract), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale ready order is not opened after returning to review', (
    tester,
  ) async {
    final loader = _StatusLoader(DeliveryNoteStage.orderReady);
    await _show(tester, Scaffold(body: loader.review()));
    final strings = _strings(tester);
    loader.current = _status(DeliveryNoteStage.waitingForReview);

    await _tapVisible(tester, _button(strings.deliveryNoteOpenOrder));

    expect(loader.opened, isEmpty);
    expect(find.text(strings.deliveryNoteUnderReview), findsOneWidget);
    expect(
      find.text(strings.deliveryNoteReference(_noteReference)),
      findsOneWidget,
    );
    expect(find.text(strings.deliveryNoteOpenOrder), findsNothing);
    expect(find.text('PO-QA-01'), findsNothing);
    expect(loader.extracts.every((extract) => !extract), isTrue);
  });

  testWidgets('mismatched ready id needs a new explicit open action', (
    tester,
  ) async {
    final loader = _StatusLoader(DeliveryNoteStage.orderReady);
    await _show(tester, Scaffold(body: loader.review()));
    final strings = _strings(tester);
    loader.current = _status(
      DeliveryNoteStage.orderReady,
      orderId: 'order-qa-b',
      orderNumber: 'PO-QA-02',
    );

    await _tapVisible(tester, _button(strings.deliveryNoteOpenOrder));
    expect(loader.opened, isEmpty);
    expect(find.text('PO-QA-02'), findsOneWidget);
    expect(find.text('PO-QA-01'), findsNothing);
    expect(find.text(strings.deliveryNoteOrderUnavailable), findsOneWidget);
    _expectEnabled(tester, strings.deliveryNoteOpenOrder, true);

    await _tapVisible(tester, _button(strings.deliveryNoteOpenOrder));
    expect(loader.opened, ['order-qa-b']);
    expect(find.text(strings.deliveryNoteOrderUnavailable), findsNothing);
  });

  testWidgets('unavailable order callback allows a later fresh attempt', (
    tester,
  ) async {
    final loader = _StatusLoader(DeliveryNoteStage.orderReady)
      ..onOpen = (_) async => false;
    await _show(tester, Scaffold(body: loader.review()));
    final strings = _strings(tester);

    await _tapVisible(tester, _button(strings.deliveryNoteOpenOrder));
    expect(find.text(strings.deliveryNoteOrderReady), findsOneWidget);
    expect(find.text('PO-QA-01'), findsOneWidget);
    expect(find.text(strings.deliveryNoteOrderUnavailable), findsOneWidget);
    expect(find.text(strings.deliveryNoteStartReceiving), findsNothing);
    expect(find.text(strings.deliveryNoteReadyToReceive), findsNothing);
    _expectEnabled(tester, strings.deliveryNoteOpenOrder, true);
    final callsBeforeRetry = loader.extracts.length;

    loader.onOpen = (_) async => true;
    await _tapVisible(tester, _button(strings.deliveryNoteOpenOrder));
    expect(loader.extracts.length, greaterThan(callsBeforeRetry));
    expect(loader.opened, ['order-qa-a', 'order-qa-a']);
    expect(find.text(strings.deliveryNoteOrderUnavailable), findsNothing);
  });

  testWidgets(
    'six-second polling changes waiting to ready and stops on disposal',
    (tester) async {
      final loader = _StatusLoader(DeliveryNoteStage.waitingForReview);
      await _show(tester, Scaffold(body: loader.review()));
      final strings = _strings(tester);
      expect(find.text(strings.deliveryNoteUnderReview), findsOneWidget);
      expect(
        find.text(strings.deliveryNoteReference(_noteReference)),
        findsOneWidget,
      );
      expect(loader.extracts, [false]);
      loader.current = _status(DeliveryNoteStage.orderReady);

      await tester.pump(const Duration(seconds: 5));
      expect(loader.extracts, [false]);
      expect(find.text(strings.deliveryNoteOpenOrder), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(loader.extracts, [false, false]);
      expect(find.text(strings.deliveryNoteOrderReady), findsOneWidget);
      expect(find.text('PO-QA-01'), findsOneWidget);
      expect(find.text(strings.deliveryNoteUnderReview), findsNothing);
      _expectEnabled(tester, strings.deliveryNoteOpenOrder, true);
      expect(loader.opened, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
      expect(loader.extracts, [false, false]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a pending poll disables opening and cannot overlap another poll',
    (tester) async {
      final loader = _StatusLoader(DeliveryNoteStage.orderReady);
      final refresh = Completer<DeliveryNoteStatus?>();
      addTearDown(() {
        if (!refresh.isCompleted) refresh.complete();
      });
      await _show(tester, Scaffold(body: loader.review()));
      final strings = _strings(tester);
      loader.onLoad = () => refresh.future;

      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      _expectEnabled(tester, strings.deliveryNoteOpenOrder, false);
      await _tapVisible(
        tester,
        _button(strings.deliveryNoteOpenOrder),
        settle: false,
      );
      await tester.pump(const Duration(seconds: 6));
      expect(loader.extracts, [false, false]);
      expect(loader.opened, isEmpty);
      expect(find.text('PO-QA-01'), findsOneWidget);

      loader.onLoad = null;
      refresh.complete(loader.current);
      await tester.pumpAndSettle();
      _expectEnabled(tester, strings.deliveryNoteOpenOrder, true);
      expect(tester.takeException(), isNull);
    },
  );

  for (final stage in [
    DeliveryNoteStage.orderReady,
    DeliveryNoteStage.waitingForReview,
  ]) {
    testWidgets('offline refresh retains $stage and Try again recovers', (
      tester,
    ) async {
      final loader = _StatusLoader(stage);
      await _show(tester, Scaffold(body: loader.review()));
      final strings = _strings(tester);
      final title = stage == DeliveryNoteStage.orderReady
          ? strings.deliveryNoteOrderReady
          : strings.deliveryNoteUnderReview;
      final reference = stage == DeliveryNoteStage.orderReady
          ? 'PO-QA-01'
          : strings.deliveryNoteReference(_noteReference);
      loader.connected = false;

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.text(reference), findsOneWidget);
      expect(find.text(strings.deliveryNoteStatusUnavailable), findsOneWidget);
      _expectEnabled(tester, strings.retry, true);
      final callsBeforeRetry = loader.extracts.length;

      await _tapVisible(tester, _button(strings.retry));
      expect(loader.extracts.length, callsBeforeRetry + 1);
      expect(find.text(title), findsOneWidget);
      expect(find.text(reference), findsOneWidget);
      expect(find.text(strings.deliveryNoteStatusUnavailable), findsOneWidget);

      loader.connected = true;
      await _tapVisible(tester, _button(strings.retry));
      expect(loader.extracts.length, callsBeforeRetry + 2);
      expect(find.text(title), findsOneWidget);
      expect(find.text(reference), findsOneWidget);
      expect(find.text(strings.deliveryNoteStatusUnavailable), findsNothing);
      expect(find.text(strings.retry), findsNothing);
      expect(loader.opened, isEmpty);
      expect(loader.extracts.every((extract) => !extract), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('waiting refreshes status and supports route back navigation', (
    tester,
  ) async {
    final loader = _StatusLoader(DeliveryNoteStage.waitingForReview);
    const backLabel = 'Back to test receiving';
    await _show(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) =>
                    Scaffold(body: loader.review(backLabel: backLabel)),
              ),
            ),
            child: const Text('Show test review'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Show test review'));
    await tester.pumpAndSettle();
    expect(find.byType(DeliveryNoteReview), findsOneWidget);
    final refresh = _button(_strings(tester).activityRefresh);
    final before = loader.extracts.length;
    await _tapVisible(tester, refresh);
    expect(loader.extracts.length, before + 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DeliveryNoteReview), findsNothing);
    expect(find.text('Show test review'), findsOneWidget);
    final callsAfterPop = loader.extracts.length;
    await tester.pump(const Duration(seconds: 6));
    expect(loader.extracts.length, callsAfterPop);
    expect(loader.opened, isEmpty);
    expect(loader.retakes, 0);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar', 'zh']) {
    for (final size in [const Size(402, 874), const Size(440, 956)]) {
      testWidgets(
        'expired action fits $size safe area before scrolling in $language',
        (tester) async {
          final session = _Session(SessionPhase.expired, null);
          addTearDown(session.dispose);
          const safeArea = EdgeInsets.only(top: 62, bottom: 34);
          await _show(
            tester,
            SessionScreen(session: session),
            locale: Locale(language),
            size: size,
            safeArea: safeArea,
          );
          final action = _button(_strings(tester).goToSignIn);

          // Do not reveal or scroll: the whole primary action must start in view.
          final scrollable = find.byType(Scrollable);
          expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
          _expectWithinViewport(tester, action, size, safeArea: safeArea);
          final actionRect = tester.getRect(action);
          expect(actionRect.intersect(tester.getRect(scrollable)), actionRect);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final layout in [
      (name: 'small large-text', size: const Size(320, 740), scale: 1.5),
      (name: 'phone', size: const Size(390, 844), scale: 1.0),
      (name: 'tablet', size: const Size(1024, 1366), scale: 1.0),
    ]) {
      for (final screen in _Screen.values) {
        testWidgets('${screen.name} fits ${layout.name} in $language', (
          tester,
        ) async {
          final session = _Session(
            screen == _Screen.expired
                ? SessionPhase.expired
                : SessionPhase.storageBlocked,
            screen == _Screen.expired ? null : SessionIssue.storage,
          );
          addTearDown(session.dispose);
          final loader = _StatusLoader(
            screen == _Screen.ready
                ? DeliveryNoteStage.orderReady
                : DeliveryNoteStage.waitingForReview,
          );
          await _show(
            tester,
            screen == _Screen.storage || screen == _Screen.expired
                ? SessionScreen(session: session)
                : Scaffold(body: loader.review()),
            locale: Locale(language),
            size: layout.size,
            textScale: layout.scale,
          );
          final strings = _strings(tester);
          final title = switch (screen) {
            _Screen.storage => strings.storageAccessTitle,
            _Screen.expired => strings.signInAgain,
            _Screen.ready => strings.deliveryNoteOrderReady,
            _Screen.waiting => strings.deliveryNoteUnderReview,
          };
          final action = switch (screen) {
            _Screen.storage => strings.retry,
            _Screen.expired => strings.goToSignIn,
            _Screen.ready => strings.deliveryNoteOpenOrder,
            _Screen.waiting => strings.activityRefresh,
          };
          final image = switch (screen) {
            _Screen.storage => 'status-error.png',
            _Screen.expired => 'session-recovery.png',
            _Screen.ready || _Screen.waiting => 'home-delivery-note.png',
          };
          final heading = find.text(title);
          await _reveal(tester, _illustration(image));
          _expectDecorativeIllustration(tester, image);
          await _reveal(tester, heading);
          final delivery = screen == _Screen.ready || screen == _Screen.waiting;
          expect(
            find.byType(delivery ? DeliveryNoteReview : WorkerStatusView),
            findsOneWidget,
          );
          expect(
            Directionality.of(tester.element(heading)),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(
            MediaQuery.textScalerOf(tester.element(heading)).scale(10),
            layout.scale * 10,
          );
          expect(tester.takeException(), isNull);

          if (screen == _Screen.expired) {
            expect(find.text(strings.sessionEndedBadge), findsOneWidget);
            expect(find.text(strings.sessionEnded), findsOneWidget);
            expect(find.text(strings.sharedDeviceProtection), findsOneWidget);
          }
          final reference = switch (screen) {
            _Screen.storage => strings.storageAccessMessage,
            _Screen.expired => strings.sessionIdleProtection(
              session.idleLimit.inMinutes,
            ),
            _Screen.ready => 'PO-QA-01',
            _Screen.waiting => strings.deliveryNoteReference(_noteReference),
          };
          if (screen == _Screen.waiting &&
              find.text(reference).evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              find.text(reference),
              -100,
              scrollable: find.byType(Scrollable).first,
            );
          }
          await _reveal(tester, find.text(reference));
          expect(find.text(reference), findsOneWidget);
          await _reveal(tester, _button(action));
          _expectEnabled(tester, action, true);
          _expectWithinViewport(tester, _button(action), layout.size);

          if (layout.name == 'tablet') {
            for (final finder in [
              heading,
              _illustration(image),
              _button(action),
            ]) {
              final rect = tester.getRect(finder);
              expect(rect.width, lessThanOrEqualTo(620));
              if (!delivery) {
                expect(rect.center.dx, closeTo(layout.size.width / 2, 1));
              }
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}

enum _Screen { storage, expired, ready, waiting }

const _noteReference = 'DN-QA-01';
const _backLabel = 'Back to test notes';

Future<void> _show(
  WidgetTester tester,
  Widget home, {
  Locale locale = const Locale('en'),
  Size size = const Size(390, 844),
  double textScale = 1,
  EdgeInsets safeArea = EdgeInsets.zero,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: workerTheme(locale),
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      supportedLocales: WorkerStrings.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: safeArea,
          viewPadding: safeArea,
        ),
        child: child!,
      ),
      home: home,
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(Scaffold).last));

Finder _buttons() =>
    find.byWidgetPredicate((widget) => widget is ButtonStyleButton);

Finder _button(String label) =>
    find.ancestor(of: find.text(label), matching: _buttons());

void _expectEnabled(WidgetTester tester, String label, bool enabled) {
  expect(_button(label), findsOneWidget);
  expect(
    tester.widget<ButtonStyleButton>(_button(label)).onPressed,
    enabled ? isNotNull : isNull,
  );
}

Finder _illustration(String filename) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is AssetImage &&
      (widget.image as AssetImage).assetName.endsWith('/$filename'),
);

void _expectDecorativeIllustration(WidgetTester tester, String filename) {
  final finder = _illustration(filename);
  expect(finder, findsOneWidget);
  final image = tester.widget<Image>(finder);
  final excludedByParent = find
      .ancestor(
        of: finder,
        matching: find.byWidgetPredicate(
          (widget) => widget is ExcludeSemantics && widget.excluding,
        ),
      )
      .evaluate()
      .isNotEmpty;
  expect(image.excludeFromSemantics || excludedByParent, isTrue);
  expect(image.semanticLabel, isNull);
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      100,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump();
}

Future<void> _tapVisible(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  await _reveal(tester, finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void _expectWithinViewport(
  WidgetTester tester,
  Finder finder,
  Size size, {
  EdgeInsets safeArea = EdgeInsets.zero,
}) {
  expect(finder, findsOneWidget);
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(safeArea.left));
  expect(rect.top, greaterThanOrEqualTo(safeArea.top));
  expect(rect.right, lessThanOrEqualTo(size.width - safeArea.right));
  expect(rect.bottom, lessThanOrEqualTo(size.height - safeArea.bottom));
  expect(finder.hitTestable(), findsOneWidget);
}

DeliveryNoteStatus _status(
  DeliveryNoteStage stage, {
  String orderId = 'order-qa-a',
  String orderNumber = 'PO-QA-01',
}) => DeliveryNoteStatus.fromJson(
  {
    'fileId': 'file-qa',
    'warehouseId': 'warehouse-qa',
    'status': stage.apiValue,
    'order': stage == DeliveryNoteStage.orderReady
        ? {'id': orderId, 'orderNo': orderNumber}
        : null,
  },
  fileId: 'file-qa',
  warehouseId: 'warehouse-qa',
);

class _StatusLoader {
  _StatusLoader(DeliveryNoteStage stage) : current = _status(stage);

  DeliveryNoteStatus current;
  bool connected = true;
  int retakes = 0;
  final extracts = <bool>[];
  final opened = <String>[];
  Future<DeliveryNoteStatus?> Function()? onLoad;
  Future<bool> Function(String)? onOpen;

  Future<DeliveryNoteStatus?> load({required bool extract}) async {
    extracts.add(extract);
    if (!connected) throw StateError('synthetic offline failure');
    return onLoad == null ? current : await onLoad!();
  }

  DeliveryNoteReview review({String backLabel = _backLabel}) =>
      DeliveryNoteReview(
        noteReference: _noteReference,
        backLabel: backLabel,
        loadStatus: load,
        onRetake: () => retakes++,
        onOpenOrder: (id) async {
          opened.add(id);
          return onOpen == null ? true : await onOpen!(id);
        },
      );
}

class _Session extends ChangeNotifier implements SessionController {
  _Session(
    this.phase,
    this.issue, {
    this.idleLimit = const Duration(minutes: 15),
  });

  @override
  final SessionPhase phase;
  @override
  final SessionIssue? issue;
  @override
  final Duration idleLimit;
  int retries = 0;
  int signOuts = 0;
  int dismissals = 0;

  @override
  Future<void> retry() async => retries++;

  @override
  Future<void> signOut() async => signOuts++;

  @override
  void dismissExpired() => dismissals++;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected session call: ${invocation.memberName}',
  );
}
