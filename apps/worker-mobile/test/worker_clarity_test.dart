import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/pending_work_counts.dart';
import 'package:worker_mobile/shared/widgets/worker_help_sheet.dart';

void main() {
  test(
    'pending work includes replies and notes without turning a failed count into zero',
    () async {
      final work = await PendingWorkCounts.read(
        receipts: () async => 2,
        replies: () async => 3,
        photos: () async => 4,
        notes: () async => 1,
      );
      expect(work.attachments, 5);
      expect(work.total, 10);
      final failed = await PendingWorkCounts.read(
        receipts: () async => 2,
        photos: () async => throw StateError('local failure'),
      );
      expect(failed.receipts, 2);
      expect(failed.replies, 0);
      expect(failed.attachments, isNull);
      expect(failed.total, isNull);
    },
  );
  for (final lang in ['en', 'ar', 'zh']) {
    testWidgets(
      '$lang help shows installed metadata and copies only safe support details',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const info = MethodChannel('online.jahez.worker/app-info');
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          info,
          (call) async => {'version': '0.1.0', 'build': '2027010101'},
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            info,
            null,
          ),
        );
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: workerTheme(Locale(lang)),
            locale: Locale(lang),
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => openWorkerHelp(
                    context,
                    warehouse: 'Test warehouse',
                    lastChecked: () async => DateTime(2027, 1, 1, 12),
                    connected: false,
                  ),
                  child: const Text('Help'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Help'));
        await tester.pumpAndSettle();
        final s = WorkerStrings.of(tester.element(find.byType(BottomSheet)));
        expect(find.text('0.1.0 (2027010101)'), findsOneWidget);
        await tester.ensureVisible(find.text(s.workerCopySupport));
        await tester.tap(find.text(s.workerCopySupport));
        await tester.pumpAndSettle();
        expect(copied, contains('Test warehouse'));
        expect(copied, contains('SYNC-CONNECTION-FAILED'));
        expect(copied, contains('2027010101'));
        expect(copied, isNot(contains('accessToken')));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
