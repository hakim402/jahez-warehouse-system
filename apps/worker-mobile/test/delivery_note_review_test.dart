import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/delivery_note_status.dart';
import 'package:worker_mobile/features/delivery_notes/delivery_note_review.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  testWidgets('retries extraction and opens only a still-ready order', (
    tester,
  ) async {
    var status = 'failed';
    var connected = true;
    var retakes = 0;
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: WorkerStrings.localizationsDelegates,
        supportedLocales: WorkerStrings.supportedLocales,
        home: Scaffold(
          body: DeliveryNoteReview(
            noteReference: 'QA-01',
            backLabel: 'Done',
            loadStatus: ({required extract}) async {
              if (!connected) throw StateError('offline');
              if (extract) status = 'queued';
              return DeliveryNoteStatus.fromJson(
                {
                  'fileId': 'file-a',
                  'warehouseId': 'yiwu',
                  'status': status,
                  'order': status == 'order_ready'
                      ? {'id': 'order-a', 'orderNo': 'PO-01'}
                      : null,
                },
                fileId: 'file-a',
                warehouseId: 'yiwu',
              );
            },
            onRetake: () => retakes++,
            onOpenOrder: (id) async {
              opened.add(id);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry extraction'));
    await tester.pumpAndSettle();
    expect(find.text('Reading the delivery note'), findsOneWidget);

    Future<void> refreshed() async {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    status = 'waiting_for_review';
    await refreshed();
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(find.text('Open order'), findsNothing);

    connected = false;
    await refreshed();
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(
      find.text('Couldn’t refresh the delivery-note status.'),
      findsOneWidget,
    );
    connected = true;
    status = 'order_ready';
    await refreshed();
    expect(find.text('PO-01'), findsOneWidget);
    await tester.tap(find.text('Open order'));
    await tester.pumpAndSettle();
    expect(opened, ['order-a']);

    status = 'retake_requested';
    await tester.tap(find.text('Open order'));
    await tester.pumpAndSettle();
    expect(opened, ['order-a']);
    expect(find.text('Photo needs a retake'), findsOneWidget);
    await tester.tap(find.text('Retake photo'));
    expect(retakes, 1);
    await tester.pumpWidget(const SizedBox());
  });
}
