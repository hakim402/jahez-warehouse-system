import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/dispatch.dart';
import 'package:worker_mobile/api/worker_api.dart';
import 'package:worker_mobile/features/dispatch/dispatch_repository.dart';
import 'package:worker_mobile/features/dispatch/dispatch_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/dispatch_store.dart';

void main() {
  testWidgets(
    'saves offline, edits a shortage and opens the official packing list',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _DispatchFixture();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: DispatchScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Showing stock saved on this device.'), findsOneWidget);

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TEST-MARK').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add one carton'));
      await tester.pump();
      await tester.tap(find.byTooltip('Add one carton'));
      await tester.tap(find.text('Save draft'));
      await tester.pumpAndSettle();
      expect(repository.saved?.cartons, 2);
      expect(repository.confirmations, isEmpty);

      repository.online = true;
      await tester.tap(find.text('Review dispatch'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm dispatch'));
      await tester.pumpAndSettle();
      expect(find.text('Stock changed'), findsOneWidget);
      expect(find.textContaining('1 carton short'), findsOneWidget);
      await tester.tap(find.text('Edit selection'));
      await tester.pumpAndSettle();
      expect(find.text('1 available'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove one carton'));
      await tester.pump();
      await tester.tap(find.text('Review dispatch'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm dispatch'));
      await tester.pumpAndSettle();
      expect(repository.confirmations, [2, 1]);
      expect(find.text('Packing list'), findsOneWidget);
      expect(find.text('DSP-000024'), findsOneWidget);
    },
  );
}

class _DispatchFixture implements DispatchRepository {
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
