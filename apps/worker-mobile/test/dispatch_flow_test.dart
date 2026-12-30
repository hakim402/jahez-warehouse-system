import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/dispatch.dart';
import 'package:worker_mobile/api/stock_age.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/dispatch/dispatch_repository.dart';
import 'package:worker_mobile/features/dispatch/dispatch_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/dispatch_store.dart';
import 'package:worker_mobile/shared/widgets/carton_quantity_dialog.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language packing list keeps Home action fixed at 320px', (
      tester,
    ) async {
      final stock = _selectionStock(longNames: true);
      final draft = DispatchDraft(
        customerId: stock.customerId!,
        lines: [DispatchSelection(stock, 1)],
      );
      final repository = _ReviewFixture(stock: [stock], saved: draft);
      await _showScreen(
        tester,
        repository,
        locale: Locale(language),
        size: const Size(320, 740),
        textScale: 1.5,
      );
      final strings = _strings(tester);
      await _tapVisible(tester, _reviewButton(strings));
      await _tapVisible(tester, _confirmButton(strings));
      final home = find.widgetWithText(FilledButton, strings.backToHome);
      _expectOnScreen(tester, home, const Size(320, 740));
      final before = tester.getRect(home);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getRect(home), before);
      expect(find.byTooltip(strings.increaseCartons), findsNothing);
      expect(repository.confirmations, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'customer drawer searches stock and applies only confirmed selection',
    (tester) async {
      final stock = [
        WorkerStock.fromJson({
          ..._selectionStock().toJson(),
          'customerName': 'Sample Trading',
        }),
        WorkerStock.fromJson({
          ..._selectionStock(
            customerId: 'customer-b',
            customerMark: 'TEST-B',
            productId: 'phone',
          ).toJson(),
          'customerName': 'Second Customer',
        }),
      ];
      final repository = _SelectionFixture(stock: stock);
      await _showScreen(tester, repository);
      final strings = _strings(tester);
      final selector = find.byKey(const ValueKey('dispatch-customer-selector'));
      await _tapVisible(tester, selector);
      final confirm = find.widgetWithText(
        FilledButton,
        strings.dispatchSelectCustomer,
      );
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      for (final query in ['second customer', 'test-b', 'phone']) {
        await tester.enterText(find.byType(TextField), query);
        await tester.pumpAndSettle();
        expect(find.text('TEST-B'), findsOneWidget);
        expect(find.text('TEST-A'), findsNothing);
      }
      await tester.tap(find.text('TEST-B'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip(
          MaterialLocalizations.of(tester.element(confirm)).closeButtonTooltip,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(strings.selectCustomerMark), findsOneWidget);
      await _selectCustomer(tester, 'TEST-B');
      expect(find.textContaining('TEST-B'), findsOneWidget);
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(repository.saved, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'saves offline, edits a shortage and opens the official packing list',
    (tester) async {
      final repository = _DispatchFixture();
      await _showScreen(tester, repository);
      expect(find.text('Showing stock saved on this device.'), findsOneWidget);

      await _selectCustomer(tester, 'TEST-MARK');
      await _tapVisible(tester, find.byTooltip('Add one carton'));
      await _tapVisible(tester, find.byTooltip('Add one carton'));
      await _tapVisible(tester, find.text('Save draft'));
      expect(repository.saved?.cartons, 2);
      expect(repository.confirmations, isEmpty);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      repository.online = true;
      await _tapVisible(tester, find.text('Review dispatch'));
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Confirm dispatch'),
      );
      expect(find.text('Stock changed'), findsOneWidget);
      expect(find.textContaining('1 carton short'), findsOneWidget);
      await _tapVisible(tester, find.text('Edit selection'));
      expect(find.text('1 carton available'), findsOneWidget);
      await _tapVisible(tester, find.byTooltip('Remove one carton'));
      await _tapVisible(tester, find.text('Review dispatch'));
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, 'Confirm dispatch'),
      );
      expect(repository.confirmations, [2, 1]);
      expect(find.text('Packing list'), findsOneWidget);
      expect(find.text('DSP-000024'), findsOneWidget);
    },
  );

  testWidgets('changing customer clears quantities, including shared groups', (
    tester,
  ) async {
    // The same stock group belongs to both customers; counts must not carry over.
    final repository = _SelectionFixture(
      stock: [
        _selectionStock(),
        _selectionStock(customerId: 'customer-b', customerMark: 'TEST-B'),
      ],
    );
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    await _selectCustomer(tester, 'TEST-A');
    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    expect(find.text(strings.dispatchSelected(2)), findsOneWidget);

    for (final mark in ['TEST-B', 'TEST-A', 'TEST-B']) {
      await _selectCustomer(tester, mark);
      _expectQuantity(tester, strings, 0);
      expect(find.text(strings.dispatchSelected(0)), findsOneWidget);
      expect(
        tester.widget<IconButton>(_stepper(strings.decreaseCartons)).onPressed,
        isNull,
      );
      expect(
        tester.widget<FilledButton>(_reviewButton(strings)).onPressed,
        isNull,
      );
    }

    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    await _tapVisible(tester, _reviewButton(strings));
    expect(repository.saved?.customerId, 'customer-b');
    expect(repository.saved?.cartons, 1);
    expect(repository.saved?.lines.single.stock.customerId, 'customer-b');
    expect(repository.confirmations, 0);
  });

  testWidgets(
    'quantity stepper and direct input enforce zero and stock bounds',
    (tester) async {
      final repository = _SelectionFixture();
      await _showScreen(tester, repository);
      final strings = _strings(tester);
      await _selectCustomer(tester, 'TEST-A');
      _expectQuantity(tester, strings, 0);
      expect(
        tester.widget<IconButton>(_stepper(strings.decreaseCartons)).onPressed,
        isNull,
      );
      await _tapVisible(tester, find.byTooltip(strings.decreaseCartons));
      _expectQuantity(tester, strings, 0);

      for (var count = 1; count <= 3; count++) {
        await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
        _expectQuantity(tester, strings, count);
      }
      expect(
        tester.widget<IconButton>(_stepper(strings.increaseCartons)).onPressed,
        isNull,
      );
      await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
      _expectQuantity(tester, strings, 3);
      await _tapVisible(tester, find.byTooltip(strings.decreaseCartons));
      _expectQuantity(tester, strings, 2);

      await _tapVisible(tester, _quantityEditor(strings));
      final dialog = tester.widget<CartonQuantityDialog>(
        find.byType(CartonQuantityDialog),
      );
      expect(dialog.initial, 2);
      expect(dialog.maximum, 3);
      for (final invalid in ['', '-1', '1.5', '4']) {
        await tester.enterText(find.byType(TextFormField), invalid);
        await _tapVisible(
          tester,
          find.widgetWithText(FilledButton, strings.save),
        );
        expect(find.byType(CartonQuantityDialog), findsOneWidget);
        expect(find.text(strings.wholeCartons('3')), findsOneWidget);
      }
      await tester.enterText(find.byType(TextFormField), '3');
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, strings.save),
      );
      expect(find.byType(CartonQuantityDialog), findsNothing);
      _expectQuantity(tester, strings, 3);

      await _tapVisible(tester, _quantityEditor(strings));
      await tester.enterText(find.byType(TextFormField), '1');
      await _tapVisible(
        tester,
        find.widgetWithText(TextButton, strings.cancel),
      );
      _expectQuantity(tester, strings, 3);
      await _tapVisible(tester, _quantityEditor(strings));
      await tester.enterText(find.byType(TextFormField), '0');
      await _tapVisible(
        tester,
        find.widgetWithText(FilledButton, strings.save),
      );
      _expectQuantity(tester, strings, 0);
      expect(
        tester.widget<IconButton>(_stepper(strings.decreaseCartons)).onPressed,
        isNull,
      );
      expect(
        tester.widget<IconButton>(_stepper(strings.increaseCartons)).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<FilledButton>(_reviewButton(strings)).onPressed,
        isNull,
      );
      await _tapVisible(tester, _draftButton(strings));
      expect(repository.saved?.lines, isEmpty);
      expect(repository.confirmations, 0);
    },
  );

  testWidgets('Save draft and Review dispatch save without confirming stock', (
    tester,
  ) async {
    final repository = _SelectionFixture();
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    expect(find.text(strings.dispatch), findsOneWidget);
    expect(
      find.widgetWithText(AppBar, strings.dispatchStage(1)),
      findsOneWidget,
    );
    expect(find.text(strings.dispatchStage(1)), findsOneWidget);
    await _selectCustomer(tester, 'TEST-A');
    expect(find.text(strings.dispatchAvailableStock), findsOneWidget);
    expect(find.byTooltip(strings.increaseCartons), findsOneWidget);
    expect(find.text(strings.dispatchSelected(0)), findsOneWidget);
    expect(find.text(strings.dispatchProductsCount(1)), findsOneWidget);
    expect(
      tester.widget<FilledButton>(_reviewButton(strings)).onPressed,
      isNull,
    );
    expect(
      find.descendant(of: _draftButton(strings), matching: find.byType(Icon)),
      findsOneWidget,
    );

    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    expect(find.text(strings.dispatchSelected(2)), findsOneWidget);
    await _tapVisible(tester, _draftButton(strings));
    expect(repository.saves, hasLength(1));
    expect(repository.saved?.customerId, 'customer-a');
    expect(repository.saved?.cartons, 2);
    expect(repository.confirmations, 0);
    expect(find.text(strings.savedDraft), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsOneWidget,
    );
    expect(find.text(strings.dispatchStage(1)), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await _tapVisible(tester, _reviewButton(strings));
    expect(repository.saves, hasLength(2));
    expect(repository.saves.map((draft) => draft.cartons), [2, 2]);
    expect(repository.confirmations, 0);
    expect(find.text(strings.dispatchStage(2)), findsOneWidget);
    expect(find.text(strings.shipmentSummary), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, strings.confirmDispatch),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsNothing,
    );
  });

  for (final review in [false, true]) {
    testWidgets(
      'disables selection controls while ${review ? 'Review dispatch' : 'Save draft'} is pending',
      (tester) async {
        final gate = Completer<void>();
        addTearDown(() {
          if (!gate.isCompleted) gate.complete();
        });
        final repository = _SelectionFixture(offline: true)..saveGate = gate;
        await _showScreen(tester, repository);
        final strings = _strings(tester);
        await _selectCustomer(tester, 'TEST-A');
        await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
        await _tapVisible(
          tester,
          review ? _reviewButton(strings) : _draftButton(strings),
          settle: false,
        );
        // The save future and any indeterminate progress remain unresolved here.
        await tester.pump(const Duration(milliseconds: 100));
        expect(repository.saves, hasLength(1));
        expect(repository.saved, isNull);
        expect(repository.confirmations, 0);
        expect(
          tester
              .widget<InkWell>(
                find.byKey(const ValueKey('dispatch-customer-selector')),
              )
              .onTap,
          isNull,
        );
        for (final tooltip in [
          strings.increaseCartons,
          strings.decreaseCartons,
        ]) {
          expect(
            tester.widget<IconButton>(_stepper(tooltip)).onPressed,
            isNull,
          );
        }
        expect(
          tester.widget<TextButton>(_draftButton(strings)).onPressed,
          isNull,
        );
        expect(
          tester.widget<FilledButton>(_reviewButton(strings)).onPressed,
          isNull,
        );
        expect(
          tester.widget<TextButton>(_textButton(strings.retry)).onPressed,
          isNull,
        );
        await _tapVisible(tester, _quantityEditor(strings), settle: false);
        expect(find.byType(CartonQuantityDialog), findsNothing);
        _expectQuantity(tester, strings, 1);
        await _tapVisible(tester, _draftButton(strings), settle: false);
        await _tapVisible(tester, _reviewButton(strings), settle: false);
        expect(repository.saves, hasLength(1));

        gate.complete();
        await tester.pumpAndSettle();
        expect(repository.saved?.cartons, 1);
        expect(repository.confirmations, 0);
        expect(
          find.text(strings.dispatchStage(review ? 2 : 1)),
          findsOneWidget,
        );
        if (!review) {
          expect(
            tester.widget<TextButton>(_draftButton(strings)).onPressed,
            isNotNull,
          );
          expect(
            tester.widget<FilledButton>(_reviewButton(strings)).onPressed,
            isNotNull,
          );
          expect(
            tester
                .widget<InkWell>(
                  find.byKey(const ValueKey('dispatch-customer-selector')),
                )
                .onTap,
            isNotNull,
          );
          await _tapVisible(tester, _quantityEditor(strings));
          expect(find.byType(CartonQuantityDialog), findsOneWidget);
          await _tapVisible(
            tester,
            find.widgetWithText(TextButton, strings.cancel),
          );
        }
      },
    );
  }

  testWidgets('empty stock cannot be selected or dispatched', (tester) async {
    final repository = _SelectionFixture(stock: []);
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    expect(find.text(strings.workflowDispatchEmpty), findsOneWidget);
    expect(find.text(strings.serviceUnavailable), findsNothing);
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsNothing,
    );
    expect(find.byTooltip(strings.increaseCartons), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    _expectNoEnabledSelectionActions(tester, strings);
    expect(repository.saves, isEmpty);
    expect(repository.confirmations, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline without a cache shows connection help and can retry', (
    tester,
  ) async {
    final repository = _SelectionFixture(hasCache: false, offline: true);
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    expect(find.text(strings.serviceUnavailable), findsOneWidget);
    expect(find.text(strings.cachedStock), findsNothing);
    expect(find.text(strings.workflowDispatchEmpty), findsNothing);
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsNothing,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    _expectNoEnabledSelectionActions(tester, strings);
    expect(repository.saves, isEmpty);

    repository.offline = false;
    await _tapVisible(tester, _textButton(strings.retry));
    expect(repository.refreshes, 2);
    expect(find.text(strings.serviceUnavailable), findsNothing);
    await _selectCustomer(tester, 'TEST-A');
    expect(find.byTooltip(strings.increaseCartons), findsOneWidget);
    expect(repository.confirmations, 0);
    expect(tester.takeException(), isNull);
  });

  for (final failDraftRead in [true, false]) {
    testWidgets(
      'shows a storage error when ${failDraftRead ? 'draft' : 'stock cache'} cannot be read',
      (tester) async {
        final repository = _SelectionFixture(
          failDraftRead: failDraftRead,
          failCacheRead: !failDraftRead,
        );
        await _showScreen(tester, repository);
        final strings = _strings(tester);
        expect(find.text(strings.unexpectedResponse), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.byKey(const ValueKey('dispatch-customer-selector')),
          findsNothing,
        );
        _expectNoEnabledSelectionActions(tester, strings);
        expect(repository.saves, isEmpty);
        expect(repository.confirmations, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a failed save preserves selection and does not open review', (
    tester,
  ) async {
    final repository = _SelectionFixture()..failSave = true;
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    await _selectCustomer(tester, 'TEST-A');
    await _tapVisible(tester, find.byTooltip(strings.increaseCartons));
    await _tapVisible(tester, _reviewButton(strings));
    expect(find.text(strings.unexpectedResponse), findsOneWidget);
    expect(find.text(strings.dispatchStage(1)), findsOneWidget);
    _expectQuantity(tester, strings, 1);
    expect(repository.saved, isNull);
    expect(repository.confirmations, 0);

    repository.failSave = false;
    await _tapVisible(tester, _reviewButton(strings));
    expect(repository.saves, hasLength(2));
    expect(repository.saved?.cartons, 1);
    expect(repository.confirmations, 0);
    expect(find.text(strings.unexpectedResponse), findsNothing);
    expect(find.text(strings.dispatchStage(2)), findsOneWidget);
  });

  testWidgets('a saved locked operation opens review, not editable selection', (
    tester,
  ) async {
    final stock = _selectionStock();
    final repository = _SelectionFixture(
      stock: [stock],
      saved: DispatchDraft(
        customerId: stock.customerId!,
        lines: [DispatchSelection(stock, 2)],
      ),
      operation: 'synthetic-pending-operation',
    );
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    expect(
      find.widgetWithText(AppBar, strings.dispatchStage(2)),
      findsOneWidget,
    );
    expect(find.text(strings.confirmDispatch), findsOneWidget);
    expect(find.text(strings.dispatchStage(2)), findsOneWidget);
    expect(find.text(strings.shipmentSummary), findsOneWidget);
    expect(find.text(strings.dispatchRetryHelp), findsOneWidget);
    expect(find.widgetWithText(FilledButton, strings.retry), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsNothing,
    );
    expect(find.byTooltip(strings.increaseCartons), findsNothing);
    expect(_quantityEditor(strings), findsNothing);
    expect(find.text(strings.editSelection), findsNothing);
    expect(find.text(strings.saveDraftAction), findsNothing);
    expect(find.text(strings.reviewDispatch), findsNothing);
    expect(repository.saves, isEmpty);
    expect(repository.confirmations, 0);
  });

  testWidgets('review is read-only and Edit selection retains every count', (
    tester,
  ) async {
    final stock = List.generate(
      3,
      (index) => _selectionStock(productId: 'product-$index'),
    );
    final draft = DispatchDraft(
      customerId: 'customer-a',
      lines: [DispatchSelection(stock[0], 1), DispatchSelection(stock[1], 2)],
    );
    final repository = _SelectionFixture(stock: stock, saved: draft);
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    await _tapVisible(tester, _reviewButton(strings));

    expect(
      find.widgetWithText(AppBar, strings.dispatchStage(2)),
      findsOneWidget,
    );
    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isTrue);
    expect(_reviewHeading(strings), findsOneWidget);
    expect(find.text(strings.dispatchReviewHint), findsOneWidget);
    expect(find.text(stock.first.customerLabel!), findsOneWidget);
    expect(find.text(strings.shipmentSummary), findsOneWidget);
    expect(find.text(strings.dispatchProductsCount(2)), findsOneWidget);
    expect(find.text(strings.dispatchProductsCount(3)), findsNothing);
    _expectReadOnlyReview(strings);
    final scrollable = find.byType(Scrollable).first;
    for (final line in draft.lines) {
      await tester.scrollUntilVisible(
        find.text(line.stock.nameFor('en')!),
        100,
        scrollable: scrollable,
      );
      expect(find.text(line.stock.nameFor('en')!), findsOneWidget);
      expect(find.text(strings.dispatchCartons(line.cartons)), findsOneWidget);
    }
    expect(find.text(stock[2].nameFor('en')!), findsNothing);
    expect(find.text(stock.first.supplierAndBrand!), findsNWidgets(2));
    await tester.scrollUntilVisible(
      find.text(strings.dispatchStockChecked),
      100,
      scrollable: scrollable,
    );
    expect(find.text(strings.dispatchStockChecked), findsOneWidget);
    expect(find.text(strings.dispatchRetryHelp), findsNothing);
    expect(find.text(strings.dispatchTotalToDispatch), findsOneWidget);
    expect(find.text(strings.dispatchCartons(3)), findsOneWidget);
    expect(find.text(strings.dispatchOnlineRequired), findsOneWidget);
    final edit = _textButton(strings.editSelection);
    expect(
      find.descendant(of: edit, matching: find.byType(Icon)),
      findsOneWidget,
    );
    expect(repository.saves, hasLength(1));
    expect(repository.saved!.toJson(), draft.toJson());
    expect(repository.confirmations, 0);

    await _tapVisible(tester, edit);
    expect(find.text(strings.dispatchStage(1)), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dispatch-customer-selector')),
      findsOneWidget,
    );
    for (final line in draft.lines) {
      final editor = find.descendant(
        of: find.byKey(ValueKey(line.stock.group)),
        matching: _quantityEditor(strings),
      );
      await tester.scrollUntilVisible(
        editor,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: editor,
          matching: find.text(
            workerNumber(tester.element(editor), line.cartons),
          ),
        ),
        findsOneWidget,
      );
    }
    await _tapVisible(tester, _reviewButton(strings));
    expect(repository.saves, hasLength(2));
    expect(repository.saves.last.toJson(), draft.toJson());
    expect(repository.confirmations, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'pending confirmation blocks duplicate confirmation and editing',
    (tester) async {
      final stock = _selectionStock();
      final draft = DispatchDraft(
        customerId: stock.customerId!,
        lines: [DispatchSelection(stock, 2)],
      );
      final gate = Completer<void>();
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
      });
      final repository = _ReviewFixture(stock: [stock], saved: draft)
        ..confirmGate = gate;
      await _showScreen(tester, repository);
      final strings = _strings(tester);
      await _tapVisible(tester, _reviewButton(strings));
      final confirm = _confirmButton(strings);
      final edit = _textButton(strings.editSelection);
      await _tapVisible(tester, confirm, settle: false);
      await tester.pump(const Duration(milliseconds: 100));

      expect(repository.confirmations, 1);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(tester.widget<TextButton>(edit).onPressed, isNull);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              (widget is LinearProgressIndicator && widget.value == null) ||
              (widget is CircularProgressIndicator && widget.value == null),
        ),
        findsOneWidget,
      );
      await _tapVisible(tester, confirm, settle: false);
      await _tapVisible(tester, edit, settle: false);
      expect(repository.confirmations, 1);
      expect(repository.saves, hasLength(1));
      expect(find.text(strings.dispatchStage(2)), findsOneWidget);
      _expectReadOnlyReview(strings);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(strings.packingList), findsOneWidget);
      expect(find.text('DSP-TEST-REVIEW'), findsOneWidget);
      expect(repository.confirmations, 1);
      expect(repository.requests.single['lines'], [draft.lines.single.request]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'uncertain confirmation locks the exact selection until retry succeeds',
    (tester) async {
      final stock = [
        _selectionStock(productId: 'product-a'),
        _selectionStock(productId: 'product-b'),
      ];
      final draft = DispatchDraft(
        customerId: 'customer-a',
        lines: [DispatchSelection(stock[0], 1), DispatchSelection(stock[1], 3)],
      );
      final repository = _ReviewFixture(stock: stock, saved: draft)
        ..failAfterReservation = true;
      await _showScreen(tester, repository);
      final strings = _strings(tester);
      await _tapVisible(tester, _reviewButton(strings));
      await _tapVisible(tester, _confirmButton(strings));

      expect(repository.confirmations, 1);
      expect(repository.operation, isNotNull);
      expect(_reviewHeading(strings), findsOneWidget);
      expect(
        find.widgetWithText(AppBar, strings.dispatchStage(2)),
        findsOneWidget,
      );
      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text(strings.dispatchRetryHelp),
        100,
        scrollable: scrollable,
      );
      expect(find.text(strings.dispatchRetryHelp), findsOneWidget);
      expect(find.text(strings.dispatchStockChecked), findsNothing);
      expect(find.text(strings.unexpectedResponse), findsNothing);
      expect(_confirmButton(strings), findsNothing);
      expect(find.text(strings.editSelection), findsNothing);
      expect(find.text(strings.saveDraftAction), findsNothing);
      expect(find.text(strings.reviewDispatch), findsNothing);
      _expectReadOnlyReview(strings);
      final retry = find.widgetWithText(FilledButton, strings.retry);
      expect(retry, findsOneWidget);
      expect(find.byType(FilledButton), findsOneWidget);
      expect(tester.widget<FilledButton>(retry).onPressed, isNotNull);
      expect(repository.saved!.toJson(), draft.toJson());
      expect(repository.requests, [
        draft.request('yiwu', repository.operation!),
      ]);
      expect(repository.saves, hasLength(1));
      expect(find.text(strings.dispatchCartons(4)), findsOneWidget);

      repository.failAfterReservation = false;
      await _tapVisible(tester, retry);
      expect(repository.confirmations, 2);
      expect(repository.requests[1], repository.requests[0]);
      expect(repository.saved!.toJson(), draft.toJson());
      expect(repository.saves, hasLength(1));
      expect(find.text(strings.packingList), findsOneWidget);
      expect(find.text('DSP-TEST-REVIEW'), findsOneWidget);
      expect(find.text(strings.dispatchRetryHelp), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failure before reserving an operation leaves review editable', (
    tester,
  ) async {
    final stock = _selectionStock();
    final draft = DispatchDraft(
      customerId: stock.customerId!,
      lines: [DispatchSelection(stock, 2)],
    );
    final repository = _ReviewFixture(stock: [stock], saved: draft)
      ..failBeforeReservation = true;
    await _showScreen(tester, repository);
    final strings = _strings(tester);
    await _tapVisible(tester, _reviewButton(strings));
    await _tapVisible(tester, _confirmButton(strings));

    expect(repository.confirmations, 1);
    expect(repository.operation, isNull);
    expect(repository.requests, isEmpty);
    expect(find.text(strings.unexpectedResponse), findsOneWidget);
    expect(find.text(strings.dispatchRetryHelp), findsNothing);
    expect(
      tester.widget<FilledButton>(_confirmButton(strings)).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<TextButton>(_textButton(strings.editSelection)).onPressed,
      isNotNull,
    );
    await _tapVisible(tester, _textButton(strings.editSelection));
    _expectQuantity(tester, strings, 2);
    await _tapVisible(tester, find.byTooltip(strings.decreaseCartons));
    _expectQuantity(tester, strings, 1);
    await _tapVisible(tester, _reviewButton(strings));
    expect(repository.saved!.cartons, 1);
    expect(repository.confirmations, 1);
    expect(find.text(strings.unexpectedResponse), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      'review fits 320x740 at 150% text in $language with stationary footer',
      (tester) async {
        final stock = List.generate(
          12,
          (index) =>
              _selectionStock(productId: 'product-$index', longNames: true),
        );
        final draft = DispatchDraft(
          customerId: stock.first.customerId!,
          lines: [
            for (var index = 0; index < stock.length; index++)
              DispatchSelection(stock[index], index % 3 + 1),
          ],
        );
        final repository = _SelectionFixture(stock: stock, saved: draft);
        const size = Size(320, 740);
        await _showScreen(
          tester,
          repository,
          locale: Locale(language),
          size: size,
          textScale: 1.5,
        );
        final strings = _strings(tester);
        await _tapVisible(tester, _reviewButton(strings));
        final heading = _reviewHeading(strings);
        expect(heading, findsOneWidget);
        expect(
          Directionality.of(tester.element(heading)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(MediaQuery.textScalerOf(tester.element(heading)).scale(10), 15);
        expect(
          find.widgetWithText(AppBar, strings.dispatchStage(2)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        _expectReadOnlyReview(strings);

        final footer = [
          find.text(strings.dispatchTotalToDispatch),
          find.text(strings.dispatchCartons(draft.cartons)),
          find.text(strings.dispatchOnlineRequired),
          _confirmButton(strings),
          _textButton(strings.editSelection),
        ];
        final rects = [for (final finder in footer) tester.getRect(finder)];
        for (final finder in footer) {
          _expectOnScreen(tester, finder, size);
          expect(
            find.ancestor(of: finder, matching: find.byType(Scrollable)),
            findsNothing,
          );
        }
        final scrollable = find.byType(Scrollable).first;
        final position = tester.state<ScrollableState>(scrollable).position;
        final before = position.pixels;
        await tester.drag(scrollable, const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(before));
        for (var index = 0; index < footer.length; index++) {
          expect(tester.getRect(footer[index]), rects[index]);
        }
        await tester.scrollUntilVisible(
          find.text(strings.dispatchProductsCount(stock.length)),
          100,
          scrollable: scrollable,
        );
        expect(
          find.text(strings.dispatchProductsCount(stock.length)),
          findsOneWidget,
        );
        for (final row in [stock.first, stock.last]) {
          await tester.scrollUntilVisible(
            find.text(row.nameFor(language)!),
            180,
            scrollable: scrollable,
            maxScrolls: 100,
          );
          expect(find.text(row.nameFor(language)!), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        for (var index = 0; index < footer.length; index++) {
          expect(tester.getRect(footer[index]), rects[index]);
          _expectOnScreen(tester, footer[index], size);
        }
        // Both actions remain reachable without scrolling the review back up.
        await tester.tap(_textButton(strings.editSelection));
        await tester.pumpAndSettle();
        expect(find.text(strings.dispatchStage(1)), findsOneWidget);
        await tester.tap(_reviewButton(strings));
        await tester.pumpAndSettle();
        expect(find.text(strings.dispatchStage(2)), findsOneWidget);
        expect(repository.saved!.toJson(), draft.toJson());
        expect(repository.confirmations, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'selection fits 320x740 at 150% text in $language with fixed actions',
      (tester) async {
        final stock = List.generate(
          12,
          (index) => _selectionStock(productId: 'product-$index'),
        );
        final repository = _SelectionFixture(stock: stock);
        await _showScreen(
          tester,
          repository,
          locale: Locale(language),
          size: const Size(320, 740),
          textScale: 1.5,
        );
        final strings = _strings(tester);
        expect(find.text(strings.dispatch), findsOneWidget);
        expect(
          find.widgetWithText(AppBar, strings.dispatchStage(1)),
          findsOneWidget,
        );
        expect(find.text(strings.dispatchStage(1)), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _selectCustomer(tester, 'TEST-A');
        final dropdown = find.byKey(
          const ValueKey('dispatch-customer-selector'),
        );
        expect(
          Directionality.of(tester.element(dropdown)),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        expect(MediaQuery.textScalerOf(tester.element(dropdown)).scale(10), 15);
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.text(strings.dispatchProductsCount(stock.length)),
          100,
          scrollable: scrollable,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(strings.dispatchProductsCount(stock.length)),
          findsOneWidget,
        );
        final increase = find.descendant(
          of: find.byKey(ValueKey(stock.first.group)),
          matching: find.byTooltip(strings.increaseCartons),
        );
        await tester.scrollUntilVisible(increase, 100, scrollable: scrollable);
        await _tapVisible(tester, increase);
        await _tapVisible(tester, increase);
        expect(find.text(strings.dispatchSelected(2)), findsOneWidget);

        final reviewRect = tester.getRect(_reviewButton(strings));
        final draftRect = tester.getRect(_draftButton(strings));
        _expectOnScreen(tester, _reviewButton(strings), const Size(320, 740));
        _expectOnScreen(tester, _draftButton(strings), const Size(320, 740));
        final position = tester.state<ScrollableState>(scrollable).position;
        final before = position.pixels;
        await tester.drag(scrollable, const Offset(0, -240));
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(before));
        await tester.scrollUntilVisible(
          find.text(stock.last.nameFor(language)!),
          200,
          scrollable: scrollable,
          maxScrolls: 50,
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(_reviewButton(strings)), reviewRect);
        expect(tester.getRect(_draftButton(strings)), draftRect);
        _expectOnScreen(tester, _reviewButton(strings), const Size(320, 740));
        _expectOnScreen(tester, _draftButton(strings), const Size(320, 740));
        expect(repository.saves, isEmpty);
        expect(repository.confirmations, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('tablet review and footer stay within centered 620px content', (
    tester,
  ) async {
    final stock = _selectionStock(longNames: true);
    final repository = _SelectionFixture(
      stock: [stock],
      saved: DispatchDraft(
        customerId: stock.customerId!,
        lines: [DispatchSelection(stock, 2)],
      ),
    );
    const size = Size(1024, 1366);
    await _showScreen(tester, repository, size: size);
    final strings = _strings(tester);
    await _tapVisible(tester, _reviewButton(strings));
    final content = find
        .ancestor(
          of: _reviewHeading(strings),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ConstrainedBox && widget.constraints.maxWidth == 620,
          ),
        )
        .first;
    expect(content, findsOneWidget);
    final contentRect = tester.getRect(content);
    expect(contentRect.width, 620);
    expect(contentRect.center.dx, size.width / 2);
    for (final finder in [
      _reviewHeading(strings),
      find.text(stock.customerLabel!),
      find.text(stock.nameFor('en')!),
      find.text(strings.shipmentSummary),
      find.text(strings.dispatchTotalToDispatch),
      _confirmButton(strings),
      _textButton(strings.editSelection),
    ]) {
      final rect = tester.getRect(finder);
      expect(rect.left, greaterThanOrEqualTo(contentRect.left));
      expect(rect.right, lessThanOrEqualTo(contentRect.right));
      _expectOnScreen(tester, finder, size);
    }
    expect(repository.confirmations, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tablet selection and actions stay within centered 620px content',
    (tester) async {
      final repository = _SelectionFixture();
      await _showScreen(tester, repository, size: const Size(1024, 1366));
      final strings = _strings(tester);
      await _selectCustomer(tester, 'TEST-A');
      final dropdown = find.byKey(const ValueKey('dispatch-customer-selector'));
      final content = find
          .ancestor(
            of: dropdown,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is ConstrainedBox &&
                  widget.constraints.maxWidth == 620,
            ),
          )
          .first;
      expect(content, findsOneWidget);
      final contentRect = tester.getRect(content);
      expect(contentRect.width, 620);
      expect(contentRect.center.dx, 512);
      for (final control in [
        dropdown,
        _draftButton(strings),
        _reviewButton(strings),
      ]) {
        final rect = tester.getRect(control);
        expect(rect.left, greaterThanOrEqualTo(contentRect.left));
        expect(rect.right, lessThanOrEqualTo(contentRect.right));
        _expectOnScreen(tester, control, const Size(1024, 1366));
      }
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _showScreen(
  WidgetTester tester,
  DispatchRepository repository, {
  Locale locale = const Locale('en'),
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
      home: DispatchScreen(repository: repository),
    ),
  );
  // Fixture loads resolve immediately; pending saves are pumped separately.
  await tester.pumpAndSettle();
}

WorkerStrings _strings(WidgetTester tester) =>
    WorkerStrings.of(tester.element(find.byType(DispatchScreen)));

Future<void> _tapVisible(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _selectCustomer(WidgetTester tester, String mark) async {
  await _tapVisible(
    tester,
    find.byKey(const ValueKey('dispatch-customer-selector')),
  );
  await _tapVisible(tester, find.text(mark).last);
  await _tapVisible(
    tester,
    find.widgetWithText(FilledButton, _strings(tester).dispatchSelectCustomer),
  );
}

// TextButton.icon uses a private subtype, so use an is-check, not byType.
Finder _draftButton(WorkerStrings strings) =>
    _textButton(strings.saveDraftAction);

Finder _textButton(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is TextButton),
);

Finder _reviewButton(WorkerStrings strings) =>
    find.widgetWithText(FilledButton, strings.reviewDispatch);

Finder _confirmButton(WorkerStrings strings) =>
    find.widgetWithText(FilledButton, strings.confirmDispatch);

Finder _reviewHeading(WorkerStrings strings) => find.descendant(
  of: find.byType(ListView),
  matching: find.text(strings.confirmDispatch),
);

void _expectReadOnlyReview(WorkerStrings strings) {
  expect(
    find.byKey(const ValueKey('dispatch-customer-selector')),
    findsNothing,
  );
  expect(find.byTooltip(strings.increaseCartons), findsNothing);
  expect(find.byTooltip(strings.decreaseCartons), findsNothing);
  expect(_quantityEditor(strings), findsNothing);
  expect(find.byType(TextFormField), findsNothing);
}

Finder _stepper(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is IconButton && widget.tooltip == tooltip,
);

Finder _quantityEditor(WorkerStrings strings) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.label == strings.editCartons,
);

void _expectQuantity(WidgetTester tester, WorkerStrings strings, int count) {
  expect(
    find.descendant(
      of: _quantityEditor(strings),
      matching: find.text(
        workerNumber(tester.element(find.byType(DispatchScreen)), count),
      ),
    ),
    findsOneWidget,
  );
}

void _expectNoEnabledSelectionActions(
  WidgetTester tester,
  WorkerStrings strings,
) {
  for (final finder in [_draftButton(strings), _reviewButton(strings)]) {
    for (final button in tester.widgetList<ButtonStyleButton>(finder)) {
      expect(button.onPressed, isNull);
    }
  }
}

void _expectOnScreen(WidgetTester tester, Finder finder, Size size) {
  final rect = tester.getRect(finder);
  expect(rect.left, greaterThanOrEqualTo(0));
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.right, lessThanOrEqualTo(size.width));
  expect(rect.bottom, lessThanOrEqualTo(size.height));
  expect(finder.hitTestable(), findsOneWidget);
}

WorkerStock _selectionStock({
  String customerId = 'customer-a',
  String customerMark = 'TEST-A',
  String productId = 'product',
  bool longNames = false,
}) => WorkerStock.fromJson({
  'customerId': customerId,
  'customerMark': customerMark,
  'supplierId': 'synthetic-supplier',
  'supplierName': longNames
      ? 'Synthetic supplier with a deliberately long warehouse display name'
      : 'Synthetic supplier',
  'brand': 'TEST',
  'productId': productId,
  'product': {
    'nameEn': longNames
        ? 'Synthetic extra large reinforced packing boxes for fragile warehouse goods $productId'
        : 'Synthetic packing boxes $productId',
    'nameAr': longNames
        ? 'صناديق تعبئة تجريبية كبيرة جداً ومقواة لحماية البضائع القابلة للكسر في المستودع $productId'
        : 'صناديق تعبئة تجريبية $productId',
    'nameCn': longNames
        ? '用于仓库易碎货物保护的合成特大型加固测试包装纸箱和运输包装材料 $productId'
        : '测试包装箱 $productId',
  },
  'cartons': 3,
});

class _SelectionFixture implements DispatchRepository {
  @override
  Future<(List<StockAgeLot>, DateTime)?> cachedAge() async => null;

  @override
  Future<(List<StockAgeLot>, DateTime)> refreshAge() async =>
      (<StockAgeLot>[], DateTime.now().toUtc());

  _SelectionFixture({
    List<WorkerStock>? stock,
    this.hasCache = true,
    this.offline = false,
    this.failDraftRead = false,
    this.failCacheRead = false,
    this.saved,
    this.operation,
  }) : stock = stock ?? [_selectionStock()];

  final List<WorkerStock> stock;
  final bool hasCache;
  final bool failDraftRead;
  final bool failCacheRead;
  String? operation;
  bool offline;
  bool failSave = false;
  DispatchDraft? saved;
  Completer<void>? saveGate;
  final saves = <DispatchDraft>[];
  int confirmations = 0;
  int refreshes = 0;

  @override
  bool get active => true;

  @override
  Future<List<WorkerStock>?> cachedStock() async {
    if (failCacheRead) throw StateError('Synthetic stock cache read failure');
    return hasCache ? stock : null;
  }

  @override
  Future<List<WorkerStock>> refreshStock() async {
    refreshes++;
    if (offline) throw const ApiFailure();
    return stock;
  }

  @override
  Future<SavedDispatch?> draft() async {
    if (failDraftRead) throw StateError('Synthetic draft read failure');
    final draft = saved;
    if (draft == null) return null;
    return (
      draft: draft,
      operation: operation,
      request: operation == null ? null : draft.request('yiwu', operation!),
      packing: null,
    );
  }

  @override
  Future<void> save(DispatchDraft draft) async {
    saves.add(draft);
    if (saveGate case final gate?) await gate.future;
    if (failSave) throw StateError('Synthetic draft write failure');
    saved = draft;
  }

  @override
  Future<DispatchPacking> confirm() async {
    confirmations++;
    throw StateError('Selection must not confirm a dispatch');
  }

  @override
  Future<void> dismiss(DispatchPacking packing) async {}
}

class _ReviewFixture extends _SelectionFixture {
  _ReviewFixture({required super.stock, required super.saved});

  Completer<void>? confirmGate;
  bool failBeforeReservation = false;
  bool failAfterReservation = false;
  final requests = <Map<String, Object?>>[];

  @override
  Future<DispatchPacking> confirm() async {
    confirmations++;
    if (failBeforeReservation) {
      throw StateError('Synthetic failure before operation reservation');
    }
    final draft = saved!;
    operation ??= 'synthetic-review-operation';
    requests.add(draft.request('yiwu', operation!));
    if (confirmGate case final gate?) await gate.future;
    if (failAfterReservation) throw const ApiFailure();
    return DispatchPacking.fromJson({
      'id': 'synthetic-review-dispatch',
      'dispatchNo': 'DSP-TEST-REVIEW',
      'warehouseId': 'yiwu',
      'status': 'confirmed',
      'customerId': draft.customerId,
      'customerMark': draft.lines.first.stock.customerLabel,
      'lines': [
        for (final line in draft.lines)
          {...line.stock.toJson(), 'cartons': line.cartons},
      ],
    });
  }
}

class _DispatchFixture implements DispatchRepository {
  @override
  Future<(List<StockAgeLot>, DateTime)?> cachedAge() async => null;

  @override
  Future<(List<StockAgeLot>, DateTime)> refreshAge() async =>
      (<StockAgeLot>[], DateTime.now().toUtc());

  int available = 3;
  bool online = false;
  DispatchDraft? saved;
  final confirmations = <int>[];

  Map<String, Object?> get _stock => {
    'customerId': 'customer',
    'customerMark': 'TEST-MARK',
    'supplierId': 'supplier',
    'productId': 'product',
    'product': {'nameEn': 'Synthetic boxes'},
    'cartons': available,
  };

  @override
  bool get active => true;

  @override
  Future<List<WorkerStock>?> cachedStock() async => [
    WorkerStock.fromJson(_stock),
  ];

  @override
  Future<List<WorkerStock>> refreshStock() async {
    if (!online) throw const ApiFailure();
    return [WorkerStock.fromJson(_stock)];
  }

  @override
  Future<SavedDispatch?> draft() async => saved == null
      ? null
      : (draft: saved!, operation: null, request: null, packing: null);

  @override
  Future<void> save(DispatchDraft draft) async => saved = draft;

  @override
  Future<void> dismiss(DispatchPacking packing) async {}

  @override
  Future<DispatchPacking> confirm() async {
    final requested = saved!.cartons;
    confirmations.add(requested);
    available = 1;
    if (requested > available) {
      throw DispatchShortage.fromJson([
        {'line': 0, 'requested': requested, 'available': available},
      ]);
    }
    return DispatchPacking.fromJson({
      'id': 'dispatch',
      'dispatchNo': 'DSP-000024',
      'warehouseId': 'yiwu',
      'status': 'confirmed',
      'customerId': 'customer',
      'customerMark': 'TEST-MARK',
      'lines': [_stock],
    });
  }
}
