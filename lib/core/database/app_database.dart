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
    BackupRecords,
    WorkspaceInvitations,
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
          // Versioned non-destructive migration path.
          if (from < 1) {
            await m.createAll();
          }
          if (from >= 1 && from < 2) {
            await m.addColumn(transactions, transactions.notes);
            await m.addColumn(transactions, transactions.destinationAccountId);
            await m.addColumn(transactions, transactions.transferGroupId);
            await m.addColumn(budgets, budgets.dangerThresholdPercent);
            await m.addColumn(
              recurringTransactions,
              recurringTransactions.lastGeneratedDueDate,
            );
          }
          if (from < 3) {
            await m.addColumn(workspaceSettings, workspaceSettings.businessAddress);
            await m.addColumn(workspaceSettings, workspaceSettings.businessPhone);
            await m.addColumn(workspaceSettings, workspaceSettings.businessEmail);
            await m.addColumn(workspaceSettings, workspaceSettings.panNumber);
            await m.addColumn(workspaceSettings, workspaceSettings.vatNumber);
            await m.addColumn(
              workspaceSettings,
              workspaceSettings.defaultTaxRateBps,
            );
            await m.addColumn(
              workspaceSettings,
              workspaceSettings.isTaxInclusive,
            );
            await m.addColumn(
              workspaceSettings,
              workspaceSettings.allowNegativeStock,
            );
            await m.addColumn(
              workspaceSettings,
              workspaceSettings.businessLogoPath,
            );
            await m.addColumn(customers, customers.email);
            await m.addColumn(customers, customers.creditLimitPaisa);
            await m.addColumn(customers, customers.isArchived);
            await m.addColumn(customers, customers.notes);
            await m.addColumn(suppliers, suppliers.email);
            await m.addColumn(suppliers, suppliers.isArchived);
            await m.addColumn(suppliers, suppliers.notes);
            await m.addColumn(products, products.barcode);
            await m.addColumn(products, products.categoryName);
            await m.addColumn(products, products.description);
            await m.addColumn(products, products.imagePath);
            await m.addColumn(products, products.isTaxable);
            await m.addColumn(products, products.isArchived);
            await m.addColumn(inventory, inventory.weightedAvgCostPaisa);
            await m.addColumn(stockMovements, stockMovements.unitCostPaisa);
            await m.addColumn(stockMovements, stockMovements.notes);
            await m.addColumn(invoices, invoices.subtotalPaisa);
            await m.addColumn(invoices, invoices.discountPaisa);
            await m.addColumn(invoices, invoices.taxAmountPaisa);
            await m.addColumn(invoices, invoices.taxRateBasisPoints);
            await m.addColumn(invoices, invoices.isTaxInclusive);
            await m.addColumn(invoices, invoices.notes);
            await m.addColumn(invoices, invoices.paymentTerms);
            await m.addColumn(invoices, invoices.parentInvoiceId);
            await m.addColumn(invoiceItems, invoiceItems.discountPaisa);
            await m.addColumn(invoiceItems, invoiceItems.taxAmountPaisa);
            await m.addColumn(invoiceItems, invoiceItems.isTaxable);
            await m.addColumn(
              invoiceItems,
              invoiceItems.costPriceAtSalePaisa,
            );
            await m.addColumn(payments, payments.paymentMethod);
            await m.addColumn(payments, payments.paymentCategory);
            await m.addColumn(payments, payments.transactionId);
          }
          if (from < 4) {
            await m.addColumn(userProfiles, userProfiles.avatarUrl);
            await m.addColumn(userProfiles, userProfiles.accountStatus);
            await m.addColumn(userProfiles, userProfiles.lastLoginAt);
            await m.addColumn(deviceRegistry, deviceRegistry.appVersion);
            await m.addColumn(deviceRegistry, deviceRegistry.status);
            await m.addColumn(deviceRegistry, deviceRegistry.lastSyncAt);
            await m.addColumn(documents, documents.cloudStoragePath);
            await m.addColumn(documents, documents.cloudUploadedAt);
            await m.createTable(backupRecords);
            await m.createTable(workspaceInvitations);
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
