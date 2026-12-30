import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/photos/receipt_photo_evidence.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/check_goods_widgets.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_draft_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/offline/receiving_receipt.dart';
import 'package:worker_mobile/offline/worker_database.dart';

import 'fixtures/receiving_order.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language Check goods at ${scale}x keeps quantities, photos and fixed actions usable',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final data = fixtureOrder().toJson();
          data['expectedCartons'] = 6;
          data['remainingCartons'] = 6;
          final first = (data['lines'] as List).single;
          data['lines'] = [
            first,
            {
              'id': 'second',
              'remainingCartons': 2,
              'product': {'nameEn': 'Paper bags', 'modelNo': 'PB-02'},
            },
          ];
          final order = WorkerOrder.fromJson(data);
          var draft = ReceiptDraft('draft', order, {
            'line-one': 4,
            'second': 2,
          });
          final photos = _Photos();
          addTearDown(photos.dispose);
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
              home: ReceiptDraftScreen(
                embedded: false,
                order: order,
                draft: draft,
                confirmed: null,
                photos: photos,
                onSave: (line, count) async => draft = ReceiptDraft(
                  draft.id,
                  order,
                  {...draft.cartons, line.id: count},
                  details: draft.details,
                ),
                onSaveDetails: (line, details) async => draft,
                onConfirm: () async => null,
                onDone: () {},
                onSaveUnexpected: (items) async => draft,
              ),
            ),
          );
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(ReceiptDraftScreen)),
          );
          await tester.scrollUntilVisible(
            find.byTooltip(s.increaseCartons),
            120,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip(s.increaseCartons));
          await tester.pumpAndSettle();
          expect(draft.cartons['line-one'], 5);
          expect(find.text(s.checkExtraCartons(1)), findsOneWidget);
          final next = find.widgetWithText(FilledButton, s.nextItem);
          expect(next.hitTestable(), findsOneWidget);
          expect(tester.widget<FilledButton>(next).onPressed, isNotNull);
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(FilledButton, s.photosAndConfirm),
            findsOneWidget,
          );
          await tester.scrollUntilVisible(find.text('Paper bags'), 120);
          await tester.pumpAndSettle();
          expect(find.text('Paper bags'), findsOneWidget);
          final back = find.widgetWithText(
            TextButton,
            MaterialLocalizations.of(
              tester.element(find.byType(ReceiptDraftScreen)),
            ).backButtonTooltip,
          );
          await tester.tap(back);
          await tester.pumpAndSettle();
          expect(draft.cartons['line-one'], 5);
          await tester.scrollUntilVisible(find.text(s.reportProblem), 120);
          expect(
            tester.getTopLeft(find.byType(ReceiptPhotoEvidence)).dy,
            lessThan(tester.getTopLeft(find.text(s.reportProblem)).dy),
          );
          await tester.ensureVisible(find.text(s.linePhotos));
          await tester.pumpAndSettle();
          await tester.tap(find.text(s.linePhotos));
          await tester.pumpAndSettle();
          expect(find.text(s.photoLibrary), findsOneWidget);
          Navigator.of(tester.element(find.text(s.photoLibrary))).pop();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('zero cartons preserves the guard on measurements and problems', (
    tester,
  ) async {
    final order = fixtureOrder();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: ReceiptDraftScreen(
            order: order,
            draft: ReceiptDraft('draft', order, {'line-one': 0}),
            confirmed: null,
            onSave: (_, _) async => null,
            onSaveDetails: (_, _) async => null,
            onConfirm: () async => null,
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = WorkerStrings.of(tester.element(find.byType(ReceiptDraftScreen)));
    final rows = tester.widgetList<CheckGoodsDetailRow>(
      find.byType(CheckGoodsDetailRow),
    );
    expect(
      rows.singleWhere((row) => row.title == s.sizeAndWeight).onTap,
      isNull,
    );
    expect(
      rows.singleWhere((row) => row.title == s.reportProblem).onTap,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });
}

class _Photos extends ChangeNotifier implements ReceiptPhotoController {
  @override
  Future<List<ReceiptPhoto>> list({
    String? operationId,
    String? orderId,
  }) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
