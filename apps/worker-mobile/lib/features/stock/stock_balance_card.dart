import 'package:flutter/material.dart';

import '../../api/dispatch.dart';
import '../../l10n/generated/worker_strings.dart';
import 'stock_record_card.dart';

class StockBalanceCard extends StatelessWidget {
  const StockBalanceCard({super.key, required this.stock});

  final WorkerStock stock;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final language = Localizations.localeOf(context).languageCode;
    return StockRecordCard(
      title: stock.nameFor(language) ?? strings.stockItem,
      photoUrl: stock.photoUrl,
      metadata: {stock.customerLabel, stock.supplierAndBrand}.nonNulls,
      cartons: stock.cartons,
      cbm: stock.cbm,
    );
  }
}
