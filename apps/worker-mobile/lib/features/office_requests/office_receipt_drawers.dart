import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../app/worker_theme.dart';
import '../../l10n/generated/worker_strings.dart';
import '../../shared/widgets/worker_workflow.dart';
import 'office_request_labels.dart';

class ReceiptObservedValues extends StatelessWidget {
  const ReceiptObservedValues({super.key, required this.lines});
  final List<ReviewJson> lines;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final text = Theme.of(context).textTheme;
    String value(Object? v) => v?.toString() ?? s.officeMissing;
    Widget stat(String label, Object? v) => Expanded(
      child: WorkflowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: text.bodySmall?.copyWith(color: JahezColors.muted),
            ),
            const SizedBox(height: 4),
            Text(value(v), style: text.titleMedium),
          ],
        ),
      ),
    );
    Widget row(String label, Object? v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Expanded(child: Text(label)),
          Flexible(
            child: Text(
              value(v),
              textAlign: TextAlign.end,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, pack) in lines.indexed) ...[
          if (index > 0) const SizedBox(height: 24),
          WorkflowPanel(
            color: JahezColors.lavender,
            child: Row(
              spacing: 10,
              children: [
                const WorkflowIcon(Icons.inventory_2_outlined),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value(pack['observedName'] ?? s.workflowItemPhoto),
                        style: text.titleMedium,
                      ),
                      if (pack['modelNo'] case final String model)
                        Text(
                          s.receivingModel(model),
                          style: text.bodySmall?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          WorkflowSection(s.deliveryPackingSection),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              stat(s.officePieces, pack['totalUnits']),
              stat(s.officePiecesPerCarton, pack['unitsPerCarton']),
            ],
          ),
          WorkflowSection(s.deliverySizeSection),
          WorkflowPanel(
            child: Column(
              children: [
                for (final (i, field) in [
                  'lengthCm',
                  'widthCm',
                  'heightCm',
                  'weightKg',
                ].indexed) ...[
                  if (i > 0)
                    const Divider(height: 1, color: JahezColors.border),
                  row(reviewField(s, field), pack[field]),
                ],
              ],
            ),
          ),
          WorkflowSection(s.receiptConditionNote),
          WorkflowPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(child: Text(s.officeCondition)),
                    Flexible(
                      child: WorkflowBadge(
                        reviewValue(s, pack['condition'], 'condition'),
                        tone: pack['condition'] == null
                            ? WorkerTone.neutral
                            : pack['condition'] == 'damaged'
                            ? WorkerTone.attention
                            : WorkerTone.success,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 20, color: JahezColors.border),
                Text(
                  s.officeLineNote,
                  style: text.bodySmall?.copyWith(color: JahezColors.muted),
                ),
                const SizedBox(height: 5),
                Text(value(pack['observation'])),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class ReceiptActionTimeline extends StatelessWidget {
  const ReceiptActionTimeline({
    super.key,
    required this.review,
    required this.events,
    required this.actionLabel,
  });
  final WorkerReview review;
  final List<ReviewJson> events;
  final String Function(WorkerStrings, ReviewJson) actionLabel;

  @override
  Widget build(BuildContext context) {
    final s = WorkerStrings.of(context);
    final dates = MaterialLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    String? date(ReviewJson event) {
      final time = DateTime.tryParse(
        event['createdAt']?.toString() ?? '',
      )?.toLocal();
      return time == null ? null : dates.formatFullDate(time);
    }

    String? time(ReviewJson event) {
      final local = DateTime.tryParse(
        event['createdAt']?.toString() ?? '',
      )?.toLocal();
      return local == null
          ? null
          : dates.formatTimeOfDay(TimeOfDay.fromDateTime(local));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, event) in events.indexed) ...[
          if (date(event) != null &&
              (index == 0 || date(events[index - 1]) != date(event))) ...[
            if (index > 0) const SizedBox(height: 16),
            WorkflowPanel(
              color: JahezColors.lavender,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(date(event)!, style: text.titleSmall),
            ),
            const SizedBox(height: 12),
          ],
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                SizedBox(
                  width: 34,
                  child: Column(
                    children: [
                      WorkflowIcon(
                        event['action'] == 'viewed'
                            ? Icons.visibility_outlined
                            : event['action'] == 'returned'
                            ? Icons.chat_bubble_outline
                            : event['action'] == 'replied'
                            ? Icons.reply
                            : Icons.history,
                        tone: event['action'] == 'returned'
                            ? WorkerTone.attention
                            : event['action'] == 'approved' ||
                                  event['action'] == 'resolved'
                            ? WorkerTone.success
                            : WorkerTone.accent,
                      ),
                      if (index < events.length - 1)
                        Expanded(
                          child: Center(
                            child: Container(
                              width: 1.5,
                              color: JahezColors.border,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                actionLabel(s, event),
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (time(event) case final label?)
                              Text(
                                label,
                                style: text.bodySmall?.copyWith(
                                  color: JahezColors.muted,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            reviewActor(s, review, event),
                            if (event['revision'] case final int revision)
                              s.officeRevision(revision),
                          ].join(' · '),
                          style: text.bodySmall?.copyWith(
                            color: JahezColors.muted,
                          ),
                        ),
                        if (event['note'] case final String note
                            when note.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(note, style: text.bodySmall),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
