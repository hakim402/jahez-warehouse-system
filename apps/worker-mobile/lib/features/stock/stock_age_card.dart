import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../api/stock_age.dart';
import '../../l10n/generated/worker_strings.dart';
import 'stock_record_card.dart';

class StockAgeCard extends StatelessWidget {
  const StockAgeCard({super.key, required this.lot});

  final StockAgeLot lot;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final locale = Localizations.localeOf(context);
    final received = lot.receivedAt;
    return StockRecordCard(
      title: lot.nameFor(locale.languageCode) ?? strings.stockItem,
      photoUrl: lot.photoUrl,
      metadata: {lot.customerLabel, lot.supplierAndBrand}.nonNulls,
      cartons: lot.cartons,
      pieces: lot.qty,
      cbm: lot.cbm,
      receipt: [
        ?lot.receiptNo,
        if (received != null)
          strings.stockAgeReceived(
            DateFormat.yMMMd(locale.toString()).format(received.toLocal()),
          ),
      ].join(' · '),
      age: lot.daysInStorage,
    );
  }
}
