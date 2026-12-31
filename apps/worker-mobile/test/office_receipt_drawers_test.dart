import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/receipt_evidence.dart';
import 'package:worker_mobile/api/worker_review.dart';
import 'package:worker_mobile/features/office_requests/office_detail_link.dart';
import 'package:worker_mobile/features/office_requests/office_receipt_drawers.dart';
import 'package:worker_mobile/features/photos/receipt_photo_controller.dart';
import 'package:worker_mobile/features/photos/receipt_photo_evidence.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    testWidgets('$language shared drawers preserve scoped data and dismissal', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final photos = _Photos();
      addTearDown(photos.dispose);
      final review = WorkerReview({
        'id': 'review',
        'warehouseId': 'warehouse',
        'receiptId': 'receipt',
        'orderId': null,
        'workerId': 'worker',
        'revision': 2,
        'status': 'returned',
        'expectedLines': [],
        'actualRevisions': [],
        'issues': [],
        'history': [],
      });
      final events = <ReviewJson>[
        for (var i = 0; i < 4; i++)
          {
            'action': i == 2 ? 'returned' : 'viewed',
            'actorId': 'office',
            'actorName': 'Jahez Office',
            'revision': i == 3 ? 1 : 2,
            'createdAt': '2026-12-31T16:58:00Z',
          },
      ];
      final manifest = ReceiptEvidenceManifest(
        receiptId: 'receipt',
        entries: [
          for (final id in ['line', 'excluded'])
            RemoteEvidenceEntry(
              id: id,
              uploadId: id,
              purpose: 'carton_label',
              entityType: 'receipt_line',
              entityId: id,
              contentType: 'image/jpeg',
              createdAt: null,
            ),
        ],
        issues: [],
        supplierPaperworkUploaded: false,
        syncedAt: DateTime.utc(2027),
      );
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
            body: Builder(
              builder: (context) {
                final s = WorkerStrings.of(context);
                return Column(
                  children: [
                    OfficeDetailLink(
                      icon: Icons.photo_library_outlined,
                      title: s.receiptPhotos,
                      subtitle: 'RCPT-005',
                      body: RemoteEvidenceWrap(
                        controller: photos,
                        manifest: manifest,
                        receiptLineIds: const {'line'},
                        entryScopeLabels: const {'line': 'Row 1 of 1'},
                        showHeading: false,
                        rows: true,
                      ),
                    ),
                    OfficeDetailLink(
                      icon: Icons.straighten,
                      title: s.reviewObservedValues,
                      subtitle: 'RCPT-005',
                      body: const ReceiptObservedValues(
                        lines: [
                          {
                            'observedName': 'Sample goods',
                            'modelNo': 'R5fe',
                            'totalUnits': 2,
                            'unitsPerCarton': 1,
                            'lengthCm': 100,
                            'widthCm': 1500,
                            'heightCm': 80,
                            'weightKg': 80,
                            'condition': 'good',
                            'observation': 'Keep this note',
                          },
                        ],
                      ),
                    ),
                    OfficeDetailLink(
                      icon: Icons.history,
                      title: s.officeHistory,
                      subtitle: 'RCPT-005',
                      body: ReceiptActionTimeline(
                        review: review,
                        events: events,
                        actionLabel: (s, e) => e['action'] == 'returned'
                            ? s.officeReturnedAction
                            : s.officeOpenedIssue,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(OfficeDetailLink).first);
      final s = WorkerStrings.of(context);
      await tester.tap(find.text(s.receiptPhotos));
      await tester.pumpAndSettle();
      expect(photos.loaded, ['line']);
      expect(find.text('Row 1 of 1'), findsOneWidget);
      await tester.tap(find.text(s.receiptViewPhoto));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.done));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.reviewObservedValues));
      await tester.pumpAndSettle();
      expect(find.text('1500'), findsOneWidget);
      expect(find.text('Keep this note'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text(s.done));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.officeHistory));
      await tester.pumpAndSettle();
      expect(find.text(s.officeOpenedIssue), findsNWidgets(3));
      expect(find.text(s.officeReturnedAction), findsOneWidget);
      await tester.tap(
        find.byTooltip(MaterialLocalizations.of(context).closeButtonTooltip),
      );
      await tester.pumpAndSettle();
      expect(find.text(s.done), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

class _Photos extends ChangeNotifier implements ReceiptPhotoController {
  final loaded = <String>[];
  @override
  Future<Uint8List?> previewRemote(RemoteEvidenceEntry entry) async {
    loaded.add(entry.id);
    return base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNIaXADAAJ2ASsO52GHAAAAAElFTkSuQmCC',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
