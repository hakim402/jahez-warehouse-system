import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/settings/settings_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/language_selector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Viewport checks need production metrics rather than the test Ahem font.
    for (final font in {
      'JahezRoboto': 'Roboto',
      'JahezCairo': 'Cairo',
    }.entries) {
      final loader = FontLoader(font.key);
      for (final weight in ['Regular', 'SemiBold', 'Bold']) {
        loader.addFont(
          rootBundle.load('assets/fonts/${font.value}-$weight.ttf'),
        );
      }
      await loader.load();
    }
  });

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language shows settings, native language rows and device help',
      (tester) async {
        final callbacks = await _show(tester, locale: Locale(language));
        final strings = _strings(tester);
        for (final label in [
          strings.settings,
          strings.language,
          strings.sharedDevice,
          strings.settingsAssignedWarehouse,
          _warehouse,
          strings.settingsAutomaticSignOut,
          strings.settingsIdleSignOut(15),
          strings.sharedDeviceHelp,
          strings.signOut,
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        expect(
          tester
              .getSemantics(find.text(strings.settings))
              .flagsCollection
              .isHeader,
          isTrue,
        );
        expect(
          Directionality.of(tester.element(find.byType(SettingsScreen))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        if (language == 'en') {
          expect(
            strings.settingsIdleSignOut(15),
            'After 15 minutes of inactivity.',
          );
        }
        _expectLanguageSelection(tester, language);
        final rows = [
          for (final name in _languages.values) tester.getRect(find.text(name)),
        ];
        expect(rows[0].bottom, lessThan(rows[1].top));
        expect(rows[1].bottom, lessThan(rows[2].top));
        final brand = _image('jahez-icon-brand.png');
        expect(brand, findsOneWidget);
        expect(tester.getSize(brand).width, lessThanOrEqualTo(64));
        expect(tester.getSize(brand).height, lessThanOrEqualTo(64));
        _expectDecorativeImage(tester, 'jahez-icon-brand.png');
        _expectDecorativeImage(tester, 'settings-warehouse.png');
        _expectDecorativeImage(tester, 'settings-protection.png');
        expect(_image('settings-sign-out.png'), findsNothing);
        expect(callbacks.counts, 0);
        expect(callbacks.signOuts, 0);
        expect(callbacks.locales, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    for (final size in [const Size(402, 874), const Size(440, 956)]) {
      testWidgets('$language settings fit shell safe areas at $size', (
        tester,
      ) async {
        await _show(tester, locale: Locale(language), size: size);
        final scroll = tester.state<ScrollableState>(_scrollable).position;
        expect(scroll.pixels, 0);
        expect(
          MediaQuery.paddingOf(tester.element(find.byType(Scaffold))),
          _safe,
        );
        expect(tester.getSize(find.byKey(_navigationSpace)).height, 100);
        final viewport = tester.getRect(_scrollable);
        expect(viewport.top, _safe.top);
        expect(viewport.bottom, size.height - 66 - _safe.bottom);
        _expectVisible(tester, find.text(_strings(tester).settings));
        _expectVisible(tester, find.byType(LanguageSelector));
        if (language != 'en') await _reveal(tester, _signOut(tester));
        _expectVisible(tester, _signOut(tester));
        if (language == 'en') expect(scroll.pixels, 0);
        expect(tester.takeException(), isNull);
      });
    }

    for (final scale in [1.5, 2.0]) {
      testWidgets('$language 320px at ${scale}x scrolls long warehouse and sheet', (
        tester,
      ) async {
        final warehouse = switch (language) {
          'ar' =>
            'المستودع التجريبي الرئيسي لاستلام وتجهيز البضائع في المنطقة الشمالية',
          'zh' => '用于北部地区货物接收和配送的合成测试仓库及大型货物存储中心',
          _ =>
            'Synthetic North regional receiving and distribution warehouse annex',
        };
        final callbacks = await _show(
          tester,
          locale: Locale(language),
          size: const Size(320, 740),
          textScale: scale,
          warehouse: warehouse,
          countDrafts: () async => 2,
        );
        final strings = _strings(tester);
        expect(
          MediaQuery.textScalerOf(
            tester.element(find.byType(SettingsScreen)),
          ).scale(10),
          scale * 10,
        );
        expect(
          tester.state<ScrollableState>(_scrollable).position.maxScrollExtent,
          greaterThan(0),
        );
        for (final finder in [
          for (final name in _languages.values) find.text(name),
          find.text(warehouse),
          find.text(strings.settingsIdleSignOut(15)),
          find.text(strings.sharedDeviceHelp),
          _signOut(tester),
        ]) {
          await _expectReachable(tester, finder);
          expect(tester.takeException(), isNull);
        }
        final warehouseText = tester.widget<Text>(find.text(warehouse));
        expect(warehouseText.maxLines, isNull);
        expect(warehouseText.overflow, isNot(TextOverflow.ellipsis));
        await _openSheet(tester);
        for (final finder in [
          _inSheet(find.text(strings.signOutTitle)),
          _inSheet(find.text(strings.signOutMessage)),
          _inSheet(find.text(strings.settingsDraftsDeleted(2))),
          _sheetButton(strings.signOut),
          _sheetButton(strings.cancel),
        ]) {
          await _reveal(tester, finder);
          _expectVisible(tester, finder, viewport: _sheetScrollable);
          expect(tester.takeException(), isNull);
        }
        await tester.tap(_sheetButton(strings.cancel));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(callbacks.signOuts, 0);
      });
    }

    testWidgets('$language 820px tablet keeps settings centered and bounded', (
      tester,
    ) async {
      await _show(
        tester,
        locale: Locale(language),
        size: const Size(820, 1180),
      );
      final viewport = tester.getRect(_scrollable);
      expect(viewport.width, 620);
      expect(viewport.center.dx, 410);
      for (final finder in [
        find.byType(LanguageSelector),
        find.text(_warehouse),
        _signOut(tester),
      ]) {
        _expectVisible(tester, finder);
      }
      expect(tester.state<ScrollableState>(_scrollable).position.pixels, 0);
      await _openSheet(tester);
      expect(tester.getSize(_sheetScrollable).width, lessThanOrEqualTo(560));
      expect(tester.getRect(_sheetScrollable).center.dx, 410);
      expect(tester.takeException(), isNull);
    });

    for (final drafts in [0, 2, null]) {
      testWidgets(
        '$language sheet for drafts=$drafts signs out only on confirm',
        (tester) async {
          final callbacks = await _show(
            tester,
            locale: Locale(language),
            countDrafts: () async {
              if (drafts == null) {
                throw StateError('Synthetic unreadable drafts');
              }
              return drafts;
            },
          );
          final strings = _strings(tester);
          await _openSheet(tester);
          expect(callbacks.counts, 1);
          expect(callbacks.signOuts, 0);
          _expectSheet(tester, strings, drafts: drafts);
          if (language == 'en' && drafts == 2) {
            expect(
              strings.settingsDraftsDeleted(2),
              '2 drafts will be deleted',
            );
          }
          await _tap(tester, _sheetButton(strings.signOut));
          expect(callbacks.signOuts, 1);
          expect(callbacks.counts, 1);
          expect(find.byType(BottomSheet), findsNothing);
          await tester.pump(const Duration(seconds: 4));
          expect(callbacks.signOuts, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final minutes in [1, 7, 37]) {
    testWidgets('uses the supplied warehouse and $minutes-minute idle limit', (
      tester,
    ) async {
      const warehouse = 'Synthetic East depot';
      await _show(
        tester,
        warehouse: warehouse,
        idleLimit: Duration(minutes: minutes),
      );
      final strings = _strings(tester);
      expect(find.text(warehouse), findsOneWidget);
      expect(find.text(_warehouse), findsNothing);
      expect(find.text(strings.settingsIdleSignOut(minutes)), findsOneWidget);
      expect(find.text(strings.settingsIdleSignOut(15)), findsNothing);
      expect(
        strings.settingsIdleSignOut(minutes),
        'After $minutes ${minutes == 1 ? 'minute' : 'minutes'} of inactivity.',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('native language rows update locale and selected semantics', (
    tester,
  ) async {
    final callbacks = await _show(tester);
    for (final language in ['ar', 'zh', 'en']) {
      await _tap(tester, find.text(_languages[language]!));
      expect(callbacks.locales.last, Locale(language));
      expect(_strings(tester).localeName, language);
      expect(find.text(_strings(tester).settings), findsOneWidget);
      _expectLanguageSelection(tester, language);
      expect(
        Directionality.of(tester.element(find.byType(SettingsScreen))),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
    }
    expect(callbacks.locales, [
      const Locale('ar'),
      const Locale('zh'),
      const Locale('en'),
    ]);
    expect(callbacks.counts, 0);
    expect(callbacks.signOuts, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'segmented language selector stays horizontal with native names',
    (tester) async {
      var locale = const Locale('en');
      final selections = <Locale>[];
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => MaterialApp(
            theme: workerTheme(locale),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: LanguageSelector.segmented(
                    locale: locale,
                    onChanged: (value) {
                      selections.add(value);
                      setState(() => locale = value);
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextButton), findsNWidgets(3));
      expect(find.byType(OutlinedButton), findsNothing);
      final buttons = find.byType(TextButton);
      expect(
        tester.getRect(buttons.at(0)).top,
        tester.getRect(buttons.at(1)).top,
      );
      expect(
        tester.getRect(buttons.at(1)).top,
        tester.getRect(buttons.at(2)).top,
      );
      for (final entry in _languages.entries) {
        await tester.tap(find.text(entry.value));
        await tester.pumpAndSettle();
        expect(selections.last, Locale(entry.key));
        _expectLanguageSelection(tester, entry.key);
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final dismissal in ['cancel', 'barrier', 'back', 'drag']) {
    testWidgets(
      '$dismissal dismisses without signing out and recounts on reopen',
      (tester) async {
        var drafts = 2;
        final callbacks = await _show(tester, countDrafts: () async => drafts);
        final strings = _strings(tester);
        await _openSheet(tester);
        switch (dismissal) {
          case 'cancel':
            await _tap(tester, _sheetButton(strings.cancel));
          case 'barrier':
            await tester.tapAt(const Offset(10, 70));
          case 'back':
            await tester.binding.handlePopRoute();
          case 'drag':
            final sheet = tester.getRect(find.byType(BottomSheet));
            await tester.dragFrom(
              Offset(sheet.center.dx, sheet.top + 16),
              const Offset(0, 700),
            );
        }
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(callbacks.signOuts, 0);
        expect(callbacks.counts, 1);
        drafts = 0;
        await _openSheet(tester);
        expect(callbacks.counts, 2);
        _expectSheet(tester, strings, drafts: 0);
        await _tap(tester, _sheetButton(strings.signOut));
        expect(callbacks.signOuts, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('waits for the draft count without signing out', (tester) async {
    final pending = Completer<int>();
    final callbacks = await _show(tester, countDrafts: () => pending.future);
    await _tap(tester, _signOut(tester), settle: false);
    await tester.pump(const Duration(seconds: 1));
    expect(callbacks.counts, 1);
    expect(callbacks.signOuts, 0);
    expect(find.byType(BottomSheet), findsNothing);
    pending.complete(37);
    await tester.pumpAndSettle();
    _expectSheet(tester, _strings(tester), drafts: 37);
    expect(callbacks.signOuts, 0);
    await _tap(tester, _sheetButton(_strings(tester).cancel));
    expect(callbacks.signOuts, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('synchronous count failure uses unknown warning and can cancel', (
    tester,
  ) async {
    final callbacks = await _show(
      tester,
      countDrafts: () =>
          throw StateError('Synthetic synchronous count failure'),
    );
    await _openSheet(tester);
    _expectSheet(tester, _strings(tester), drafts: null);
    await _tap(tester, _sheetButton(_strings(tester).cancel));
    expect(callbacks.counts, 1);
    expect(callbacks.signOuts, 0);
    expect(tester.takeException(), isNull);
  });

  for (final lateError in [false, true]) {
    testWidgets(
      'count times out at three seconds; late error=$lateError is ignored',
      (tester) async {
        final pending = Completer<int>();
        final callbacks = await _show(
          tester,
          countDrafts: () => pending.future,
        );
        await _tap(tester, _signOut(tester), settle: false);
        await tester.pump(const Duration(milliseconds: 2999));
        expect(find.byType(BottomSheet), findsNothing);
        expect(callbacks.signOuts, 0);
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pumpAndSettle();
        final strings = _strings(tester);
        _expectSheet(tester, strings, drafts: null);
        if (lateError) {
          pending.completeError(StateError('Synthetic late count failure'));
        } else {
          pending.complete(2);
        }
        await tester.pumpAndSettle();
        _expectSheet(tester, strings, drafts: null);
        expect(callbacks.signOuts, 0);
        await _tap(tester, _sheetButton(strings.signOut));
        expect(callbacks.counts, 1);
        expect(callbacks.signOuts, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final completion in ['success', 'error', 'timeout']) {
    testWidgets('unmount during count ignores $completion', (tester) async {
      final pending = Completer<int>();
      final callbacks = await _show(tester, countDrafts: () => pending.future);
      await _tap(tester, _signOut(tester), settle: false);
      expect(callbacks.counts, 1);
      await tester.pumpWidget(const SizedBox());
      switch (completion) {
        case 'success':
          pending.complete(2);
        case 'error':
          pending.completeError(StateError('Synthetic disposed count failure'));
        case 'timeout':
          await tester.pump(const Duration(seconds: 3));
          pending.complete(2);
      }
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(callbacks.signOuts, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('confirm after the settings screen unmounts never signs out', (
    tester,
  ) async {
    final callbacks = await _show(tester);
    final strings = _strings(tester);
    await _openSheet(tester);
    callbacks.screenVisible.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
    await _tap(tester, _sheetButton(strings.signOut));
    expect(find.byType(BottomSheet), findsNothing);
    expect(callbacks.signOuts, 0);
    expect(tester.takeException(), isNull);
  });
}

const _warehouse = 'Test warehouse';
const _safe = EdgeInsets.only(top: 62, bottom: 34);
const _navigationSpace = ValueKey('synthetic-shell-navigation-space');
const _settingsList = ValueKey('synthetic-shell-settings-list');
const _languages = {'en': 'English', 'ar': 'العربية', 'zh': '简体中文'};

Finder get _scrollable => find.descendant(
  of: find.byKey(_settingsList),
  matching: find.byType(Scrollable),
);
Finder get _sheetScrollable => _inSheet(find.byType(Scrollable));
WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(SettingsScreen)));
Finder _inSheet(Finder matching) =>
    find.descendant(of: find.byType(BottomSheet), matching: matching);
Finder _button(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
);
Finder _signOut(WidgetTester tester) => find.descendant(
  of: find.byType(SettingsScreen),
  matching: _button(_strings(tester).signOut),
);
Finder _sheetButton(String label) => _inSheet(_button(label));
Finder _image(String name) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is AssetImage &&
      (widget.image as AssetImage).assetName == 'assets/brand/$name',
);

Future<_Callbacks> _show(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Size size = const Size(440, 956),
  double textScale = 1,
  String warehouse = _warehouse,
  Duration idleLimit = const Duration(minutes: 15),
  Future<int> Function()? countDrafts,
}) async {
  final callbacks = _Callbacks();
  addTearDown(callbacks.screenVisible.dispose);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 62, bottom: 34);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pumpWidget(
    StatefulBuilder(
      builder: (context, setState) => MaterialApp(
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
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: ListView(
                  key: _settingsList,
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: callbacks.screenVisible,
                      builder: (context, visible, _) => visible
                          ? SettingsScreen(
                              warehouseName: warehouse,
                              idleLimit: idleLimit,
                              locale: locale,
                              onLocaleChanged: (value) {
                                callbacks.locales.add(value);
                                setState(() => locale = value);
                              },
                              onSignOut: () => callbacks.signOuts++,
                              countDrafts: () {
                                callbacks.counts++;
                                return countDrafts?.call() ?? Future.value(0);
                              },
                            )
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: const SafeArea(
            key: _navigationSpace,
            top: false,
            minimum: EdgeInsets.only(bottom: 8),
            child: SizedBox(height: 66),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return callbacks;
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _tap(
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

Future<void> _openSheet(WidgetTester tester) => _tap(tester, _signOut(tester));

void _expectVisible(WidgetTester tester, Finder finder, {Finder? viewport}) {
  final rect = tester.getRect(finder);
  final bounds = tester.getRect(viewport ?? _scrollable);
  expect(rect.left, greaterThanOrEqualTo(bounds.left - 0.01));
  expect(rect.right, lessThanOrEqualTo(bounds.right + 0.01));
  expect(rect.top, greaterThanOrEqualTo(bounds.top - 0.01));
  expect(rect.bottom, lessThanOrEqualTo(bounds.bottom + 0.01));
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> _expectReachable(WidgetTester tester, Finder finder) async {
  await _reveal(tester, finder);
  final bounds = tester.getRect(_scrollable);
  final rect = tester.getRect(finder);
  if (rect.height <= bounds.height) {
    _expectVisible(tester, finder);
    return;
  }
  expect(rect.left, greaterThanOrEqualTo(bounds.left));
  expect(rect.right, lessThanOrEqualTo(bounds.right));
  expect(rect.top, closeTo(bounds.top, 0.01));
  await Scrollable.ensureVisible(tester.element(finder), alignment: 1);
  await tester.pumpAndSettle();
  expect(tester.getRect(finder).bottom, closeTo(bounds.bottom, 0.01));
}

void _expectLanguageSelection(WidgetTester tester, String selected) {
  for (final entry in _languages.entries) {
    expect(find.text(entry.value), findsOneWidget);
    final semantics = find.ancestor(
      of: find.text(entry.value),
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.selected != null,
      ),
    );
    final node = tester.getSemantics(semantics);
    expect(find.bySemanticsLabel(entry.value), findsOneWidget);
    expect(
      node.flagsCollection.isSelected,
      entry.key == selected ? Tristate.isTrue : Tristate.isFalse,
    );
  }
}

void _expectDecorativeImage(WidgetTester tester, String name) {
  final finder = _image(name);
  expect(finder, findsOneWidget);
  final image = tester.widget<Image>(finder);
  expect(image.excludeFromSemantics, isTrue);
  expect(image.semanticLabel, isNull);
}

Finder get _peachPanels => _inSheet(
  find.byWidgetPredicate((widget) {
    final Color? color;
    if (widget is DecoratedBox && widget.decoration is BoxDecoration) {
      color = (widget.decoration as BoxDecoration).color;
    } else if (widget is Material) {
      color = widget.color;
    } else {
      return false;
    }
    return color != null &&
        color.r > 0.9 &&
        color.r > color.g &&
        color.g > color.b;
  }),
);

void _expectSheet(
  WidgetTester tester,
  WorkerStrings strings, {
  required int? drafts,
}) {
  expect(find.byType(BottomSheet), findsOneWidget);
  expect(_inSheet(find.text(strings.signOutTitle)), findsOneWidget);
  expect(_inSheet(find.text(strings.signOutMessage)), findsOneWidget);
  _expectDecorativeImage(tester, 'settings-sign-out.png');
  expect(_sheetButton(strings.signOut), findsOneWidget);
  expect(_sheetButton(strings.cancel), findsOneWidget);
  if (drafts == 0) {
    expect(_inSheet(find.text(strings.settingsDraftsDeleted(0))), findsNothing);
    expect(_inSheet(find.text(strings.settingsDraftsOnDevice)), findsNothing);
    expect(_inSheet(find.text(strings.discardDraftsUnknown)), findsNothing);
    expect(_peachPanels, findsNothing);
  } else {
    final warning = drafts == null
        ? strings.discardDraftsUnknown
        : strings.settingsDraftsDeleted(drafts);
    expect(_inSheet(find.text(warning)), findsOneWidget);
    expect(
      find.descendant(of: _peachPanels, matching: find.text(warning)),
      findsOneWidget,
    );
    if (drafts != null) {
      expect(
        _inSheet(find.text(strings.settingsDraftsOnDevice)),
        findsOneWidget,
      );
      expect(_inSheet(find.text(strings.discardDraftsUnknown)), findsNothing);
    }
  }
}

class _Callbacks {
  final screenVisible = ValueNotifier(true);
  var counts = 0;
  var signOuts = 0;
  final locales = <Locale>[];
}
