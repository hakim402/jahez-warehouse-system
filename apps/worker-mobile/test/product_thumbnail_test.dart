import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/dispatch.dart';
import 'package:worker_mobile/api/product_photo.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/app/session/session_controller.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';
import 'package:worker_mobile/shared/widgets/product_thumbnail.dart';

import 'fixtures/receiving_order.dart';

final _digest = List.filled(64, 'a').join();
final _reference = catalogPhotoPrefix + _digest;
final _imageBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
  ),
);

class _PhotoSession extends Fake implements SessionController {
  String? scope = 'first-session';
  final replies = <Completer<Uint8List>>[];
  final requests = <(String, String)>[];

  @override
  String? get receivingScope => scope;

  @override
  Future<Uint8List> catalogPhotoContent(
    String scope,
    String digest, {
    bool catalog = false,
  }) {
    requests.add((scope, digest));
    final reply = Completer<Uint8List>();
    replies.add(reply);
    return reply.future;
  }
}

void main() {
  test(
    'validates photo references and retains them in offline-safe models',
    () {
      expect(productPhotoReference(_reference), _reference);
      expect(
        productPhotoReference('https://catalog.example/item.jpg'),
        isNotNull,
      );
      for (final invalid in [
        '/api/v1/products/photos/../admin',
        '//other.example/photo',
        'http://catalog.example/item.jpg',
        'https://name@catalog.example/photo',
      ]) {
        expect(productPhotoReference(invalid), isNull);
      }
      final order = fixtureOrder().toJson();
      final line = (order['lines'] as List).first as Map<String, Object?>;
      (line['product'] as Map<String, Object?>)['photoUrl'] = _reference;
      expect(WorkerOrder.fromJson(order).lines.single.photoUrl, _reference);
      expect(
        WorkerOrder.fromJson(
          WorkerOrder.fromJson(order).toJson(),
        ).lines.single.photoUrl,
        _reference,
      );
      final stock = WorkerStock.fromJson({
        'cartons': 2,
        'product': {'nameEn': 'Part', 'photoUrl': _reference},
      });
      expect(WorkerStock.fromJson(stock.toJson()).photoUrl, _reference);
      expect(WorkerStock.fromJson({'cartons': 2}).photoUrl, isNull);
    },
  );

  testWidgets(
    'uses warehouse session and falls back after missing or stale photos',
    (tester) async {
      final session = _PhotoSession();
      Future<void> show(String? reference) => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: WorkerStrings.localizationsDelegates,
          supportedLocales: WorkerStrings.supportedLocales,
          home: ProductPhotoScope(
            session: session,
            scope: session.scope,
            child: Scaffold(
              body: ProductThumbnail(
                reference: reference,
                size: 40,
                fallback: const Text('Product fallback'),
              ),
            ),
          ),
        ),
      );

      await show(null);
      expect(find.text('Product fallback'), findsOneWidget);
      expect(session.requests, isEmpty);
      await show(_reference);
      expect(session.requests, [('first-session', _digest)]);
      expect(find.text('Product fallback'), findsOneWidget);

      session.scope = 'second-session';
      await show(_reference);
      expect(session.requests.last, ('second-session', _digest));
      session.replies.first.complete(_imageBytes);
      await tester.pumpAndSettle();
      expect(find.text('Product fallback'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      session.replies.last.completeError(StateError('Unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('Product fallback'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await show(null);
      await show(_reference);
      session.replies.last.complete(_imageBytes);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      await show(null);
      expect(find.byType(Image), findsNothing);
    },
  );
}
