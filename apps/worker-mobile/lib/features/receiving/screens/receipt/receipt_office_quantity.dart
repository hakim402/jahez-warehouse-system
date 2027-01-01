import 'package:flutter/material.dart';
import '../../../../api/worker_order.dart';
import '../../../../l10n/generated/worker_strings.dart';

/// Original office quantity is reference data, never the worker's actual count.
class ReceiptOfficeQuantity extends StatelessWidget {
  const ReceiptOfficeQuantity({super.key, required this.line});
  final WorkerOrderLine line;
  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final original = line.orderedCartons;
    return Text(
      [
        original == null
            ? s.expectedCartons(line.remainingCartons)
            : s.receivingOfficeCartons(original),
        if (original != null && original != line.remainingCartons)
          s.receivingCartonsDue(line.remainingCartons),
      ].join(' · '),
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: const Color(0xFF65528B)),
    );
  }
}
