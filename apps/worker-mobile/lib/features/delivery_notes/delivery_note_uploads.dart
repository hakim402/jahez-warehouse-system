import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import '../../shared/widgets/sync_upload_section.dart';
import 'delivery_note_controller.dart';

class DeliveryNoteUploads extends StatelessWidget {
  const DeliveryNoteUploads({
    super.key,
    required this.controller,
    this.onOpen,
    this.noteId,
    this.review,
    this.pending,
    this.backLabel,
    this.showEmptyMessage = false,
    this.pendingOnly = false,
    this.attentionOnly = false,
  });

  final DeliveryNoteController controller;
  final String? noteId;
  final ValueChanged<String>? onOpen;
  final Widget Function(DeliveryNote)? review;
  final Widget Function(DeliveryNote)? pending;
  final String? backLabel;
  final bool pendingOnly, attentionOnly;
  final bool showEmptyMessage;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => FutureBuilder(
        future: controller.list(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text(strings.deliveryNoteStorageError);
          final notes =
              snapshot.data?.where(
                (note) =>
                    (noteId == null || note.id == noteId) &&
                    (!pendingOnly || note.fileId == null) &&
                    (!attentionOnly ||
                        note.fileId == null &&
                            (!note.retryable || note.failureStatus != null)),
              ) ??
              [];
          if (noteId != null) {
            final note = notes.firstOrNull;
            if (note != null && note.fileId != null && review != null) {
              return review!(note);
            }
            if (note != null && pending != null) return pending!(note);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (note != null)
                  Card(color: JahezColors.lavender, child: _row(strings, note)),
                const Spacer(),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(backLabel ?? strings.done),
                ),
              ],
            );
          }
          if (notes.isEmpty) {
            return showEmptyMessage
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(strings.syncFilterEmpty),
                  )
                : const SizedBox.shrink();
          }
          return SyncUploadSection(
            title: strings.deliveryNotes,
            children: [for (final note in notes) _row(strings, note)],
          );
        },
      ),
    );
  }

  Widget _row(WorkerStrings strings, DeliveryNote note) {
    final uploaded = note.fileId != null;
    final uploading = controller.uploadingId == note.id;
    final status = uploaded
        ? strings.deliveryNoteUploaded
        : uploading
        ? strings.photoUploading
        : !note.retryable
        ? strings.deliveryNoteRejected
        : note.failureStatus != null
        ? strings.photoFailed
        : strings.photoWaitingUpload;
    if (noteId == null) {
      return SyncUploadRow(
        icon: Icons.description_outlined,
        title: strings.deliveryNoteReference(note.id.split('-').first),
        subtitle:
            !uploaded &&
                !uploading &&
                note.failureStatus != null &&
                note.retryable
            ? strings.syncUploadFailed
            : status,
        peachIcon: true,
        warning:
            !uploaded &&
            !uploading &&
            (!note.retryable || note.failureStatus != null),
        onTap: onOpen == null ? null : () => onOpen!(note.id),
        trailing: !uploaded && !uploading && note.retryable
            ? TextButton(
                onPressed: controller.retry,
                child: Text(strings.syncRetryUpload),
              )
            : onOpen != null
            ? const Icon(Icons.chevron_right, color: JahezColors.deep, size: 22)
            : const SizedBox.shrink(),
      );
    }
    return ListTile(
      onTap: onOpen == null ? null : () => onOpen!(note.id),
      leading: Icon(
        uploaded ? Icons.check_circle_outline : Icons.description_outlined,
      ),
      title: Text(status),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note.fileId case final file?)
            SelectableText(strings.deliveryNoteFileReference(file)),
        ],
      ),
      trailing: !uploaded && !uploading && note.retryable
          ? TextButton(
              onPressed: controller.retry,
              child: Text(strings.retryPhoto),
            )
          : onOpen != null
          ? const Icon(Icons.chevron_right)
          : null,
    );
  }
}
