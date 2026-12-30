import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/shared/widgets/worker_empty_scroll_view.dart';
import 'package:worker_mobile/shared/widgets/worker_empty_state.dart';

void main() {
  testWidgets('centers the whole group in the space below the controls', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WorkerEmptyScrollView(
            emptyState: WorkerEmptyState(
              title: 'No stock',
              message: 'Try another search.',
              illustration: WorkerEmptyIllustration.stock,
            ),
            children: [SizedBox(height: 120)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final group = find.descendant(
      of: find.byType(WorkerEmptyState),
      matching: find.byType(Column),
    );
    final center = tester.getCenter(group);
    expect(center.dx, closeTo(160, .5));
    expect(center.dy, closeTo(120 + (640 - 120) / 2, .5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('small remaining space still scrolls to the action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var acted = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: WorkerEmptyScrollView(
            emptyState: WorkerEmptyState(
              title: 'No matching stock',
              message: 'Try another search or clear your filters.',
              illustration: WorkerEmptyIllustration.stock,
              actionLabel: 'Clear filters',
              onAction: () => acted = true,
            ),
            children: const [SizedBox(height: 260)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Clear filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear filters'));
    expect(acted, isTrue);
    expect(tester.takeException(), isNull);
  });
}
