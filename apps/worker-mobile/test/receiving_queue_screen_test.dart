import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/receiving_repository.dart';
import 'package:worker_mobile/features/receiving/screens/receiving_queue_screen.dart';
import 'package:worker_mobile/features/receiving/screens/receiving_order_card.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_store.dart';
import 'fixtures/receiving_order.dart';

WorkerOrder order(String id, String supplier) {
  final json = fixtureOrder(id).toJson();
  json['supplier'] = {'name': supplier};
  return WorkerOrder.fromJson(json);
}

CachedReceiving mixed() {
  final ready = order('ready', 'Ready Supplier');
  final draft = order('draft', 'Draft Supplier');
  final pending = order('pending', 'Pending Supplier');
  final history = order('history', 'History Supplier');
  const lines = [
    {
      'id': 'receipt-line',
      'orderLineId': 'line-one',
      'cartons': 2,
      'unitsPerCarton': 1,
      'condition': 'ok',
    },
  ];
  return CachedReceiving(
    [ready, draft],
    {'draft': ReceiptDraft('draft-operation', draft, {})},
    receipts: {
      'pending': LocalReceipt(pending, {
        'clientOperationId': 'pending-operation',
        'lines': lines,
      }),
      'history': LocalReceipt(
        history,
        {'clientOperationId': 'history-operation', 'lines': lines},
        acknowledgment: ReceiptAcknowledgment.fromJson({
          'id': 'synced',
          'receiptNo': 'RCPT-1',
          'orderId': 'history',
          'warehouseId': 'warehouse',
          'orderStatus': 'received',
          'stockState': 'released',
          'findings': [],
          'lines': lines,
        }),
      ),
    },
  );
}

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets(
      '$language all records, immediate filters and search preserve mixed queue records',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repository = _Repository(mixed());
        addTearDown(repository.sync.dispose);
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            theme: workerTheme(Locale(language)),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: ReceivingQueueScreen(
              repository: repository,
              warehouseName: 'Test Warehouse',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(
          tester.element(find.byType(ReceivingQueueScreen)),
        );
        expect(find.text(s.receivingQueue), findsOneWidget);
        expect(find.text(s.receivingAllRecords), findsOneWidget);
        expect(find.text(s.receivingRecordCount(4)), findsOneWidget);
        Future<void> filters() async {
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(const ValueKey('receiving-queue-filter')),
          );
          await tester.pumpAndSettle();
        }

        Future<void> choose(String value) async {
          final target = find.byKey(ValueKey('receiving-filter-$value'));
          await tester.scrollUntilVisible(
            target,
            100,
            scrollable: find
                .descendant(
                  of: find.byType(BottomSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await Scrollable.ensureVisible(tester.element(target), alignment: .3);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await filters();
        expect(
          find.byKey(const ValueKey('receiving-filter-reset')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('receiving-filter-apply')),
          findsNothing,
        );
        expect(tester.getSize(find.byType(BottomSheet)).height, lessThan(700));
        await tester.tap(
          find.byTooltip(
            MaterialLocalizations.of(
              tester.element(find.byType(BottomSheet)),
            ).closeButtonTooltip,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(s.receivingRecordCount(4)), findsOneWidget);
        await filters();
        await choose('draft');
        expect(find.text(s.receivingRecordCount(1)), findsOneWidget);
        expect(find.text('Draft Supplier'), findsOneWidget);
        final search = find.byKey(const ValueKey('receiving-queue-search'));
        await tester.enterText(search, 'Ready Supplier');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(find.text(s.receivingRecordCount(0)), findsOneWidget);
        await filters();
        await choose('all');
        expect(find.text(s.receivingRecordCount(1)), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ReceivingOrderCard),
            matching: find.text('Ready Supplier'),
          ),
          findsOneWidget,
        );
        await tester.enterText(search, '');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(find.text(s.receivingRecordCount(4)), findsOneWidget);
        await filters();
        await choose('history');
        expect(find.text(s.receivingRecordCount(1)), findsOneWidget);
        expect(find.text('History Supplier'), findsOneWidget);
        expect(find.text(s.receivingQueueCompleted), findsOneWidget);
        await filters();
        await choose('pending');
        expect(find.text('Pending Supplier'), findsOneWidget);
        expect(find.text(s.receivingQueuePendingSync), findsOneWidget);
        expect(
          tester
              .widget<ReceivingOrderCard>(find.byType(ReceivingOrderCard))
              .receivedCartons,
          2,
        );
        await filters();
        await choose('todo');
        expect(
          find.descendant(
            of: find.byType(ReceivingOrderCard),
            matching: find.text('Ready Supplier'),
          ),
          findsOneWidget,
        );
        expect(find.text(s.receivingRecordCount(1)), findsOneWidget);
        await Scrollable.ensureVisible(
          tester.element(find.byType(ReceivingOrderCard)),
          alignment: .2,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(ReceivingOrderCard));
        await tester.pumpAndSettle();
        expect(find.byType(ReceiptDraftScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('cached all records remain visible when refresh fails', (
    tester,
  ) async {
    final repository = _Repository(mixed(), fail: true);
    addTearDown(repository.sync.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: ReceivingQueueScreen(
          repository: repository,
          warehouseName: 'Test Warehouse',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = WorkerStrings.of(
      tester.element(find.byType(ReceivingQueueScreen)),
    );
    expect(find.text(s.cachedQueue), findsOneWidget);
    expect(find.text(s.receivingRecordCount(4)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Repository implements ReceivingRepository {
  _Repository(this.data, {this.fail = false});
  final CachedReceiving data;
  final bool fail;
  @override
  final _Sync sync = _Sync();
  @override
  bool get active => true;
  @override
  Future<CachedReceiving> read() async => data;
  @override
  Future<void> refresh(bool Function() isOpen) async {
    if (fail) throw StateError('offline');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync extends ChangeNotifier implements ReceiptSyncController {
  @override
  bool get busy => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
