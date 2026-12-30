import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/app/worker_theme.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/known_product_search_screen.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

const rows = <Map<String, Object?>>[
  {'id': 'one', 'nameEn': 'this is good', 'modelNo': '4jlgo'},
  {'id': 'two', 'nameEn': 'Washing Machine', 'modelNo': 'G1200'},
  {'id': 'three', 'nameEn': 'washing machine', 'modelNo': 'M232'},
];

Widget app(Widget home, {String language = 'en', double scale = 1}) =>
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
      home: home,
    );

void main() {
  for (final language in ['en', 'ar', 'zh']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$language ${scale}x searches, clears and returns the exact selected product',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          Map<String, Object?>? selected;
          final queries = <String>[];
          await tester.pumpWidget(
            app(
              Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async =>
                        selected = await Navigator.push<Map<String, Object?>>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => KnownProductSearchScreen(
                              rows: rows,
                              search: (query) async {
                                queries.add(query);
                                return rows
                                    .where((row) => row['modelNo'] == query)
                                    .toList();
                              },
                            ),
                          ),
                        ),
                    child: const Text('Open'),
                  ),
                ),
              ),
              language: language,
              scale: scale,
            ),
          );
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          final s = WorkerStrings.of(
            tester.element(find.byType(KnownProductSearchScreen)),
          );
          final query = find.byKey(const ValueKey('known-product-query'));
          await tester.enterText(query, 'G1200');
          await tester.pumpAndSettle();
          expect(queries, ['G1200']);
          expect(find.text(s.receivingModel('G1200')), findsOneWidget);
          expect(find.text('this is good'), findsNothing);
          await tester.tap(find.byTooltip(s.catalogClearSearch));
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(query).controller!.text, isEmpty);
          final product = find.text('Washing Machine');
          await tester.scrollUntilVisible(
            product,
            120,
            scrollable: find
                .descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          await tester.tap(product);
          await tester.pumpAndSettle();
          expect(selected, same(rows[1]));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('latest query wins even if an older request completes later', (
    tester,
  ) async {
    final requests = <String, Completer<List<Map<String, Object?>>>>{};
    await tester.pumpWidget(
      app(
        KnownProductSearchScreen(
          rows: rows,
          search: (query) => (requests[query] = Completer()).future,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final query = find.byKey(const ValueKey('known-product-query'));
    await tester.enterText(query, 'old');
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.enterText(query, 'new');
    await tester.pump();
    requests['new']!.complete([rows[2]]);
    await tester.pumpAndSettle();
    expect(find.text('washing machine'), findsOneWidget);
    requests['old']!.complete([rows[0]]);
    await tester.pumpAndSettle();
    expect(find.text('this is good'), findsNothing);
    expect(find.text('washing machine'), findsOneWidget);
  });

  testWidgets('empty and failed searches recover when cleared', (tester) async {
    await tester.pumpWidget(
      app(
        KnownProductSearchScreen(
          rows: rows,
          search: (query) async {
            if (query == 'failed') throw StateError('offline');
            return [];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final s = WorkerStrings.of(
      tester.element(find.byType(KnownProductSearchScreen)),
    );
    final query = find.byKey(const ValueKey('known-product-query'));
    await tester.enterText(query, 'none');
    await tester.pumpAndSettle();
    expect(find.text(s.emptyCatalogTitle), findsOneWidget);
    await tester.enterText(query, 'failed');
    await tester.pumpAndSettle();
    expect(find.text(s.catalogUnavailable), findsOneWidget);
    await tester.tap(find.byTooltip(s.catalogClearSearch));
    await tester.pumpAndSettle();
    expect(find.text('this is good'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
