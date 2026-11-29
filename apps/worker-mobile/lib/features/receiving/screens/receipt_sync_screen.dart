import 'package:flutter/material.dart';

import '../../../app/worker_theme.dart';
import '../../../l10n/generated/worker_strings.dart';
import '../../../offline/receipt_sync_controller.dart';
import '../../../offline/receiving_receipt.dart';
import 'receipt/receipt_status_panel.dart';

class ReceiptSyncScreen extends StatelessWidget {
  const ReceiptSyncScreen({super.key, required this.sync});

  final ReceiptSyncController sync;

  Future<(List<LocalReceipt>, DateTime?)> _read() async =>
      (await sync.history(), await sync.lastChecked());

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(strings.syncAndUploads)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListenableBuilder(
              listenable: sync,
              builder: (context, _) => FutureBuilder(
                future: _read(),
                builder: (context, snapshot) {
                  final (receipts, checkedAt) =
                      snapshot.data ?? (<LocalReceipt>[], null);
                  final theme = Theme.of(context);
                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (checkedAt != null)
                        Text(
                          strings.receiptLastSync(
                            MaterialLocalizations.of(context).formatTimeOfDay(
                              TimeOfDay.fromDateTime(checkedAt.toLocal()),
                            ),
                          ),
                        ),
                      if (sync.busy) const LinearProgressIndicator(),
                      const SizedBox(height: 12),
                      Card(
                        color: JahezColors.lavender,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.receipt_long_outlined),
                              title: Text(
                                strings.receiptsTitle,
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                            if (snapshot.hasError)
                              ListTile(title: Text(strings.draftStorageError))
                            else if (receipts.isEmpty && snapshot.hasData)
                              ListTile(title: Text(strings.noReceiptSyncItems)),
                            for (final receipt in receipts)
                              ListTile(
                                leading: Icon(
                                  receipt.acknowledgment == null
                                      ? Icons.inventory_2_outlined
                                      : Icons.check_circle_outline,
                                ),
                                title: Text(
                                  receipt.acknowledgment?.number ??
                                      receipt.order.supplierFor(
                                        Localizations.localeOf(
                                          context,
                                        ).languageCode,
                                      ),
                                ),
                                subtitle: Text(receiptStatus(strings, receipt)),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _open(context, receipt),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: sync.busy
                            ? null
                            : () => sync.sync(refreshQueue: true),
                        child: Text(strings.syncNow),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, LocalReceipt receipt) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(WorkerStrings.of(context).receiptsTitle)),
          body: SafeArea(
            child: ReceiptStatusPanel(
              initialReceipt: receipt,
              sync: sync,
              onDone: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          ),
        ),
      ),
    );
  }
}
