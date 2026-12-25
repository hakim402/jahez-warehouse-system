import 'package:drift/drift.dart';

part 'worker_database.g.dart';

@DataClassName('CachedOrderRow')
class CachedOrders extends Table {
  TextColumn get scope => text()();
  TextColumn get orderId => text()();
  TextColumn get snapshot => text()();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {scope, orderId};
}

@DataClassName('ReceiptDraftRow')
class ReceiptDrafts extends Table {
  TextColumn get scope => text()();
  TextColumn get orderId => text()();
  TextColumn get draftId => text().unique()();
  TextColumn get snapshot => text()();
  TextColumn get cartonEdits => text()();
  TextColumn get lineDetails => text().nullable()();

  @override
  Set<Column> get primaryKey => {scope, orderId};
}

@DataClassName('LocalReceiptRow')
class LocalReceipts extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get orderId => text()();
  TextColumn get operationId => text().unique()();
  TextColumn get snapshot => text()();
  TextColumn get payload => text()();
  BoolColumn get needsReview => boolean().withDefault(const Constant(false))();
  IntColumn get failureStatus => integer().nullable()();
  BoolColumn get retryable => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {ownerScope, orderId};
}

class SyncedReceipts extends Table {
  TextColumn get operationId => text()();
  TextColumn get ownerScope => text()();
  TextColumn get snapshot => text()();
  TextColumn get payload => text()();
  TextColumn get acknowledgment => text()();

  @override
  Set<Column> get primaryKey => {operationId};
}

class ReceivingCursors extends Table {
  TextColumn get scope => text()();
  IntColumn get position => integer()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {scope};
}

class ReceiptPhotos extends Table {
  TextColumn get id => text()();
  TextColumn get ownerScope => text()();
  TextColumn get operationId => text()();
  TextColumn get orderLineId => text().nullable()();
  TextColumn get kind => text()();
  DateTimeColumn get capturedAt => dateTime()();
  TextColumn get entityId => text().nullable()();
  TextColumn get reviewReceiptId => text().nullable()();
  TextColumn get fileId => text().nullable()();
  IntColumn get failureStatus => integer().nullable()();
  BoolColumn get retryable => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class ReceiptPhotoBytes extends Table {
  TextColumn get photoId => text()();
  BlobColumn get jpeg => blob()();

  @override
  Set<Column> get primaryKey => {photoId};
}

class DispatchStocks extends Table {
  TextColumn get scope => text()();
  TextColumn get snapshot => text()();

  @override
  Set<Column> get primaryKey => {scope};
}

class StockAgeCache extends Table {
  TextColumn get scope => text()();
  TextColumn get snapshot => text()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {scope};
}

@DataClassName('DispatchDraftRow')
class DispatchDrafts extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get snapshot => text()();
  TextColumn get operationId => text().nullable()();
  TextColumn get request => text().nullable()();
  TextColumn get acknowledgment => text().nullable()();

  @override
  Set<Column> get primaryKey => {ownerScope};
}

class DeliveryNotes extends Table {
  TextColumn get id => text()();
  TextColumn get ownerScope => text()();
  DateTimeColumn get capturedAt => dateTime()();
  TextColumn get fileId => text().nullable()();
  IntColumn get failureStatus => integer().nullable()();
  BoolColumn get retryable => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class DeliveryNoteBytes extends Table {
  TextColumn get noteId => text()();
  BlobColumn get jpeg => blob()();

  @override
  Set<Column> get primaryKey => {noteId};
}

@DataClassName('OfficeReplyRow')
class OfficeReplies extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get reviewId => text()();
  TextColumn get issueId => text()();
  IntColumn get revision => integer()();
  TextColumn get draft => text()();
  TextColumn get outgoing => text().nullable()();
  BoolColumn get needsRebase => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {ownerScope, reviewId, issueId};
}

class OfficeInboxCache extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get itemId => text()();
  TextColumn get snapshot => text()();

  @override
  Set<Column> get primaryKey => {ownerScope, itemId};
}

class OfficeInboxStates extends Table {
  TextColumn get ownerScope => text()();
  BoolColumn get partial => boolean().withDefault(const Constant(false))();
  TextColumn get cursor => text().nullable()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {ownerScope};
}

class OfficeReviewCache extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get reviewId => text()();
  TextColumn get review => text()();
  TextColumn get receipt => text()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {ownerScope, reviewId};
}

class OfficeAcknowledgments extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get target => text()();
  TextColumn get command => text()();

  @override
  Set<Column> get primaryKey => {ownerScope, target};
}

class ReceiptEvidenceCache extends Table {
  TextColumn get ownerScope => text()();
  TextColumn get receiptId => text()();
  TextColumn get manifest => text()();
  DateTimeColumn get checkedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {ownerScope, receiptId};
}

@DriftDatabase(
  tables: [
    CachedOrders,
    ReceiptDrafts,
    LocalReceipts,
    SyncedReceipts,
    ReceivingCursors,
    ReceiptPhotos,
    ReceiptPhotoBytes,
    DispatchStocks,
    StockAgeCache,
    DispatchDrafts,
    DeliveryNotes,
    DeliveryNoteBytes,
    OfficeReplies,
    OfficeInboxCache,
    OfficeInboxStates,
    OfficeReviewCache,
    OfficeAcknowledgments,
    ReceiptEvidenceCache,
  ],
)
class WorkerDatabase extends _$WorkerDatabase {
  WorkerDatabase(super.executor);

  @override
  int get schemaVersion => 10;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, to) => transaction(() async {
      if (from < 10) {
        await migrator.createTable(stockAgeCache);
      }
      if (from < 9) {
        await migrator.createTable(receiptEvidenceCache);
      }
      if (from < 8) {
        await migrator.createTable(officeInboxCache);
        await migrator.createTable(officeInboxStates);
        await migrator.createTable(officeReviewCache);
        await migrator.createTable(officeAcknowledgments);
      }
      if (from < 2) {
        await migrator.addColumn(receiptDrafts, receiptDrafts.lineDetails);
        await migrator.createTable(localReceipts);
      }
      if (from == 2) {
        await migrator.addColumn(localReceipts, localReceipts.needsReview);
        await migrator.addColumn(localReceipts, localReceipts.failureStatus);
        await migrator.addColumn(localReceipts, localReceipts.retryable);
        await customStatement('UPDATE local_receipts SET needs_review = 1');
      }
      if (from < 3) {
        await migrator.createTable(syncedReceipts);
        await migrator.createTable(receivingCursors);
      }
      if (from < 4) {
        await migrator.createTable(receiptPhotos);
        await migrator.createTable(receiptPhotoBytes);
      }
      if (from < 5) {
        await migrator.createTable(dispatchStocks);
        await migrator.createTable(dispatchDrafts);
      }
      if (from < 7) {
        await migrator.createTable(officeReplies);
        if (from >= 4) {
          await migrator.addColumn(
            receiptPhotos,
            receiptPhotos.reviewReceiptId,
          );
        }
      }
      if (from < 6) {
        await migrator.createTable(deliveryNotes);
        await migrator.createTable(deliveryNoteBytes);
      }
    }),
  );
}
