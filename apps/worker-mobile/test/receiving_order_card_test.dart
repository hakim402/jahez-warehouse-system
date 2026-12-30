import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receiving_order_card.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/product_thumbnail.dart';

import 'fixtures/receiving_order.dart';

Future<void> showCard(
  WidgetTester tester,
  WorkerOrder order, {
  String language = 'en',
  double scale = 1,
  VoidCallback? onTap,
  String? localStatus,
}) async {
  await tester.binding.setSurfaceSize(const Size(320, 740));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final locale = Locale(language);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: workerTheme(locale),
      localizationsDelegates: WorkerStrings.localizationsDelegates,
      supportedLocales: WorkerStrings.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: ReceivingOrderCard(
            order: order,
            selected: false,
            localStatus: localStatus,
            onTap: onTap ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language compact card fits 320px at ${scale}x with long data',
        (tester) async {
          final data = fixtureOrder().toJson();
          data['supplier'] = {
            'name': 'Synthetic supplier with a long warehouse name',
            'nameCn': '名称较长的示例供应商',
          };
          data['customer'] = {'shippingMark': 'LONG-MARK-324BE-CHINA'};
          data['remainingCartons'] = 2147483647;
          data['expectedCartons'] = 2147483647;
          data['lines'] = [
            {
              'id': 'line-one',
              'remainingCartons': 2147483647,
              'product': {
                'nameEn': 'Washing machine with a long product name',
                'nameAr': 'غسالة ملابس باسم منتج طويل لاختبار العرض',
                'nameCn': '用于测试长名称显示效果的洗衣机',
                'modelNo': 'RS45-LONG-MODEL',
              },
            },
          ];
          await showCard(
            tester,
            WorkerOrder.fromJson(data),
            language: language,
            scale: scale,
          );
          final s = WorkerStrings.of(
            tester.element(find.byType(ReceivingOrderCard)),
          );
          await tester.ensureVisible(find.text(s.receivingReceiveGoods));
          await tester.pumpAndSettle();
          expect(find.text(s.readyOrder), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'preserves partial, held, released, draft and multiple-product context',
    (tester) async {
      final data = fixtureOrder().toJson();
      data['status'] = 'partly_received';
      data['remainingCartons'] = 12;
      data['expectedCartons'] = 20;
      data['lines'] = [
        {
          'id': 'first',
          'remainingCartons': 8,
          'pendingCartons': 3,
          'approvedCartons': 4,
          'product': {'nameEn': 'Washing machine', 'modelNo': 'RS45'},
        },
        {
          'id': 'second',
          'remainingCartons': 4,
          'product': {'nameEn': 'Refrigerator'},
        },
      ];
      await showCard(
        tester,
        WorkerOrder.fromJson(data),
        localStatus: 'Saved draft',
      );
      final s = WorkerStrings.of(
        tester.element(find.byType(ReceivingOrderCard)),
      );
      expect(find.text('Washing machine'), findsOneWidget);
      expect(find.text(s.receivingMoreProducts(1)), findsOneWidget);
      expect(find.text(s.partlyReceived), findsOneWidget);
      expect(
        find.text('${s.heldStock} · ${s.dispatchCartons(3)}'),
        findsOneWidget,
      );
      expect(
        find.text('${s.releasedStock} · ${s.dispatchCartons(4)}'),
        findsOneWidget,
      );
      expect(find.text('Saved draft'), findsOneWidget);
      expect(find.text(s.receivingProgress(8, 20)), findsOneWidget);
      expect(
        tester
            .widget<ProductThumbnail>(find.byType(ProductThumbnail))
            .reference,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('card and Receive goods action each open the same order once', (
    tester,
  ) async {
    var opened = 0;
    await showCard(tester, fixtureOrder(), onTap: () => opened++);
    final s = WorkerStrings.of(tester.element(find.byType(ReceivingOrderCard)));
    await tester.tap(find.text(s.receivingReceiveGoods));
    expect(opened, 1);
    await tester.tap(find.text('Paper boxes'));
    expect(opened, 2);
    expect(
      tester.getTopLeft(find.text('Paper boxes')).dy,
      lessThan(tester.getTopLeft(find.text('Synthetic Supplier')).dy),
    );
  });
}
