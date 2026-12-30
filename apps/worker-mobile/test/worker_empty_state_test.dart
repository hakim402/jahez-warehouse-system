import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/worker_empty_state.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('page artwork and actions fit narrow large text in $language', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final illustration in WorkerEmptyIllustration.values) {
        var acted = false;
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(language),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkerEmptyState(
                  title: 'لا توجد بيانات بعد · 暂无数据',
                  message: 'The next update will appear here.',
                  illustration: illustration,
                  actionLabel: 'Try again',
                  onAction: () => acted = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final image = tester.widget<Image>(find.byType(Image));
        expect((image.image as ResizeImage).imageProvider, isA<AssetImage>());
        expect(
          ((image.image as ResizeImage).imageProvider as AssetImage).assetName,
          illustration.asset,
        );
        await tester.ensureVisible(find.text('Try again'));
        await tester.tap(find.text('Try again'));
        expect(acted, isTrue);
        expect(tester.takeException(), isNull);
      }
    });
  }

  testWidgets('illustration floats and stops for reduced motion', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WorkerEmptyState(
            title: 'No stock',
            illustration: WorkerEmptyIllustration.stock,
          ),
        ),
      ),
    );
    final transform = find
        .descendant(
          of: find.descendant(
            of: find.byType(WorkerEmptyState),
            matching: find.byType(AnimatedBuilder),
          ),
          matching: find.byType(Transform),
        )
        .first;
    final before = tester.widget<Transform>(transform).transform.clone();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Transform>(transform).transform, isNot(before));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();
    final stopped = tester.widget<Transform>(transform).transform.clone();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<Transform>(transform).transform, stopped);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
