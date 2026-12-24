import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/stock_movement.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/activity/activity_repository.dart';
import 'package:worker_mobile/features/activity/activity_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language renders localized history, groups and quantities', (
      tester,
    ) async {
      await _show(
        tester,
        _ActivityRepository(pages: [_firstPage()]),
        locale: Locale(language),
      );
      final strings = _strings(tester);
      expect(find.text(strings.activity), findsOneWidget);
      expect(find.text(strings.workflowActivitySubtitle), findsOneWidget);
      expect(find.byTooltip(strings.activityRefresh), findsOneWidget);
      for (final reference in ['RCPT-000014', 'DSP-000009', 'ADJ-000003']) {
        await _reveal(tester, find.text(reference));
      }
      expect(find.text(strings.activityToday), findsOneWidget);
      expect(find.text(strings.activityYesterday), findsOneWidget);
      expect(find.text(strings.activityStockReceived), findsOneWidget);
      expect(find.text(strings.activityStockDispatched), findsOneWidget);
      expect(find.text(strings.activityStockAdjusted), findsOneWidget);
      expect(find.text('+12'), findsOneWidget);
      expect(find.text('−4'), findsOneWidget);
      expect(find.text('−1'), findsOneWidget);
      expect(find.text(strings.stockCartonUnit(12)), findsWidgets);
      expect(find.text(strings.stockCartonUnit(1)), findsWidgets);
      expect(find.textContaining('MK-104'), findsOneWidget);
      expect(find.textContaining('Damaged'), findsOneWidget);
      // Prices and costs never reach a worker screen.
      expect(find.textContaining('12.5'), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byType(BottomNavigationBar), findsNothing);
      expect(
        Directionality.of(tester.element(find.byType(ActivityScreen))),
        language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$language opens read-only details and closes them', (
      tester,
    ) async {
      await _show(tester, _ActivityRepository(), locale: Locale(language));
      final strings = _strings(tester);
      await _reveal(tester, find.text('DSP-000009'));
      await tester.tap(find.text('DSP-000009'));
      await tester.pumpAndSettle();
      expect(find.text(strings.activityProduct), findsOneWidget);
      expect(find.text(strings.activityCartons), findsOneWidget);
      expect(find.text(strings.activityQuantity), findsOneWidget);
      expect(find.text(strings.stockSupplier), findsOneWidget);
      expect(find.text(strings.customerMark), findsOneWidget);
      expect(find.text(strings.activityTime), findsOneWidget);
      expect(find.textContaining('MK-104'), findsWidgets);
      await tester.tap(find.text(strings.done));
      await tester.pumpAndSettle();
      expect(find.text(strings.activityProduct), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('can load a next page that fits without scrolling', (
    tester,
  ) async {
    final repository = _ActivityRepository();
    await _show(tester, repository);
    expect(repository.cursors, [null]);
    await _reveal(tester, find.text('ADJ-000003'));
    final more = find.text(_strings(tester).officeMore);
    await _reveal(tester, more);
    if (repository.cursors.length == 1) await tester.tap(more);
    await tester.pumpAndSettle();
    expect(repository.cursors, [null, 'cursor-1']);
    expect(find.text('RCPT-000013'), findsOneWidget);
    await _scrollToEnd(tester);
    expect(repository.cursors, [null, 'cursor-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty history shows the empty state without progress', (
    tester,
  ) async {
    await _show(tester, _ActivityRepository(pages: const []));
    final strings = _strings(tester);
    expect(find.text(strings.activityNoMovements), findsOneWidget);
    expect(find.text(strings.serviceUnavailable), findsNothing);
    expect(_progress, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failure keeps the retry action and recovers', (tester) async {
    final repository = _ActivityRepository()..fail = true;
    await _show(tester, repository);
    final strings = _strings(tester);
    expect(find.text(strings.serviceUnavailable), findsOneWidget);
    expect(find.text(strings.activityNoMovements), findsNothing);
    expect(find.text('RCPT-000014'), findsNothing);
    repository.fail = false;
    await tester.tap(find.text(strings.retry));
    await tester.pumpAndSettle();
    expect(repository.cursors, [null, null]);
    await _reveal(tester, find.text('RCPT-000014'));
    expect(find.text(strings.serviceUnavailable), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a revoked session surfaces the failure state', (tester) async {
    final repository = _ActivityRepository()..throwUnauthorized = true;
    await _show(tester, repository);
    expect(find.text(_strings(tester).serviceUnavailable), findsOneWidget);
    expect(find.text('RCPT-000014'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unmounting during a load does not throw', (tester) async {
    final gate = Completer<StockMovementPage>();
    final repository = _ActivityRepository()..gate = gate;
    await _show(tester, repository, settle: false);
    await tester.pump();
    expect(repository.cursors, [null]);
    await tester.pumpWidget(const SizedBox());
    gate.complete(_firstPage());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ActivityScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('320px at ${scale}x renders long rows without overflow', (
      tester,
    ) async {
      await _show(
        tester,
        _ActivityRepository(),
        size: const Size(320, 740),
        textScale: scale,
      );
      for (final reference in ['RCPT-000014', 'DSP-000009', 'ADJ-000003']) {
        final finder = find.text(reference);
        await _reveal(tester, finder);
        expect(finder.hitTestable(), findsOneWidget);
      }
      for (final quantity in ['+12', '−4', '−1']) {
        final finder = find.text(quantity);
        await _reveal(tester, finder);
        expect(finder, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}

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
    WorkerStrings.of(tester.element(find.byType(ActivityScreen)));

Future<void> _show(
  WidgetTester tester,
  ActivityRepository repository, {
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
        body: ActivityScreen(repository: repository),
        bottomNavigationBar: const SizedBox(key: _navigationSpace, height: 90),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    // A reveal can run after the list scrolled past the target.
    tester.state<ScrollableState>(_scrollable).position.jumpTo(0);
    await tester.pump();
  }
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: _scrollable,
      maxScrolls: 60,
    );
  } else {
    await tester.ensureVisible(finder);
  }
  await tester.pumpAndSettle();
}

Future<void> _scrollToEnd(WidgetTester tester) async {
  final position = tester.state<ScrollableState>(_scrollable).position;
  position.jumpTo(position.maxScrollExtent);
  await tester.pump();
  await tester.pumpAndSettle();
}

DateTime _today(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute);
}

DateTime _yesterday(int hour, int minute) =>
    _today(hour, minute).subtract(const Duration(days: 1));

StockMovement _movement({
  required String id,
  required String kind,
  required int cartons,
  required DateTime createdAt,
  String? receiptNo,
  String? dispatchNo,
  String? adjustmentNo,
  String? adjustmentReason,
  String? customerMark,
  String? supplierName,
  int? qty,
}) => StockMovement.fromJson({
  'id': id,
  'kind': kind,
  'cartons': cartons,
  'qty': qty,
  'product': const {
    'nameEn': 'Synthetic boxes',
    'nameAr': 'صناديق تجريبية',
    'nameCn': '测试纸箱',
  },
  'supplierName': supplierName ?? 'Synthetic North',
  'customerMark': customerMark,
  'receiptNo': receiptNo,
  'dispatchNo': dispatchNo,
  'adjustmentNo': adjustmentNo,
  'adjustmentReason': adjustmentReason,
  'createdAt': createdAt.toUtc().toIso8601String(),
  'unitCost': 12.5,
});

StockMovementPage _firstPage() => StockMovementPage(
  movements: [
    _movement(
      id: 'receipt-today',
      kind: 'receipt',
      cartons: 12,
      qty: 120,
      receiptNo: 'RCPT-000014',
      createdAt: _today(9, 24),
    ),
    _movement(
      id: 'dispatch-today',
      kind: 'dispatch',
      cartons: -4,
      qty: -40,
      dispatchNo: 'DSP-000009',
      customerMark: 'MK-104',
      createdAt: _today(8, 50),
    ),
    _movement(
      id: 'adjust-yesterday',
      kind: 'adjust',
      cartons: -1,
      adjustmentNo: 'ADJ-000003',
      adjustmentReason: 'Damaged',
      createdAt: _yesterday(16, 15),
    ),
  ],
  nextCursor: 'cursor-1',
);

StockMovementPage _secondPage() => StockMovementPage(
  movements: [
    _movement(
      id: 'receipt-older',
      kind: 'receipt',
      cartons: 8,
      receiptNo: 'RCPT-000013',
      createdAt: _yesterday(14, 30),
    ),
  ],
);

class _ActivityRepository implements ActivityRepository {
  _ActivityRepository({List<StockMovementPage>? pages})
    : pages = pages ?? [_firstPage(), _secondPage()];

  final List<StockMovementPage> pages;
  final cursors = <String?>[];
  bool fail = false;
  bool throwUnauthorized = false;
  Completer<StockMovementPage>? gate;
  var _served = 0;

  @override
  bool get active => true;

  @override
  Future<StockMovementPage> movements({String? cursor}) async {
    cursors.add(cursor);
    if (gate case final pending?) return pending.future;
    if (throwUnauthorized) throw const ApiFailure(401);
    if (fail) throw const ApiFailure(503);
    if (cursor == null) {
      return pages.isEmpty
          ? const StockMovementPage(movements: [])
          : pages.first;
    }
    return _served++ == 0 && pages.length > 1
        ? pages[1]
        : const StockMovementPage(movements: []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'Activity must not invoke other repository operations: '
    '${invocation.memberName}',
  );
}
