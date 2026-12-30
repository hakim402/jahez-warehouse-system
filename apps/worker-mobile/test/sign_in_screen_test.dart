import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/app/session/sign_in_screen.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/language_selector.dart';

void main() {
  for (final copy in [
    ('en', 'Welcome back', 'Sign in to your Warehouse Worker account.'),
    ('ar', 'مرحبًا بعودتك', 'سجّل الدخول إلى حسابك كعامل مستودع.'),
    ('zh', '欢迎回来', '请登录您的仓库员工账户。'),
  ]) {
    final language = copy.$1;
    testWidgets(
      '$language shows localized copy, compact brand and field semantics',
      (tester) async {
        await _show(tester, locale: Locale(language));
        final strings = _strings(tester);

        expect(find.text(copy.$2), findsOneWidget);
        expect(find.text(copy.$3), findsOneWidget);
        expect(
          tester.getSemantics(find.text(copy.$2)).flagsCollection.isHeader,
          isTrue,
        );
        expect(find.text(strings.warehouse), findsNothing);
        expect(find.byIcon(Icons.warehouse_outlined), findsNothing);
        // Only the original, compact logo remains; no carton/warehouse hero.
        expect(find.byType(Image), findsOneWidget);
        final logo = tester.widget<Image>(find.byType(Image));
        expect(
          (logo.image as AssetImage).assetName,
          'assets/brand/jahez-icon-brand.png',
        );
        expect(tester.getSize(find.byType(Image)).width, lessThanOrEqualTo(64));
        expect(
          tester.getSize(find.byType(Image)).height,
          lessThanOrEqualTo(64),
        );
        expect(find.bySemanticsLabel(strings.appName), findsOneWidget);
        expect(find.byType(LanguageSelector), findsOneWidget);
        expect(find.byType(TextButton), findsNWidgets(3));
        expect(find.byIcon(Icons.person_outline), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);

        for (final entry in [
          (0, strings.signInIdentifier),
          (1, strings.password),
        ]) {
          final node = tester.getSemantics(find.byType(TextField).at(entry.$1));
          expect(node.getSemanticsData().label, contains(entry.$2));
          expect(node.flagsCollection.isTextField, isTrue);
        }
        expect(
          Directionality.of(tester.element(_phone)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(_editable(tester, 0).textDirection, TextDirection.ltr);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$language validation and session error are localized and announced',
      (tester) async {
        final session = await _show(tester, locale: Locale(language));
        final strings = _strings(tester);
        await _tap(tester, _submit);
        expect(find.text(strings.signInIdentifierRequired), findsOneWidget);
        expect(find.text(strings.passwordRequired), findsOneWidget);
        expect(session.calls, isEmpty);

        session.issue = SessionIssue.credentials;
        session.notifyListeners();
        await tester.pumpAndSettle();
        final error = find.text(strings.invalidCredentials);
        await _reveal(tester, error);
        expect(error, findsOneWidget);
        expect(tester.getSemantics(error).flagsCollection.isLiveRegion, isTrue);
        expect(
          tester.widget<Text>(error).style?.color,
          Theme.of(tester.element(error)).colorScheme.error,
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final size in [const Size(402, 874), const Size(440, 956)]) {
      testWidgets('$language CTA fits $size safe area before any scroll', (
        tester,
      ) async {
        await _show(
          tester,
          locale: Locale(language),
          size: size,
          safeArea: _safe,
        );
        final scroll = tester.state<ScrollableState>(_scrollable).position;
        expect(scroll.pixels, 0);
        // Verify real MediaQuery padding, not only the assertion's viewport.
        expect(
          MediaQuery.of(tester.element(find.byType(Scaffold))).padding,
          _safe,
        );
        _expectVisible(tester, _submit, size, safeArea: _safe);
        _expectVisible(
          tester,
          find.byType(LanguageSelector),
          size,
          safeArea: _safe,
        );
        if (size.height == 956 || scroll.maxScrollExtent == 0) {
          _expectVisible(
            tester,
            find.text(_strings(tester).sharedDeviceHelp),
            size,
            safeArea: _safe,
          );
        }
        expect(scroll.pixels, 0);
        expect(tester.takeException(), isNull);
      });
    }

    for (final scale in [1.5, 2.0]) {
      testWidgets('$language 320x568 at ${scale}x scrolls above the keyboard', (
        tester,
      ) async {
        const size = Size(320, 568);
        final session = await _show(
          tester,
          locale: Locale(language),
          size: size,
          safeArea: _safe,
          textScale: scale,
        );
        final strings = _strings(tester);
        expect(
          MediaQuery.textScalerOf(tester.element(_phone)).scale(10),
          scale * 10,
        );
        expect(
          tester.state<ScrollableState>(_scrollable).position.maxScrollExtent,
          greaterThan(0),
        );
        for (final finder in [_submit, find.text(strings.sharedDeviceHelp)]) {
          await _reveal(tester, finder);
          _expectVisible(tester, finder, size, safeArea: _safe);
        }

        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        tester.view.padding = const FakeViewPadding(top: 62);
        await tester.pumpAndSettle();
        expect(
          MediaQuery.viewInsetsOf(tester.element(find.byType(Scaffold))).bottom,
          240,
        );
        await _reveal(tester, _phone);
        await tester.enterText(_phone, '+971501234567');
        await tester.pumpAndSettle();
        _expectVisible(tester, _phone, size, safeArea: _safe, keyboard: 240);
        await _reveal(tester, _password);
        await tester.enterText(_password, 'test password');
        await tester.pumpAndSettle();
        _expectVisible(tester, _password, size, safeArea: _safe, keyboard: 240);
        await _reveal(tester, _submit);
        _expectVisible(tester, _submit, size, safeArea: _safe, keyboard: 240);
        await tester.tap(_submit);
        await tester.pumpAndSettle();
        expect(session.calls, [('+971501234567', 'test password')]);
        expect(_editable(tester, 1).controller.text, isEmpty);
        for (final finder in [
          find.text('English'),
          find.text(strings.sharedDeviceHelp),
        ]) {
          await _reveal(tester, finder);
          _expectVisible(tester, finder, size, safeArea: _safe, keyboard: 240);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('$language tablet keeps the form narrow and centered', (
      tester,
    ) async {
      const size = Size(1024, 1366);
      await _show(
        tester,
        locale: Locale(language),
        size: size,
        safeArea: _safe,
      );
      final form = tester.getRect(find.byType(Form));
      expect(form.width, lessThanOrEqualTo(480));
      expect(form.center.dx, closeTo(size.width / 2, 1));
      expect(form.top, greaterThanOrEqualTo(_safe.top));
      expect(form.bottom, lessThanOrEqualTo(size.height - _safe.bottom));
      for (final finder in [_phone, _password, _submit]) {
        final rect = tester.getRect(finder);
        expect(rect.width, lessThanOrEqualTo(480));
        expect(rect.center.dx, closeTo(size.width / 2, 1));
        _expectVisible(tester, finder, size, safeArea: _safe);
      }
      expect(tester.state<ScrollableState>(_scrollable).position.pixels, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('validation trims only the phone check, not the password', (
    tester,
  ) async {
    final session = await _show(tester);
    final strings = _strings(tester);
    await tester.enterText(_phone, '   ');
    await tester.enterText(_password, '   ');
    await _tap(tester, _submit);
    expect(find.text(strings.signInIdentifierRequired), findsOneWidget);
    expect(find.text(strings.passwordRequired), findsNothing);
    expect(_editable(tester, 1).controller.text, '   ');
    expect(session.calls, isEmpty);

    await tester.enterText(_phone, '  +971501234567  ');
    await tester.enterText(_password, '');
    await _tap(tester, _submit);
    expect(find.text(strings.signInIdentifierRequired), findsNothing);
    expect(find.text(strings.passwordRequired), findsOneWidget);
    expect(session.calls, isEmpty);

    await tester.enterText(_password, '   ');
    await _tap(tester, _submit);
    // SessionController, not the screen, owns normalizing the submitted phone.
    expect(session.calls, [('  +971501234567  ', '   ')]);
    expect(_editable(tester, 0).controller.text, '  +971501234567  ');
    expect(_editable(tester, 1).controller.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('visible validation follows locale without clearing input', (
    tester,
  ) async {
    final session = await _show(tester);
    expect(find.text(_strings(tester).signInIdentifierRequired), findsNothing);
    await tester.enterText(_phone, '+971501234567');
    await _tap(tester, _submit);
    final originalError = _strings(tester).passwordRequired;
    expect(find.text(originalError), findsOneWidget);

    for (final language in ['العربية', '简体中文']) {
      await _tap(tester, find.text(language));
      expect(find.text(_strings(tester).passwordRequired), findsOneWidget);
      expect(find.text(originalError), findsNothing);
      expect(_editable(tester, 0).controller.text, '+971501234567');
    }
    await tester.enterText(_password, 'test password');
    await tester.pumpAndSettle();
    expect(find.text(_strings(tester).passwordRequired), findsNothing);
    await _tap(tester, _submit);
    expect(session.calls, [('+971501234567', 'test password')]);
    expect(_editable(tester, 1).controller.text, isEmpty);
    expect(find.text(_strings(tester).passwordRequired), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'offers platform credential saving only after successful opt-in sign-in',
    (tester) async {
      final session = await _show(tester);
      await tester.enterText(_phone, 'worker@example.test');
      await tester.enterText(_password, 'fixture-password');
      final choice = find.byType(CheckboxListTile);
      expect(tester.widget<CheckboxListTile>(choice).value, isFalse);
      await _tap(tester, choice);
      expect(tester.widget<CheckboxListTile>(choice).value, isTrue);
      session.successfulSignIn = true;
      await _tap(tester, _submit);
      expect(session.calls, [('worker@example.test', 'fixture-password')]);
      expect(
        tester.testTextInput.log.any(
          (call) =>
              call.method == 'TextInput.finishAutofillContext' &&
              call.arguments == true,
        ),
        isTrue,
      );
      expect(_editable(tester, 1).controller.text, isEmpty);
    },
  );

  testWidgets('password visibility toggles without changing the value', (
    tester,
  ) async {
    await _show(tester);
    final strings = _strings(tester);
    await tester.enterText(_password, '  test password  ');
    expect(_editable(tester, 1).obscureText, isTrue);
    expect(_editable(tester, 1).autocorrect, isFalse);
    expect(_editable(tester, 1).enableSuggestions, isFalse);
    await _tap(tester, find.byTooltip(strings.showPassword));
    expect(_editable(tester, 1).obscureText, isFalse);
    expect(find.byTooltip(strings.hidePassword), findsOneWidget);
    expect(_editable(tester, 1).controller.text, '  test password  ');
    await _tap(tester, find.byTooltip(strings.hidePassword));
    expect(_editable(tester, 1).obscureText, isTrue);
    expect(_editable(tester, 1).controller.text, '  test password  ');
  });

  testWidgets(
    'phone next focuses password; done clears it before signIn awaits',
    (tester) async {
      final session = await _show(tester);
      final pending = Completer<void>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete();
      });
      session.onSignIn = () {
        expect(_editable(tester, 1).controller.text, isEmpty);
        return pending.future;
      };
      expect(_editable(tester, 0).keyboardType, TextInputType.emailAddress);
      expect(_editable(tester, 0).textInputAction, TextInputAction.next);
      expect(_editable(tester, 1).textInputAction, TextInputAction.done);
      await tester.enterText(_phone, '+971501234567');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(_editable(tester, 1).focusNode.hasFocus, isTrue);
      expect(session.calls, isEmpty);
      await tester.enterText(_password, '  exact password  ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.calls, [('+971501234567', '  exact password  ')]);
      expect(_editable(tester, 0).focusNode.hasFocus, isFalse);
      expect(_editable(tester, 1).focusNode.hasFocus, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending submit rejects duplicates, disables inputs but allows locale',
    (tester) async {
      final session = await _show(tester);
      final pending = Completer<void>();
      addTearDown(() {
        if (!pending.isCompleted) pending.complete();
      });
      session.onSignIn = () => pending.future;
      session.signInIssue = SessionIssue.credentials;
      await tester.enterText(_phone, '+971501234567');
      await tester.enterText(_password, 'test password');
      await _reveal(tester, _submit);
      // Both taps hit the old enabled button before the parent rebuilds.
      await tester.tap(_submit);
      await tester.tap(_submit);
      await tester.pump(const Duration(milliseconds: 100));
      expect(session.calls, [('+971501234567', 'test password')]);
      expect(find.text(_strings(tester).passwordRequired), findsNothing);
      expect(_editable(tester, 1).controller.text, isEmpty);
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.enabled, isFalse);
      }
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNull,
      );
      expect(tester.widget<FilledButton>(_submit).onPressed, isNull);
      for (final button in tester.widgetList<TextButton>(
        find.byType(TextButton),
      )) {
        expect(button.onPressed, isNotNull);
      }
      // Disabled TextField deliberately ignores its suffix's pointer events.
      await tester.tap(find.byType(IconButton), warnIfMissed: false);
      await tester.tap(_submit);
      await tester.pump(const Duration(seconds: 1));
      expect(_editable(tester, 1).obscureText, isTrue);
      expect(session.calls, hasLength(1));
      await _reveal(tester, find.text('العربية'));
      await tester.tap(find.text('العربية'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_strings(tester).localeName, 'ar');
      expect(_editable(tester, 0).controller.text, '+971501234567');
      expect(
        tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .semanticsLabel,
        _strings(tester).checkingSession,
      );
      expect(session.calls, hasLength(1));

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(_strings(tester).invalidCredentials), findsOneWidget);
      expect(tester.widget<FilledButton>(_submit).onPressed, isNotNull);
      expect(
        tester.widget<IconButton>(find.byType(IconButton)).onPressed,
        isNotNull,
      );
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.enabled, isTrue);
      }
      expect(_editable(tester, 1).controller.text, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching all locales preserves typed fields and password visibility',
    (tester) async {
      await _show(tester);
      await tester.enterText(_phone, '+971 501234567');
      await tester.enterText(_password, '  private test  ');
      await _tap(tester, find.byTooltip(_strings(tester).showPassword));
      for (final option in [
        ('العربية', 'ar'),
        ('简体中文', 'zh'),
        ('English', 'en'),
      ]) {
        await _tap(tester, find.text(option.$1));
        expect(_strings(tester).localeName, option.$2);
        expect(find.text(_strings(tester).signInWelcome), findsOneWidget);
        expect(_editable(tester, 0).controller.text, '+971 501234567');
        expect(_editable(tester, 0).textDirection, TextDirection.ltr);
        expect(_editable(tester, 1).controller.text, '  private test  ');
        expect(_editable(tester, 1).obscureText, isFalse);
        final selection = find.ancestor(
          of: find.text(option.$1),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected != null,
          ),
        );
        expect(
          tester.getSemantics(selection).flagsCollection.isSelected,
          Tristate.isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets('entrance reducedMotion=$reduced runs once and never replays', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      final session = await _show(
        tester,
        reducedMotion: reduced,
        settle: false,
      );
      final fade = find
          .ancestor(
            of: find.byType(Form),
            matching: find.byType(FadeTransition),
          )
          .first;
      final slide = find
          .ancestor(
            of: find.byType(Form),
            matching: find.byType(SlideTransition),
          )
          .first;
      double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
      Offset offset() => tester.widget<SlideTransition>(slide).position.value;
      expect(opacity(), reduced ? 1 : 0);
      expect(offset(), reduced ? Offset.zero : const Offset(0, 0.018));
      await tester.pump(const Duration(milliseconds: 210));
      if (!reduced) {
        expect(opacity(), inExclusiveRange(0, 1));
        expect(offset().dy, inExclusiveRange(0, 0.018));
      } else {
        expect(opacity(), 1);
        expect(offset(), Offset.zero);
      }
      await tester.pump(const Duration(milliseconds: 210));
      expect(opacity(), 1);
      expect(offset(), Offset.zero);
      session.notifyListeners();
      await tester.pump();
      expect(opacity(), 1);
      expect(offset(), Offset.zero);
      await tester.tap(find.text('العربية'));
      await tester.pump();
      expect(_strings(tester).localeName, 'ar');
      expect(opacity(), 1);
      expect(offset(), Offset.zero);
      await tester.pump(const Duration(milliseconds: 100));
      expect(opacity(), 1);
      expect(tester.takeException(), isNull);
    });
  }
}

const _safe = EdgeInsets.only(top: 62, bottom: 34);
Finder get _phone => find.byType(TextFormField).at(0);
Finder get _password => find.byType(TextFormField).at(1);
Finder get _submit => find.byType(FilledButton);
Finder get _scrollable => find.byType(Scrollable).first;
EditableText _editable(WidgetTester tester, int index) =>
    tester.widget<EditableText>(find.byType(EditableText).at(index));
WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(SignInScreen)));

Future<_Session> _show(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Size size = const Size(440, 956),
  EdgeInsets safeArea = EdgeInsets.zero,
  double textScale = 1,
  bool reducedMotion = false,
  bool settle = true,
}) async {
  final session = _Session();
  addTearDown(session.dispose);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
    top: safeArea.top,
    bottom: safeArea.bottom,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: safeArea.top,
    bottom: safeArea.bottom,
  );
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pumpWidget(
    StatefulBuilder(
      builder: (context, setState) => MaterialApp(
        locale: locale,
        theme: workerTheme(locale),
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reducedMotion,
          ),
          child: child!,
        ),
        home: ListenableBuilder(
          listenable: session,
          builder: (context, _) => SignInScreen(
            session: session,
            locale: locale,
            onLocaleChanged: (value) => setState(() => locale = value),
          ),
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return session;
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _reveal(tester, finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _expectVisible(
  WidgetTester tester,
  Finder finder,
  Size size, {
  EdgeInsets safeArea = EdgeInsets.zero,
  double keyboard = 0,
}) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(size.width));
  expect(rect.top, greaterThanOrEqualTo(safeArea.top));
  expect(
    rect.bottom,
    lessThanOrEqualTo(
      size.height - (keyboard > safeArea.bottom ? keyboard : safeArea.bottom),
    ),
  );
  expect(rect.intersect(tester.getRect(_scrollable)), rect);
  expect(finder.hitTestable(), findsOneWidget);
}

class _Session extends ChangeNotifier implements SessionController {
  @override
  SessionPhase phase = SessionPhase.signedOut;
  @override
  SessionIssue? issue;
  SessionIssue? signInIssue;
  bool successfulSignIn = false;
  final calls = <(String, String)>[];
  Future<void> Function()? onSignIn;

  @override
  Future<void> signIn(
    String phone,
    String password, {
    VoidCallback? onAuthenticated,
  }) async {
    // Deliberately no fake guard: duplicate calls must be stopped by the screen.
    calls.add((phone, password));
    phase = SessionPhase.signingIn;
    issue = null;
    notifyListeners();
    await onSignIn?.call();
    if (successfulSignIn) onAuthenticated?.call();
    phase = SessionPhase.signedOut;
    issue = signInIssue;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Unexpected session call: ${invocation.memberName}',
  );
}
