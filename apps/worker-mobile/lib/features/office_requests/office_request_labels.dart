import 'package:flutter/material.dart';

import '../../api/worker_review.dart';
import '../../shared/widgets/worker_workflow.dart';
import '../../l10n/generated/worker_strings.dart';

String reviewActor(WorkerStrings s, WorkerReview review, ReviewJson event) {
  final actor = event['actorId'];
  if (actor == review.workerId) return s.officeWorker;
  final name = reviewActorName(event);
  if (name != null) return '\u2068$name\u2069';
  return actor is String && actor.trim().isNotEmpty
      ? s.officeStaff
      : s.officeSystem;
}

String reviewEventMetadata(
  BuildContext context,
  WorkerReview review,
  ReviewJson event,
) {
  final s = WorkerStrings.of(context);
  final dates = MaterialLocalizations.of(context);
  final local = DateTime.tryParse(
    event['createdAt']?.toString() ?? '',
  )?.toLocal();
  return [
    reviewActor(s, review, event),
    if (event['revision'] case final int revision) s.officeRevision(revision),
    if (local != null) ...[
      dates.formatShortDate(local),
      dates.formatTimeOfDay(TimeOfDay.fromDateTime(local)),
    ],
  ].join(' · ');
}

String reviewField(WorkerStrings s, String field) => switch (field) {
  'cartons' => s.officeCartons,
  'unitsPerCarton' => s.officePiecesPerCarton,
  'totalUnits' => s.officePieces,
  'modelNo' => s.officeModel,
  'observedName' => s.observedProductName,
  'lengthCm' => s.officeLength,
  'widthCm' => s.officeWidth,
  'heightCm' => s.officeHeight,
  'cbm' => s.officeVolume,
  'weightKg' || 'weightValue' => s.officeWeight,
  'cbmValue' => s.officeVolume,
  'condition' => s.officeCondition,
  _ => s.officeLineNote,
};

String reviewStatus(WorkerStrings s, Object? value) => switch (value) {
  'returned' => s.officeReturned,
  'under_review' => s.officeUnderReview,
  'resolved' => s.officeResolved,
  'approved' => s.officeApproved,
  _ => s.officeNew,
};

String officeHeading(WorkerStrings s, Object? kind) => switch (kind) {
  'packing' || 'missing' || 'extra' || 'units' => s.officePacking,
  'model' => s.officeModelCheck,
  'returned' => s.officeReturned,
  'approved' => s.officeApproved,
  'replied' => s.officeUnderReview,
  _ => s.officeUpdate,
};

const reviewFields = [
  'cartons',
  'unitsPerCarton',
  'totalUnits',
  'modelNo',
  'lengthCm',
  'widthCm',
  'heightCm',
  'cbm',
  'weightKg',
  'condition',
  'observation',
];

String reviewValue(WorkerStrings s, Object? value, String field) {
  if (value == null) return s.officeMissing;
  if (field == 'condition') {
    return value == 'damaged' ? s.officeDamaged : s.officeGood;
  }
  return value.toString();
}

WorkerTone reviewTone(Object? status) => switch (status) {
  'approved' || 'resolved' => WorkerTone.success,
  'returned' => WorkerTone.attention,
  _ => WorkerTone.accent,
};

String officeIssueLabel(WorkerStrings s, Object? kind) => switch (kind) {
  'packing' => s.workflowPackingDiscrepancy,
  'units' => s.workflowPieceDiscrepancy,
  'missing' || 'extra' => s.workflowCartonDiscrepancy,
  _ => officeHeading(s, kind),
};
