import 'package:drift/drift.dart';
import 'identity_tables.dart';
import 'personal_finance_tables.dart';

@TableIndex(
  name: 'idx_journal_entries_ws_date',
  columns: {#workspaceId, #transactionDate},
)
@TableIndex(name: 'idx_journal_entries_sync', columns: {#syncStatus})
@DataClassName('JournalEntryRow')
class JournalEntries extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get description => text()();
  DateTimeColumn get transactionDate => dateTime()();
  TextColumn get status =>
      text().withDefault(const Constant('posted'))(); // draft | posted | reversed
  TextColumn get idempotencyKey => text()();
  TextColumn get reversedEntryId => text().nullable()();
  TextColumn get sourceEntityType => text().nullable()();
  TextColumn get sourceEntityId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, idempotencyKey},
      ];
}

@TableIndex(name: 'idx_journal_lines_entry', columns: {#journalEntryId})
@TableIndex(name: 'idx_journal_lines_account', columns: {#accountId})
@DataClassName('JournalLineRow')
class JournalLines extends Table {
  TextColumn get id => text()();
  TextColumn get journalEntryId =>
      text().references(JournalEntries, #id)();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get accountId => text().references(Accounts, #id)();
  IntColumn get debitAmountPaisa =>
      integer().withDefault(const Constant(0))();
  IntColumn get creditAmountPaisa =>
      integer().withDefault(const Constant(0))();
  TextColumn get lineMemo => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (debit_amount_paisa >= 0 AND credit_amount_paisa >= 0)',
        'CHECK ((debit_amount_paisa > 0 AND credit_amount_paisa = 0) OR (credit_amount_paisa > 0 AND debit_amount_paisa = 0))',
      ];
}

@TableIndex(name: 'idx_audit_logs_ws', columns: {#workspaceId, #createdAt})
@DataClassName('AuditLogRow')
class AuditLogs extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get actorUserId => text().nullable()();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get action => text()(); // create | update | post | reverse
  TextColumn get previousSummary => text().nullable()();
  TextColumn get newSummary => text()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}
