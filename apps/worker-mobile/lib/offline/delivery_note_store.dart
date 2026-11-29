import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'worker_database.dart';

class DeliveryNoteStore {
  DeliveryNoteStore(this._database);

  final WorkerDatabase _database;

  Future<String?> save({
    required String owner,
    required Uint8List jpeg,
    required DateTime capturedAt,
    required bool Function() active,
  }) => _database.transaction(() async {
    if (!active()) return null;
    if (jpeg.isEmpty) {
      throw const FormatException('Missing delivery note photo');
    }
    final id = const Uuid().v4();
    await _database
        .into(_database.deliveryNotes)
        .insert(
          DeliveryNotesCompanion.insert(
            id: id,
            ownerScope: owner,
            capturedAt: capturedAt,
          ),
        );
    await _database
        .into(_database.deliveryNoteBytes)
        .insert(DeliveryNoteBytesCompanion.insert(noteId: id, jpeg: jpeg));
    return id;
  });

  Future<List<DeliveryNote>> list(String owner) =>
      (_database.select(_database.deliveryNotes)
            ..where((row) => row.ownerScope.equals(owner))
            ..orderBy([
              (row) => OrderingTerm.desc(row.capturedAt),
              (row) => OrderingTerm.desc(row.id),
            ]))
          .get();

  Future<Uint8List?> bytes(String owner, String id) async {
    final notes = _database.deliveryNotes;
    final pending = _database.deliveryNoteBytes;
    final query = _database.selectOnly(pending)
      ..addColumns([pending.jpeg])
      ..join([
        innerJoin(notes, notes.id.equalsExp(pending.noteId), useColumns: false),
      ])
      ..where(notes.ownerScope.equals(owner) & notes.id.equals(id));
    return (await query.getSingleOrNull())?.read(pending.jpeg);
  }

  Future<void> complete(
    String owner,
    String id,
    String fileId,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    final changed = await _update(
      owner,
      id,
      DeliveryNotesCompanion(
        fileId: Value(fileId),
        failureStatus: const Value(null),
      ),
    );
    if (changed != 1) return;
    await (_database.delete(
      _database.deliveryNoteBytes,
    )..where((row) => row.noteId.equals(id))).go();
  });

  Future<void> fail(
    String owner,
    String id,
    int status,
    bool retryable,
    bool Function() active,
  ) => _database.transaction(() async {
    if (!active()) return;
    await _update(
      owner,
      id,
      DeliveryNotesCompanion(
        failureStatus: Value(status),
        retryable: Value(retryable),
      ),
    );
  });

  Future<int> _update(String owner, String id, DeliveryNotesCompanion update) =>
      (_database.update(_database.deliveryNotes)..where(
            (row) =>
                row.ownerScope.equals(owner) &
                row.id.equals(id) &
                row.fileId.isNull(),
          ))
          .write(update);
}
