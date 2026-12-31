import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_photo_preview.dart';
import '../../shared/widgets/worker_workflow.dart';

/// Presentation shared by local upload detail and server processing detail.
class DeliveryNoteAttachment extends StatelessWidget {
  const DeliveryNoteAttachment({
    super.key,
    required this.status,
    required this.uploaded,
    this.capturedAt,
    this.loadPhoto,
  });
  final String status;
  final bool uploaded;
  final DateTime? capturedAt;
  final Future<Uint8List?> Function()? loadPhoto;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    final date = capturedAt?.toLocal();
    final local = MaterialLocalizations.of(context);
    final badge = WorkflowBadge(
      status,
      tone: uploaded ? WorkerTone.success : WorkerTone.attention,
    );
    final stacked =
        MediaQuery.textScalerOf(context).scale(14) > 19 ||
        MediaQuery.sizeOf(context).width < 360;
    return WorkflowPanel(
      child: Row(
        children: [
          SizedBox(
            width: 54,
            height: 54,
            child: loadPhoto == null
                ? const WorkflowIcon(Icons.description_outlined)
                : WorkerPhotoPreview(loadPhoto: loadPhoto!, compact: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.deliveryNotePhoto,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (date != null)
                  Text(
                    '${local.formatMediumDate(date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (stacked) ...[const SizedBox(height: 6), badge],
              ],
            ),
          ),
          if (!stacked) ...[const SizedBox(width: 8), Flexible(child: badge)],
        ],
      ),
    );
  }
}

class DeliveryNoteProgress extends StatelessWidget {
  const DeliveryNoteProgress({
    super.key,
    required this.uploaded,
    this.uploading = false,
    this.reading = false,
    this.uploadIssue,
    this.action,
  });
  final bool uploaded, uploading, reading;
  final String? uploadIssue;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final strings = WorkerStrings.of(context);
    return WorkflowPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            strings.noteProgress,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          _stage(context, strings.deliveryStatusSaved, done: true),
          _stage(
            context,
            uploaded ? strings.deliveryNoteUploaded : strings.noteUploadPhoto,
            done: uploaded,
            current: uploading,
            issue: uploadIssue,
          ),
          _stage(
            context,
            strings.noteReading,
            current: reading,
            last: true,
            subtitle: reading ? strings.noteReadingDetails : null,
          ),
          const SizedBox(height: 14),
          Text(
            strings.noteOfficeNext,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }

  Widget _stage(
    BuildContext context,
    String label, {
    bool done = false,
    bool current = false,
    bool last = false,
    String? issue,
    String? subtitle,
  }) {
    final color = issue != null
        ? WorkerTone.attention.foreground
        : done || current
        ? JahezColors.deep
        : JahezColors.muted;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? color : Colors.transparent,
                border: Border.all(
                  color: color.withValues(
                    alpha: done || current || issue != null ? 1 : .35,
                  ),
                  width: 2,
                ),
              ),
              child: done
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : issue != null
                  ? Icon(Icons.priority_high, size: 16, color: color)
                  : current
                  ? Icon(Icons.hourglass_top, size: 15, color: color)
                  : null,
            ),
            if (!last)
              Container(
                width: 2,
                height: 22,
                color: JahezColors.deep.withValues(alpha: .18),
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontWeight: FontWeight.bold, color: color),
                ),
                if (issue ?? subtitle case final String detail)
                  Text(detail, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
