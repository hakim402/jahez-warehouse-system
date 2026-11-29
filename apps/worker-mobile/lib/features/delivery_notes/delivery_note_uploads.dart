import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../offline/worker_database.dart';
import 'delivery_note_controller.dart';

class DeliveryNoteUploads extends StatelessWidget {
  const DeliveryNoteUploads({super.key, required this.controller, this.noteId});

  final DeliveryNoteController controller;
  final String? noteId;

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
                (note) => noteId == null || note.id == noteId,
              ) ??
              [];
          if (notes.isEmpty) return const SizedBox.shrink();
          return Card(
            color: JahezColors.lavender,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (noteId == null)
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(
                      strings.deliveryNotes,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                for (final note in notes) _row(context, strings, note),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(BuildContext context, WorkerStrings strings, DeliveryNote note) {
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
    return ListTile(
      leading: Icon(
        uploaded ? Icons.check_circle_outline : Icons.description_outlined,
      ),
      title: Text(
        noteId == null
            ? strings.deliveryNoteReference(note.id.split('-').first)
            : status,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (noteId == null) Text(status),
          if (note.fileId case final file?)
            SelectableText(strings.deliveryNoteFileReference(file)),
        ],
      ),
      trailing: uploaded || uploading || !note.retryable
          ? null
          : TextButton(
              onPressed: controller.retry,
              child: Text(strings.retryPhoto),
            ),
    );
  }
}
