import 'dart:async';

/// A missing count remains unknown. Photos and delivery notes are attachments;
/// office replies are separate work, not receipts or unread notifications.
class PendingWorkCounts {
  const PendingWorkCounts({
    this.receipts,
    this.replies,
    this.photos,
    this.notes,
  });
  final int? receipts, replies, photos, notes;
  int? get attachments =>
      photos == null || notes == null ? null : photos! + notes!;
  int? get total => receipts == null || replies == null || attachments == null
      ? null
      : receipts! + replies! + attachments!;

  static Future<PendingWorkCounts> read({
    required Future<int> Function() receipts,
    Future<int> Function()? replies,
    Future<int> Function()? photos,
    Future<int> Function()? notes,
  }) async {
    Future<int?> count(Future<int> Function()? read) async {
      if (read == null) return 0;
      try {
        return await read();
      } catch (_) {
        return null;
      }
    }

    final values = await (
      count(receipts),
      count(replies),
      count(photos),
      count(notes),
    ).wait;
    return PendingWorkCounts(
      receipts: values.$1,
      replies: values.$2,
      photos: values.$3,
      notes: values.$4,
    );
  }
}
