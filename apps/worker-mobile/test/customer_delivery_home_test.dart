import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_sync.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/customer_delivery/customer_delivery_screen.dart';
import 'package:worker_mobile/features/receiving/receiving_repository.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/customer_delivery.dart';
import 'package:worker_mobile/offline/receipt_sync_controller.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/shared/widgets/worker_workflow.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x uses current approval without mutating acknowledgment',
        (tester) async {
          final repo = _Repository();
          addTearDown(repo.sync.dispose);
          await _open(tester, repo, language: language, scale: scale);
          final s = WorkerStrings.of(
            tester.element(find.byType(CustomerDeliveryHome)),
          );
          Finder card(String reference) => find
              .ancestor(
                of: find.text(reference),
                matching: find.byType(WorkflowPanel),
              )
              .first;
          Future<void> show(Finder finder) async {
            for (var i = 0; finder.evaluate().isEmpty && i < 40; i++) {
              await tester.drag(
                find.byType(Scrollable).first,
                const Offset(0, -120),
              );
              await tester.pumpAndSettle();
            }
            expect(finder, findsWidgets);
            await tester.ensureVisible(finder.first);
            await tester.pumpAndSettle();
          }

          await show(find.text('RCPT-approved'));
          expect(
            find.descendant(
              of: card('RCPT-approved'),
              matching: find.text(s.deliveryApprovedLabel),
            ),
            findsOneWidget,
          );
          await show(find.text('RCPT-held'));
          expect(
            find.descendant(
              of: card('RCPT-held'),
              matching: find.text(s.deliveryHeldLabel),
            ),
            findsOneWidget,
          );
          await show(find.text('LOCAL-QUEUED'));
          expect(
            find.descendant(
              of: card('LOCAL-QUEUED'),
              matching: find.text(s.deliveryQueued),
            ),
            findsOneWidget,
          );
          expect(repo.sync.receipts.first.acknowledgment!.stockState, 'held');
          expect(repo.sync.reads, 2); // Queued goods have no receipt to fetch.
          repo.sync.offline = true;
          repo.sync.notifyListeners();
          await tester.pumpAndSettle();
          // A failed refresh retains the status already verified on this page.
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 500),
          );
          await tester.pumpAndSettle();
          await show(find.text('RCPT-approved'));
          expect(
            find.descendant(
              of: card('RCPT-approved'),
              matching: find.text(s.deliveryApprovedLabel),
            ),
            findsOneWidget,
          );
          expect(
            find.widgetWithText(FilledButton, s.deliveryNew).hitTestable(),
            findsOneWidget,
          );
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          final delete = find.byTooltip(s.deliveryDeleteDraft);
          await show(delete);
          await Scrollable.ensureVisible(
            tester.element(delete),
            alignment: 0.5,
          );
          await tester.pumpAndSettle();
          await tester.tap(delete);
          await tester.pumpAndSettle();
          expect(find.text(s.deliveryDeleteDraftHelp), findsOneWidget);
          await tester.tap(
            find.widgetWithText(
              TextButton,
              MaterialLocalizations.of(
                tester.element(find.byType(AlertDialog)),
              ).cancelButtonLabel,
            ),
          );
          await tester.pumpAndSettle();
          expect(repo.deleted, 0);
          expect(delete, findsOneWidget);
          await tester.tap(delete);
          await tester.pumpAndSettle();
          await tester.tap(
            find.widgetWithText(TextButton, s.deliveryDeleteDraft),
          );
          await tester.pumpAndSettle();
          expect(repo.deleted, 1);
          expect(delete, findsNothing);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'sync updates refresh approval counts and late results respect inactive scope',
    (tester) async {
      final repo = _Repository();
      addTearDown(repo.sync.dispose);
      repo.sync.release = false;
      await _open(tester, repo);
      final s = WorkerStrings.of(
        tester.element(find.byType(CustomerDeliveryHome)),
      );
      Finder total(String label, String count) => find.descendant(
        of: find
            .ancestor(
              of: find.text(label).first,
              matching: find.byType(WorkflowPanel),
            )
            .first,
        matching: find.text(count),
      );
      expect(total(s.deliveryHeldLabel, '2'), findsOneWidget);
      expect(total(s.deliveryApprovedLabel, '0'), findsOneWidget);
      repo.sync.release = true;
      repo.sync.notifyListeners();
      await tester.pumpAndSettle();
      expect(total(s.deliveryHeldLabel, '1'), findsOneWidget);
      expect(total(s.deliveryApprovedLabel, '1'), findsOneWidget);
      repo.sync.pending = Completer<ReceiptAcknowledgment?>();
      repo.sync.notifyListeners();
      await tester.pump();
      repo.active = false;
      repo.sync.notifyListeners();
      await tester.pump();
      repo.sync.pending!.complete(_ack('approved', 'released'));
      await tester.pumpAndSettle();
      expect(find.text('RCPT-approved'), findsNothing);
      expect(total(s.deliveryApprovedLabel, '0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _open(
  WidgetTester tester,
  _Repository repo, {
  String language = 'en',
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(const Size(320, 740));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(language),
      theme: workerTheme(Locale(language)),
      supportedLocales: WorkerStrings.supportedLocales,
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: CustomerDeliveryHome(
        repository: repo,
        photos: null,
        drafts: [CustomerDelivery.create()],
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ReceiptAcknowledgment _ack(String id, String state) =>
    ReceiptAcknowledgment.fromJson({
      'id': id,
      'receiptNo': 'RCPT-$id',
      'source': 'customer_delivery',
      'warehouseId': 'warehouse',
      'orderId': null,
      'stockState': state,
      'findings': [],
      'lines': [],
    });

LocalReceipt _receipt(String id, {bool queued = false}) {
  final draft = CustomerDelivery.create();
  draft.data['proposedCustomerName'] = 'Customer $id';
  draft.lines.add({
    ...CustomerDelivery.newLine(),
    'description': 'Fixture goods',
    'cartons': 2,
    'cbmBasis': 'row_total',
    'cbmValue': 1.2,
  });
  final payload = draft.payload('warehouse');
  payload['clientOperationId'] = id;
  return LocalReceipt(
    draft.historyOrder,
    payload,
    acknowledgment: queued ? null : _ack(id, 'held'),
  );
}

class _Repository implements ReceivingRepository {
  int deleted = 0;
  @override
  Future<bool> deleteCustomerDraft(String id) async {
    deleted++;
    return true;
  }

  @override
  bool active = true;
  @override
  final _Sync sync = _Sync();
  @override
  String get warehouseName => 'Fixture warehouse';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync extends ChangeNotifier implements ReceiptSyncController {
  final receipts = [
    _receipt('approved'),
    _receipt('held'),
    _receipt('queued', queued: true),
  ];
  bool release = true, offline = false;
  int reads = 0;
  Completer<ReceiptAcknowledgment?>? pending;
  @override
  Future<List<LocalReceipt>> history() async => receipts;
  @override
  Future<ReceiptAcknowledgment?> currentReceipt(
    ReceiptAcknowledgment ack,
  ) async {
    reads++;
    if (offline) throw StateError('Offline');
    if (pending != null) return pending!.future;
    return _ack(ack.id, ack.id == 'approved' && release ? 'released' : 'held');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
