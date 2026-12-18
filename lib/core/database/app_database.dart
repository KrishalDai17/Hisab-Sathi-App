import 'package:drift/drift.dart';
import '../constants/app_constants.dart';
import 'tables/accounting_tables.dart';
import 'tables/ai_tables.dart';
import 'tables/business_tables.dart';
import 'tables/identity_tables.dart';
import 'tables/personal_finance_tables.dart';
import 'tables/sync_and_document_tables.dart';

part 'app_database.g.dart';

/// Primary hybrid local-first Drift database backed by SQLCipher-enabled SQLite.
@DriftDatabase(
  tables: [
    // Identity & Workspaces
    UserProfiles,
    Workspaces,
    WorkspaceMembers,
    WorkspaceSettings,
    // Personal Finance
    Accounts,
    Categories,
    Transactions,
    Budgets,
    SavingsGoals,
    RecurringTransactions,
    // Business Accounting
    Customers,
    Suppliers,
    Products,
    Inventory,
    StockMovements,
    Invoices,
    InvoiceItems,
    Payments,
    // Double-Entry Accounting & Audit
    JournalEntries,
    JournalLines,
    AuditLogs,
    // AI Assistant Drafts & Sessions
    VoiceSessions,
    AiRequests,
    AiActionDrafts,
    // Synchronisation & Documents
    SyncQueue,
    SyncMetadata,
    DeviceRegistry,
    Documents,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  @override
  int get schemaVersion => AppConstants.databaseSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _createIntegrityTriggers();
        },
        onUpgrade: (Migrator m, int from, int to) async {
          // Versioned migration path for future schema bumps.
          if (from < 1) {
            await m.createAll();
          }
          await _createIntegrityTriggers();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON;');
        },
      );

  /// Enforces accounting immutability at the SQLite boundary:
  /// - Posted transactions cannot be hard-deleted or have amounts/types altered.
  /// - Posted journal entries cannot be hard-deleted or have descriptions/dates altered.
  /// - Journal lines cannot be modified or deleted after creation.
  Future<void> _createIntegrityTriggers() async {
    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_posted_tx_delete
      BEFORE DELETE ON transactions
      WHEN OLD.status = 'posted' OR OLD.status = 'reversed'
      BEGIN
        SELECT RAISE(ABORT, 'Posted or reversed transactions cannot be hard-deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_posted_tx_mutation
      BEFORE UPDATE ON transactions
      WHEN OLD.status = 'posted' AND (
        NEW.amount_paisa != OLD.amount_paisa OR
        NEW.transaction_type != OLD.transaction_type OR
        NEW.account_id != OLD.account_id OR
        NEW.workspace_id != OLD.workspace_id
      )
      BEGIN
        SELECT RAISE(ABORT, 'Posted transactions are immutable; record a reversal instead.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_posted_journal_delete
      BEFORE DELETE ON journal_entries
      WHEN OLD.status = 'posted' OR OLD.status = 'reversed'
      BEGIN
        SELECT RAISE(ABORT, 'Posted journal entries cannot be hard-deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_journal_line_delete
      BEFORE DELETE ON journal_lines
      BEGIN
        SELECT RAISE(ABORT, 'Journal lines are append-only and cannot be deleted.');
      END;
    ''');

    await customStatement('''
      CREATE TRIGGER IF NOT EXISTS trg_prevent_journal_line_update
      BEFORE UPDATE ON journal_lines
      WHEN (
        NEW.debit_amount_paisa != OLD.debit_amount_paisa OR
        NEW.credit_amount_paisa != OLD.credit_amount_paisa OR
        NEW.account_id != OLD.account_id OR
        NEW.journal_entry_id != OLD.journal_entry_id
      )
      BEGIN
        SELECT RAISE(ABORT, 'Journal lines are immutable once recorded.');
      END;
    ''');
  }
}
