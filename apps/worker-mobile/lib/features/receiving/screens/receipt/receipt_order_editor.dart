import 'package:flutter/material.dart';

import '../../../../api/worker_order.dart';
import '../../../../offline/receiving_store.dart';
import '../../../photos/receipt_photo_controller.dart';
import '../../receiving_repository.dart';
import 'receipt_draft_screen.dart';

class ReceiptOrderEditor extends StatelessWidget {
  const ReceiptOrderEditor({
    super.key,
    required this.order,
    required this.data,
    required this.repository,
    required this.onDone,
    this.photos,
    this.onOpenOffice,
    this.onChanged,
    this.embedded = false,
  });

  final WorkerOrder order;
  final CachedReceiving data;
  final ReceivingRepository repository;
  final VoidCallback onDone;
  final ReceiptPhotoController? photos;
  final VoidCallback? onOpenOffice;
  final Future<void> Function()? onChanged;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final draft = data.drafts[order.id];
    final activeOrder = draft?.order ?? order;
    return ReceiptDraftScreen(
      order: activeOrder,
      draft: draft,
      confirmed: data.receipts[order.id],
      sync: repository.sync,
      photos: photos,
      onOpenOffice: onOpenOffice,
      embedded: embedded,
      onDone: onDone,
      onSave: (line, cartons) async {
        final saved = await repository.saveCartons(activeOrder, line, cartons);
        if (saved != null) await onChanged?.call();
        return saved;
      },
      onSaveDetails: (line, details) async {
        final saved = await repository.saveDetails(activeOrder, line, details);
        if (saved != null) await onChanged?.call();
        return saved;
      },
      onSaveNote: (note) => repository.saveNote(activeOrder, note),
      catalog: repository.catalog,
      onSaveUnexpected: (items) =>
          repository.saveUnexpected(activeOrder, items),
      onConfirm: () async {
        final receipt = await repository.confirm(activeOrder);
        if (receipt != null) await onChanged?.call();
        return receipt;
      },
    );
  }
}
