import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:worker_mobile/api/worker_order.dart';
import 'package:worker_mobile/features/receiving/screens/receipt/receipt_office_quantity.dart';
import 'package:worker_mobile/l10n/generated/worker_strings.dart';

void main() {
  testWidgets(
    'distinguishes the original office count from partial and legacy quantities',
    (tester) async {
      Future<WorkerStrings> show(Map<String, Object?> quantities) async {
        final line = WorkerOrderLine.fromJson({
          'id': 'line',
          'remainingCartons': 4,
          'product': {'nameEn': 'Boxes'},
          ...quantities,
        });
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: WorkerStrings.localizationsDelegates,
            supportedLocales: WorkerStrings.supportedLocales,
            home: Scaffold(body: ReceiptOfficeQuantity(line: line)),
          ),
        );
        return WorkerStrings.of(
          tester.element(find.byType(ReceiptOfficeQuantity)),
        );
      }

      var s = await show({'cartons': 10});
      expect(
        find.text(
          '${s.receivingOfficeCartons(10)} · ${s.receivingCartonsDue(4)}',
        ),
        findsOneWidget,
      );
      s = await show({'cartons': 4});
      expect(find.text(s.receivingOfficeCartons(4)), findsOneWidget);
      expect(find.textContaining(s.receivingCartonsDue(4)), findsNothing);
      s = await show({});
      expect(find.text(s.expectedCartons(4)), findsOneWidget);
      expect(find.textContaining('Office quantity'), findsNothing);
    },
  );
}
