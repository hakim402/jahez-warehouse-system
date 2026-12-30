import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/dispatch.dart';
import 'package:worker_mobile/api/stock_age.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/dispatch/dispatch_repository.dart';
import 'package:worker_mobile/features/stock/stock_age_card.dart';
import 'package:worker_mobile/features/stock/stock_balance_card.dart';
import 'package:worker_mobile/features/stock/stock_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/carton_quantity_dialog.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language renders localized stock, quantities and metadata', (
      tester,
    ) async {
      final rows = _defaultRows();
      await _show(
        tester,
        _StockRepository(rows: rows),
        locale: Locale(language),
      );
      final strings = _strings(tester);
      expect(find.text(strings.stock), findsNothing);
      expect(
        find.image(const AssetImage('assets/brand/jahez-icon-brand.png')),
        findsNothing,
      );
      expect(find.text(strings.homeOnline), findsNothing);
      expect(find.text(strings.stockTotalCartons), findsOneWidget);
      expect(find.text(strings.stockItemsLabel), findsOneWidget);
      expect(find.byTooltip(strings.stockSearchBy), findsOneWidget);
      expect(find.text(strings.dispatchAvailableStock), findsOneWidget);
      expect(find.text(strings.stockSearchCustomerHint), findsOneWidget);
      final search = tester.getTopLeft(find.byType(TextField)).dy;
      expect(
        tester.getBottomLeft(find.text(strings.stockTotalCartons)).dy,
        lessThan(search),
      );
      expect(
        search,
        lessThan(tester.getTopLeft(find.text(strings.stockBalancesView)).dy),
      );
      await _expectSelected(tester, strings.customerMark);
      _expectSummary(tester, cartons: 24, items: 3);
      expect(
        Directionality.of(tester.element(find.byType(TextField))),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      if (language == 'en') {
        for (final label in ['Total cartons', 'Stock items']) {
          expect(find.text(label), findsOneWidget);
        }
      }
      expect(find.text(strings.warehouse), findsNothing);
      expect(find.byIcon(Icons.warehouse_outlined), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(BottomNavigationBar), findsNothing);
      for (final row in rows) {
        await _reveal(tester, _card(row));
        for (final label in [
          row.nameFor(language)!,
          row.customerLabel!,
          row.supplierAndBrand!,
          strings.cbmValue(_number(tester, row.cbm!)),
          _number(tester, row.cartons),
          strings.stockCartonUnit(row.cartons),
        ]) {
          expect(_inCard(row, find.text(label)), findsOneWidget);
        }
        expect(
          _inCard(
            row,
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label ==
                      strings.dispatchCartons(row.cartons) &&
                  widget.excludeSemantics,
            ),
          ),
          findsOneWidget,
        );
      }
      // Six fractional places must survive; do not round CBM to two decimals.
      if (language == 'en') {
        await _reveal(tester, _card(rows.first));
        expect(_inCard(rows.first, find.text('0.123456 CBM')), findsOneWidget);
        expect(_inCard(rows.first, find.text('0.12 CBM')), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('$language product search uses the localized product name', (
      tester,
    ) async {
      final repository = _StockRepository();
      await _show(tester, repository, locale: Locale(language));
      await _choose(tester, _strings(tester).stockProduct);
      final name = repository.rows.first.nameFor(language)!;
      await _search(tester, '  ${name.toUpperCase()}  ');
      _expectRows(tester, [repository.rows.first]);
      _expectSummary(tester, cartons: 24, items: 3);
      if (language != 'en') {
        await _search(tester, repository.rows.first.nameFor('en')!);
        expect(find.text(_strings(tester).noMatchingStock), findsOneWidget);
        _expectSummary(tester, cartons: 24, items: 3);
      }
      expect(tester.takeException(), isNull);
    });

    for (final size in [const Size(402, 874), const Size(440, 956)]) {
      testWidgets(
        '$language main controls fit the fold and three rows remain reachable at $size',
        (tester) async {
          final repository = _StockRepository();
          await _show(tester, repository, locale: Locale(language), size: size);
          final position = tester.state<ScrollableState>(_scrollable).position;
          expect(position.pixels, 0);
          expect(
            MediaQuery.paddingOf(tester.element(find.byType(Scaffold))),
            _safe,
          );
          expect(tester.getSize(find.byKey(_navigationSpace)).height, 90);
          final viewport = tester.getRect(_scrollable);
          expect(viewport.top, greaterThanOrEqualTo(_safe.top));
          expect(viewport.bottom, lessThanOrEqualTo(size.height - 90));
          _expectFullyVisible(tester, find.byType(TextField));
          _expectFullyVisible(
            tester,
            find.text(_strings(tester).stockTotalCartons),
          );
          _expectFullyVisible(
            tester,
            find.text(_strings(tester).stockItemsLabel),
          );
          final third = find.text(repository.rows.last.nameFor(language)!);
          await _reveal(tester, third);
          _expectFullyVisible(tester, third);
          expect(position.pixels, greaterThanOrEqualTo(0));
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final scale in [1.5, 2.0]) {
      testWidgets(
        '$language 320px at ${scale}x scrolls long data and large counts',
        (tester) async {
          final rows = [
            for (var index = 0; index < 3; index++)
              _stock(
                id: 'long-$index',
                cartons: 2147483647,
                customerMark: 'TEST-LONG-MARK-$index-ABCDEFGHIJKLMN',
                supplier:
                    'Synthetic supplier with a deliberately long display name',
                brand: 'SYNTHETIC-LONG-BRAND',
                product: {
                  'nameEn':
                      'Synthetic reinforced packing boxes for fragile goods $index',
                  'nameAr':
                      'صناديق تعبئة تجريبية مقواة لحماية البضائع القابلة للكسر $index',
                  'nameCn': '用于仓库易碎货物保护的合成加固测试包装纸箱 $index',
                },
              ),
          ];
          await _show(
            tester,
            _StockRepository(rows: rows),
            locale: Locale(language),
            size: const Size(320, 740),
            textScale: scale,
          );
          _expectSummary(tester, cartons: 6442450941, items: 3);
          expect(
            MediaQuery.textScalerOf(
              tester.element(find.byType(TextField)),
            ).scale(10),
            scale * 10,
          );
          expect(
            tester.state<ScrollableState>(_scrollable).position.maxScrollExtent,
            greaterThan(0),
          );
          expect(tester.takeException(), isNull);
          for (final row in rows) {
            final title = find.text(row.nameFor(language)!);
            await _reveal(tester, title);
            _expectFullyVisible(tester, title);
            final quantity = _inCard(
              row,
              find.text(_number(tester, row.cartons)),
            );
            await _reveal(tester, quantity);
            _expectFullyVisible(tester, quantity);
            expect(tester.takeException(), isNull);
          }
          for (final label in _filterLabels(_strings(tester))) {
            await _choose(tester, label);
            await _expectSelected(tester, label);
          }
          await _search(tester, rows.last.nameFor(language)!);
          _expectSummary(tester, cartons: 6442450941, items: 3);
          final result = _inCard(
            rows.last,
            find.text(rows.last.nameFor(language)!),
          );
          await _reveal(tester, result);
          _expectFullyVisible(tester, result);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('$language tablet centers stock in a bounded column', (
      tester,
    ) async {
      final repository = _StockRepository();
      await _show(
        tester,
        repository,
        locale: Locale(language),
        size: const Size(1024, 1366),
      );
      final viewport = tester.getRect(_scrollable);
      expect(viewport.width, lessThanOrEqualTo(620));
      expect(viewport.center.dx, closeTo(512, 1));
      for (final finder in [
        find.byType(TextField),
        find.text(_strings(tester).stockTotalCartons),
        find.text(_strings(tester).stockItemsLabel),
        for (final row in repository.rows) _card(row),
      ]) {
        _expectFullyVisible(tester, finder);
        final rect = tester.getRect(finder);
        expect(rect.left, greaterThanOrEqualTo(viewport.left));
        expect(rect.right, lessThanOrEqualTo(viewport.right));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'filters trim and ignore case, exclude nonpositive rows and keep warehouse totals',
    (tester) async {
      final rows = _defaultRows();
      final repository = _StockRepository(
        rows: [
          ...rows,
          _stock(id: 'zero', cartons: 0),
          _stock(id: 'negative', cartons: -9),
        ],
      );
      await _show(tester, repository);
      final strings = _strings(tester);
      _expectRows(tester, rows);
      _expectSummary(tester, cartons: 24, items: 3);
      for (final query in [
        (strings.customerMark, '  tEsT-a  ', [rows[0]], 12),
        // Name is searchable even when the displayed customer label is its mark.
        (strings.customerMark, '  AMBER  ', [rows[0]], 12),
        (strings.stockSupplier, '  nOrTh  ', [rows[0], rows[1]], 19),
        (strings.stockBrand, '  aLpHa  ', [rows[0], rows[2]], 17),
        (strings.stockProduct, '  bOXeS  ', [rows[0]], 12),
      ]) {
        await _choose(tester, query.$1);
        await _search(tester, query.$2);
        _expectRows(tester, query.$3);
        _expectSummary(tester, cartons: 24, items: 3);
        expect(find.text(strings.noMatchingStock), findsNothing);
      }
      await _search(tester, '  missing-synthetic-stock  ');
      _expectRows(tester, []);
      _expectSummary(tester, cartons: 24, items: 3);
      expect(find.text(strings.noMatchingStock), findsOneWidget);
      expect(find.text(strings.serviceUnavailable), findsNothing);
      await _choose(tester, strings.stockClearFilters);
      _expectRows(tester, rows);
      _expectSummary(tester, cartons: 24, items: 3);
      expect(repository.calls, ['cache', 'refresh']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'single selected filter and search semantics survive filter changes',
    (tester) async {
      final repository = _StockRepository();
      await _show(tester, repository);
      final strings = _strings(tester);
      await _expectSelected(tester, strings.customerMark);
      final searchData = tester
          .getSemantics(find.byType(EditableText))
          .getSemanticsData();
      expect(searchData.flagsCollection.isTextField, isTrue);
      expect(
        '${searchData.label} ${searchData.hint}',
        contains(strings.stockSearchCustomerHint),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).textInputAction,
        TextInputAction.search,
      );
      await _search(tester, '  tEsT-a  ');
      _expectSummary(tester, cartons: 24, items: 3);
      for (final label in _filterLabels(strings)) {
        await _choose(tester, label);
        await _expectSelected(tester, label);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          '  tEsT-a  ',
        );
        // The query is field-specific, not a global match over every detail.
        _expectSummary(tester, cartons: 24, items: 3);
        // Tapping the selected chip cannot leave all filters unselected.
        await _choose(tester, label);
        await _expectSelected(tester, label);
      }
      _expectSummary(tester, cartons: 24, items: 3);
      await _choose(tester, strings.customerMark);
      _expectRows(tester, [repository.rows.first]);
      _expectSummary(tester, cartons: 24, items: 3);
      expect(repository.calls, ['cache', 'refresh']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing, null, blank and zero metadata preserve useful fallbacks',
    (tester) async {
      final rows = [
        WorkerStock.fromJson({'cartons': 1}),
        WorkerStock.fromJson({
          'cartons': 2,
          'customerMark': null,
          'customerName': null,
          'supplierName': null,
          'brand': null,
          'product': null,
          'cbm': null,
        }),
        _stock(
          id: 'zero-cbm',
          cartons: 9,
          customerMark: '   ',
          customerName: 'Synthetic fallback customer',
          supplier: 'Synthetic same label',
          brand: 'Synthetic same label',
          product: {'nameEn': '', 'nameAr': null, 'nameCn': '测试后备商品'},
          cbm: 0,
        ),
        _stock(
          id: 'brand-fallback',
          cartons: 4,
          customerMark: null,
          customerName: null,
          supplier: null,
          brand: 'SYNTHETIC-FALLBACK',
          product: {},
          cbm: null,
        ),
      ];
      await _show(
        tester,
        _StockRepository(rows: rows),
        size: const Size(1024, 1366),
      );
      final strings = _strings(tester);
      _expectSummary(tester, cartons: 16, items: 4);
      for (final row in rows.take(2)) {
        expect(_inCard(row, find.text(strings.stockItem)), findsOneWidget);
        expect(_inCard(row, find.textContaining('CBM')), findsNothing);
        expect(_inCard(row, find.text('null')), findsNothing);
      }
      expect(_inCard(rows[2], find.text('测试后备商品')), findsOneWidget);
      expect(
        _inCard(rows[2], find.text('Synthetic fallback customer')),
        findsOneWidget,
      );
      expect(
        _inCard(rows[2], find.text('Synthetic same label')),
        findsOneWidget,
      );
      expect(_inCard(rows[2], find.text('0 CBM')), findsOneWidget);
      expect(
        _inCard(rows[3], find.text('SYNTHETIC-FALLBACK')),
        findsNWidgets(2),
      );
      expect(_inCard(rows[3], find.textContaining('CBM')), findsNothing);
      await _choose(tester, strings.stockSupplier);
      await _search(tester, 'does-not-exist');
      _expectSummary(tester, cartons: 16, items: 4);
      expect(find.text(strings.noMatchingStock), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pending cache then first refresh never shows a false zero', (
    tester,
  ) async {
    final cache = Completer<List<WorkerStock>?>();
    final refresh = Completer<List<WorkerStock>>();
    final repository = _StockRepository()
      ..cacheGate = cache
      ..refreshGate = refresh;
    await _show(tester, repository, settle: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(repository.calls, ['cache']);
    _expectUnknown(tester);
    cache.complete(null);
    await tester.pump();
    expect(repository.calls, ['cache', 'refresh']);
    _expectUnknown(tester);
    refresh.complete([]);
    await tester.pumpAndSettle();
    _expectSummary(tester, cartons: 0, items: 0);
    expect(find.text(_strings(tester).workflowStockEmpty), findsOneWidget);
    expect(_progress, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cached rows appear before refresh and are replaced by fresh rows',
    (tester) async {
      final refresh = Completer<List<WorkerStock>>();
      final repository = _StockRepository()..refreshGate = refresh;
      await _show(tester, repository, settle: false);
      await tester.pump();
      expect(repository.calls, ['cache', 'refresh']);
      _expectRows(tester, repository.rows);
      _expectSummary(tester, cartons: 24, items: 3);
      final fresh = _stock(id: 'fresh-only', cartons: 43);
      refresh.complete([fresh]);
      await tester.pumpAndSettle();
      _expectRows(tester, [fresh]);
      _expectSummary(tester, cartons: 43, items: 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unreadable cache recovers through the fresh request', (
    tester,
  ) async {
    final repository = _StockRepository()..failCache = true;
    await _show(tester, repository);
    expect(repository.calls, ['cache', 'refresh']);
    _expectRows(tester, repository.rows);
    _expectSummary(tester, cartons: 24, items: 3);
    expect(find.text(_strings(tester).serviceUnavailable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initial failure shows no false zero and retry recovers', (
    tester,
  ) async {
    final repository = _StockRepository(hasCache: false)..failRefresh = true;
    await _show(tester, repository);
    final strings = _strings(tester);
    expect(find.text(strings.serviceUnavailable), findsOneWidget);
    expect(find.text(strings.cachedStock), findsNothing);
    expect(find.text(strings.noMatchingStock), findsNothing);
    expect(_summaryNumber(tester, 0), findsNothing);
    expect(find.byType(StockBalanceCard), findsNothing);
    expect(_progress, findsNothing);
    repository.failRefresh = false;
    await _reveal(tester, find.text(strings.retry));
    await tester.tap(find.text(strings.retry));
    await tester.pumpAndSettle();
    expect(repository.calls, ['cache', 'refresh', 'refresh']);
    _expectSummary(tester, cartons: 24, items: 3);
    expect(find.text(strings.serviceUnavailable), findsNothing);
    expect(find.text(strings.retry), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'cached failure keeps rows and pull refresh recovers with filter intact',
    (tester) async {
      final repository = _StockRepository()..failRefresh = true;
      await _show(tester, repository);
      final strings = _strings(tester);
      expect(find.text(strings.cachedStock), findsOneWidget);
      expect(find.text(strings.serviceUnavailable), findsNothing);
      // The offline notice can push the last card out of the sliver cache.
      await _reveal(tester, _card(repository.rows.last));
      _expectRows(tester, repository.rows);
      _expectSummary(tester, cartons: 24, items: 3);
      await _choose(tester, strings.stockSupplier);
      await _search(tester, '  NoRtH  ');
      _expectSummary(tester, cartons: 24, items: 3);
      final fresh = _stock(id: 'recovered', cartons: 37);
      repository.freshRows = [fresh];
      repository.failRefresh = false;
      await _pull(tester);
      expect(repository.calls, ['cache', 'refresh', 'refresh']);
      expect(find.text(strings.cachedStock), findsNothing);
      expect(find.text(strings.retry), findsNothing);
      await _expectSelected(tester, strings.stockSupplier);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '  NoRtH  ',
      );
      _expectRows(tester, [fresh]);
      _expectSummary(tester, cartons: 37, items: 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty stock stays pull-refreshable and receives positive balances',
    (tester) async {
      final repository = _StockRepository(rows: []);
      await _show(tester, repository);
      _expectSummary(tester, cartons: 0, items: 0);
      expect(find.text(_strings(tester).workflowStockEmpty), findsOneWidget);
      repository.freshRows = _defaultRows();
      await _pull(tester);
      _expectRows(tester, repository.freshRows!);
      _expectSummary(tester, cartons: 24, items: 3);
      expect(find.text(_strings(tester).noMatchingStock), findsNothing);
      expect(repository.calls, ['cache', 'refresh', 'refresh']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('age view lists oldest-first lots with days and filters', (
    tester,
  ) async {
    final lots = [
      _lot(id: 'old', days: 75, cartons: 6, receiptNo: 'RCPT-OLD'),
      _lot(
        id: 'new',
        days: 3,
        cartons: 2,
        receiptNo: 'RCPT-NEW',
        customerMark: 'TEST-B',
        product: {
          'nameEn': 'Synthetic cups',
          'nameAr': 'أكواب تجريبية',
          'nameCn': '测试杯子',
        },
      ),
    ];
    final repository = _StockRepository(ageRows: lots, hasAgeCache: true);
    await _show(tester, repository);
    final strings = _strings(tester);
    await _choose(tester, strings.stockAgeView);
    expect(repository.ageCalls, ['cache', 'refresh']);
    expect(
      tester
          .widgetList<StockAgeCard>(find.byType(StockAgeCard))
          .map((card) => card.lot.receiptNo),
      orderedEquals(['RCPT-OLD', 'RCPT-NEW']),
    );
    expect(find.text(strings.stockReceiptLots), findsNothing);
    expect(find.text(strings.stockAgeOldestFirst), findsNothing);
    expect(
      find.textContaining(strings.receiptLastSync('').trim()),
      findsNothing,
    );
    final dayFilters = find.byType(ChoiceChip);
    final filterRows = <double, Rect>{};
    expect(dayFilters, findsNWidgets(4));
    for (var index = 0; index < 4; index++) {
      final chip = tester.getRect(dayFilters.at(index));
      filterRows[chip.top] =
          filterRows[chip.top]?.expandToInclude(chip) ?? chip;
    }
    final screenCenter = tester.getCenter(find.byType(StockScreen)).dx;
    for (final row in filterRows.values) {
      expect(row.center.dx, closeTo(screenCenter, 1));
    }
    expect(find.text(strings.stockAgeBadge(75)), findsOneWidget);
    expect(find.textContaining('RCPT-OLD'), findsOneWidget);
    await _choose(tester, strings.stockAgeThreshold(30));
    expect(find.byType(StockAgeCard), findsOneWidget);
    await _choose(tester, strings.stockAgeThreshold(90));
    expect(find.byType(StockAgeCard), findsNothing);
    await _choose(tester, strings.stockClearFilters);
    expect(find.byType(StockAgeCard), findsNWidgets(2));
    await _choose(tester, strings.stockProduct);
    await _search(tester, '  cUpS  ');
    expect(find.byType(StockAgeCard), findsOneWidget);
    expect(find.textContaining('RCPT-NEW'), findsOneWidget);
    expect(find.textContaining('RCPT-OLD'), findsNothing);
    repository.failAgeRefresh = true;
    await _pull(tester);
    expect(find.text(strings.cachedStock), findsOneWidget);
    expect(find.text(strings.serviceUnavailable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('age view without data shows an honest empty state', (
    tester,
  ) async {
    final repository = _StockRepository();
    await _show(tester, repository);
    final strings = _strings(tester);
    await _choose(tester, strings.stockAgeView);
    expect(find.byType(StockAgeCard), findsNothing);
    expect(find.text(strings.stockAgeEmpty), findsOneWidget);
    expect(find.text(strings.stockAgeHelp), findsOneWidget);
    await _choose(tester, strings.stockViewBalances);
    expect(find.text(strings.dispatchAvailableStock), findsOneWidget);
    expect(find.text(strings.noMatchingStock), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final fail in [false, true]) {
    for (final pendingCache in [false, true]) {
      testWidgets(
        'unmount during ${pendingCache ? 'cache' : 'refresh'} completion, failure=$fail',
        (tester) async {
          final cache = Completer<List<WorkerStock>?>();
          final refresh = Completer<List<WorkerStock>>();
          final repository = _StockRepository(hasCache: false)
            ..cacheGate = pendingCache ? cache : null
            ..refreshGate = refresh;
          await _show(tester, repository, settle: false);
          await tester.pump();
          expect(
            repository.calls,
            pendingCache ? ['cache'] : ['cache', 'refresh'],
          );
          await tester.pumpWidget(const SizedBox());
          if (pendingCache) {
            cache.complete(repository.rows);
            await tester.pump();
          }
          // A disposed screen may skip refresh; do not reject an unobserved future.
          if (fail && repository.calls.contains('refresh')) {
            refresh.completeError(StateError('Synthetic late refresh failure'));
          } else {
            refresh.complete(repository.rows);
          }
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(StockScreen), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

const _safe = EdgeInsets.only(top: 62, bottom: 34);
const _navigationSpace = ValueKey('synthetic-shell-navigation-space');

Finder get _scrollable => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
    )
    .first;
Finder get _progress => find.byWidgetPredicate(
  (widget) =>
      widget is LinearProgressIndicator || widget is CircularProgressIndicator,
);
WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(StockScreen)));
String _number(WidgetTester tester, num value) =>
    workerNumber(tester.element(find.byType(StockScreen)), value);
Finder _card(WorkerStock stock) => find.byWidgetPredicate(
  (widget) => widget is StockBalanceCard && identical(widget.stock, stock),
);
Finder _inCard(WorkerStock stock, Finder matching) =>
    find.descendant(of: _card(stock), matching: matching);

List<String> _filterLabels(WorkerStrings strings) => [
  strings.customerMark,
  strings.stockSupplier,
  strings.stockBrand,
  strings.stockProduct,
];

Future<void> _show(
  WidgetTester tester,
  DispatchRepository repository, {
  Locale locale = const Locale('en'),
  Size size = const Size(440, 956),
  double textScale = 1,
  bool settle = true,
}) async {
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
      home: Scaffold(
        body: StockScreen(repository: repository),
        // Reserve navigation and bottom inset without constructing authenticated stores.
        bottomNavigationBar: const SizedBox(key: _navigationSpace, height: 90),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    // Long-row checks can evict the sliver header from the cache.
    tester.state<ScrollableState>(_scrollable).position.jumpTo(0);
    await tester.pump();
  }
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: _scrollable,
      maxScrolls: 80,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> _openSearchOptions(WidgetTester tester) async {
  final button = find.byTooltip(_strings(tester).stockSearchBy);
  await _reveal(tester, button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  final strings = _strings(tester);
  final isField = _filterLabels(strings).contains(label);
  if (isField) await _openSearchOptions(tester);
  final option = isField
      ? find.widgetWithText(ListTile, label)
      : find.text(label);
  await _reveal(tester, option);
  expect(option.hitTestable(), findsOneWidget);
  await tester.tap(option);
  await tester.pumpAndSettle();
  if (isField) {
    await _reveal(tester, find.text(strings.done));
    await tester.tap(find.text(strings.done));
    await tester.pumpAndSettle();
  }
}

Future<void> _search(WidgetTester tester, String query) async {
  await _reveal(tester, find.byType(TextField));
  await tester.enterText(find.byType(TextField), query);
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

Future<void> _pull(WidgetTester tester) async {
  tester.state<ScrollableState>(_scrollable).position.jumpTo(0);
  await tester.pump();
  await tester.drag(_scrollable, const Offset(0, 340));
  await tester.pumpAndSettle();
}

Future<void> _expectSelected(WidgetTester tester, String label) async {
  final strings = _strings(tester);
  await _openSearchOptions(tester);
  for (final name in _filterLabels(strings)) {
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, name)).selected,
      name == label,
    );
  }
  final selected = find.widgetWithText(ListTile, label);
  await _reveal(tester, selected);
  expect(selected.hitTestable(), findsOneWidget);
  final done = find.text(strings.done);
  await _reveal(tester, done);
  expect(done.hitTestable(), findsOneWidget);
  await tester.tap(done);
  await tester.pumpAndSettle();
}

// Scope totals away from matching quantities inside cards.
Finder _summaryNumber(WidgetTester tester, int value) =>
    find.byElementPredicate((element) {
      final widget = element.widget;
      if (widget is! Text || widget.data != _number(tester, value)) {
        return false;
      }
      var insideCard = false;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget is StockBalanceCard) insideCard = true;
        return !insideCard;
      });
      return !insideCard;
    });

void _expectSummary(
  WidgetTester tester, {
  required int cartons,
  required int items,
}) {
  expect(find.text(_strings(tester).stockTotalCartons), findsOneWidget);
  expect(find.text(_strings(tester).stockItemsLabel), findsOneWidget);
  expect(
    _summaryNumber(tester, cartons),
    cartons == items ? findsNWidgets(2) : findsOneWidget,
  );
  expect(
    _summaryNumber(tester, items),
    cartons == items ? findsNWidgets(2) : findsOneWidget,
  );
}

void _expectRows(WidgetTester tester, List<WorkerStock> rows) {
  expect(
    tester
        .widgetList<StockBalanceCard>(find.byType(StockBalanceCard))
        .map((card) => card.stock),
    orderedEquals(rows),
  );
}

void _expectUnknown(WidgetTester tester) {
  expect(_progress, findsWidgets);
  expect(_summaryNumber(tester, 0), findsNothing);
  expect(find.text(_strings(tester).noMatchingStock), findsNothing);
  expect(find.text(_strings(tester).serviceUnavailable), findsNothing);
  expect(find.byType(StockBalanceCard), findsNothing);
}

void _expectFullyVisible(WidgetTester tester, Finder finder) {
  final rect = tester.getRect(finder);
  final viewport = tester.getRect(_scrollable);
  expect(rect.left, greaterThanOrEqualTo(viewport.left));
  expect(rect.right, lessThanOrEqualTo(viewport.right));
  expect(rect.top, greaterThanOrEqualTo(viewport.top));
  expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
  expect(finder.hitTestable(), findsOneWidget);
}

List<WorkerStock> _defaultRows() => [
  _stock(id: 'boxes', cartons: 12, cbm: 0.123456),
  _stock(
    id: 'cups',
    cartons: 7,
    customerMark: 'TEST-B',
    customerName: 'Synthetic cobalt',
    brand: 'TEST-BETA',
    product: {
      'nameEn': 'Synthetic cups',
      'nameAr': 'أكواب تجريبية',
      'nameCn': '测试杯子',
    },
    cbm: 2.5,
  ),
  _stock(
    id: 'bags',
    cartons: 5,
    customerMark: 'TEST-C',
    customerName: 'Synthetic jade',
    supplier: 'Synthetic South',
    product: {
      'nameEn': 'Synthetic bags',
      'nameAr': 'أكياس تجريبية',
      'nameCn': '测试袋子',
    },
    cbm: 0.000001,
  ),
];

WorkerStock _stock({
  required String id,
  required int cartons,
  String? customerMark = 'TEST-A',
  String? customerName = 'Synthetic amber',
  String? supplier = 'Synthetic North',
  String? brand = 'TEST-ALPHA',
  Map<String, Object?> product = const {
    'nameEn': 'Synthetic boxes',
    'nameAr': 'صناديق تجريبية',
    'nameCn': '测试纸箱',
  },
  num? cbm = 1.25,
}) => WorkerStock.fromJson({
  'customerId': 'synthetic-customer-$id',
  'customerMark': customerMark,
  'customerName': customerName,
  'supplierId': 'synthetic-supplier-$id',
  'supplierName': supplier,
  'brand': brand,
  'productId': 'synthetic-product-$id',
  'product': product,
  'cartons': cartons,
  'cbm': cbm,
});

StockAgeLot _lot({
  required String id,
  required int days,
  required int cartons,
  int? qty,
  String? receiptNo,
  String? customerMark = 'TEST-A',
  String? customerName = 'Synthetic amber',
  String? supplier = 'Synthetic North',
  String? brand = 'TEST-ALPHA',
  Map<String, Object?> product = const {
    'nameEn': 'Synthetic boxes',
    'nameAr': 'صناديق تجريبية',
    'nameCn': '测试纸箱',
  },
  String? receivedAt,
  num? cbm = 1.25,
}) => StockAgeLot.fromJson({
  'receiptId': 'synthetic-receipt-$id',
  'receiptNo': receiptNo,
  'receivedAt': receivedAt ?? '2026-12-01T08:00:00.000Z',
  'daysInStorage': days,
  'customerMark': customerMark,
  'customerName': customerName,
  'supplierName': supplier,
  'brand': brand,
  'productId': 'synthetic-product-$id',
  'product': product,
  'cartons': cartons,
  'qty': qty ?? cartons * 40,
  'cbm': cbm,
});

class _StockRepository implements DispatchRepository {
  _StockRepository({
    List<WorkerStock>? rows,
    this.hasCache = true,
    this.ageRows,
    this.hasAgeCache = false,
  }) : rows = rows ?? _defaultRows();

  final List<WorkerStock> rows;
  final bool hasCache;
  final List<StockAgeLot>? ageRows;
  final bool hasAgeCache;
  List<WorkerStock>? freshRows;
  List<StockAgeLot>? freshAgeRows;
  bool failCache = false;
  bool failRefresh = false;
  bool failAgeRefresh = false;
  Completer<List<WorkerStock>?>? cacheGate;
  Completer<List<WorkerStock>>? refreshGate;
  final calls = <String>[];
  final ageCalls = <String>[];
  static final synced = DateTime.utc(2026, 12, 25, 12);

  @override
  Future<List<WorkerStock>?> cachedStock() async {
    calls.add('cache');
    if (cacheGate case final gate?) return gate.future;
    if (failCache) throw StateError('Synthetic cache read failure');
    return hasCache ? rows : null;
  }

  @override
  Future<List<WorkerStock>> refreshStock() async {
    calls.add('refresh');
    if (refreshGate case final gate?) return gate.future;
    if (failRefresh) throw StateError('Synthetic stock service unavailable');
    return freshRows ?? rows;
  }

  @override
  Future<(List<StockAgeLot>, DateTime)?> cachedAge() async {
    ageCalls.add('cache');
    if (!hasAgeCache) return null;
    return (ageRows ?? const [], synced);
  }

  @override
  Future<(List<StockAgeLot>, DateTime)> refreshAge() async {
    ageCalls.add('refresh');
    if (failAgeRefresh) {
      throw StateError('Synthetic stock age service unavailable');
    }
    return (freshAgeRows ?? ageRows ?? const [], synced);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Stock must not invoke dispatch operations: ${invocation.memberName}',
  );
}
