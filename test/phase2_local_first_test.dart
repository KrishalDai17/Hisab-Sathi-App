import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/core/constants/app_constants.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/database/seed_data.dart';
import 'package:hisab_sathi/core/errors/app_exception.dart';
import 'package:hisab_sathi/core/security/app_lock_service.dart';
import 'package:hisab_sathi/core/security/backup_restore_service.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/security/safe_logger.dart';
import 'package:hisab_sathi/features/accounting/data/drift_accounting_repository.dart';
import 'package:hisab_sathi/features/accounting/domain/journal_models.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_account_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_transaction_repository.dart';
import 'package:hisab_sathi/features/personal_finance/domain/finance_models.dart';
import 'package:hisab_sathi/features/synchronisation/data/drift_sync_repository.dart';
import 'package:hisab_sathi/features/workspace/data/drift_workspace_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hisab_sathi_p2_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('1. Database Creation, Schema & Migrations', () {
    test('creates all 28 domain tables and enforces foreign keys', () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);

      final rows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
          )
          .get();
      final tableNames = rows.map((r) => r.read<String>('name')).toSet();

      const expectedTables = {
        'user_profiles',
        'workspaces',
        'workspace_members',
        'workspace_settings',
        'accounts',
        'categories',
        'transactions',
        'budgets',
        'savings_goals',
        'recurring_transactions',
        'customers',
        'suppliers',
        'products',
        'inventory',
        'stock_movements',
        'invoices',
        'invoice_items',
        'payments',
        'journal_entries',
        'journal_lines',
        'audit_logs',
        'voice_sessions',
        'ai_requests',
        'ai_action_drafts',
        'sync_queue',
        'sync_metadata',
        'device_registry',
        'documents',
      };

      expect(tableNames.containsAll(expectedTables), isTrue);

      final fkRows = await db.customSelect('PRAGMA foreign_keys;').get();
      expect(fkRows.first.read<int>('foreign_keys'), 1);
    });

    test('migration strategy initializes current schemaVersion cleanly', () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      expect(db.schemaVersion, AppConstants.databaseSchemaVersion);
      await LocalSeedData.seedIfEmpty(db);
      // Re-seeding is idempotent
      await LocalSeedData.seedIfEmpty(db);
      final users = await db.select(db.userProfiles).get();
      expect(users.length, 1);
    });
  });

  group('2. Encryption & Persistence Across App Restart', () {
    test('SQLCipher encrypts DB file, blocks wrong key, and persists after reopen',
        () async {
      final secretStore = InMemorySecretStore();
      final keyService = EncryptionKeyService(secretStore: secretStore);
      final hexKey = await keyService.getOrCreateDatabaseKeyHex();
      expect(hexKey.length, 64);
      final pragmaKey = EncryptionKeyService.formatRawPragmaKey(hexKey);

      final dbFile = File(p.join(tempDir.path, 'encrypted_hisab.db'));

      // Session 1: Create encrypted DB, seed, and add custom transaction
      final db1 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: pragmaKey,
      );
      await LocalSeedData.seedIfEmpty(db1);
      final txRepo1 = DriftTransactionRepository(db1);
      await txRepo1.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.expense,
          amountPaisa: 75000, // रू 750
          description: 'Encrypted Persistence Tea',
          transactionDate: DateTime.now(),
        ),
      );
      await db1.close();

      // Raw file bytes must NOT leak plaintext transaction descriptions
      final rawBytes = await dbFile.readAsBytes();
      final rawAscii = String.fromCharCodes(rawBytes);
      expect(rawAscii.contains('Encrypted Persistence Tea'), isFalse);
      expect(rawAscii.contains('Grocery Shopping'), isFalse);

      // Opening with wrong key must fail
      final wrongKey = EncryptionKeyService.formatRawPragmaKey(
        EncryptionKeyService.generateRandom256BitHex(),
      );
      expect(
        () {
          final rawDb = sqlite3.open(dbFile.path);
          try {
            rawDb.execute('PRAGMA key = "$wrongKey";');
            rawDb.select('SELECT count(*) FROM sqlite_master;');
          } finally {
            rawDb.close();
          }
        },
        throwsA(isA<SqliteException>()),
      );

      // Session 2 (simulated app restart): Reopen with key from secure store
      final sameHex = await keyService.getOrCreateDatabaseKeyHex();
      expect(sameHex, hexKey);
      final db2 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: EncryptionKeyService.formatRawPragmaKey(sameHex),
      );
      addTearDown(db2.close);

      final txRepo2 = DriftTransactionRepository(db2);
      final txs = await txRepo2.listTransactions(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );
      expect(
        txs.any((t) => t.description == 'Encrypted Persistence Tea'),
        isTrue,
      );
    });

    test('AppLockService hashes PIN with salt and SafeLogger redacts secrets',
        () async {
      final store = InMemorySecretStore();
      final appLock = AppLockService(secretStore: store);

      expect(await appLock.isAppLockEnabled(), isFalse);
      await appLock.setPin('4829');
      expect(await appLock.isAppLockEnabled(), isTrue);

      final storedHash = await store.read(AppConstants.appLockPinHashKey);
      expect(storedHash, isNotNull);
      expect(storedHash!.contains('4829'), isFalse);

      expect(await appLock.verifyPin('4829'), isTrue);
      expect(await appLock.verifyPin('0000'), isFalse);

      await appLock.disablePin();
      expect(await appLock.isAppLockEnabled(), isFalse);

      final sanitized = SafeLogger.sanitize('PRAGMA key=x123456 password=abc');
      expect(sanitized.contains('x123456'), isFalse);
      expect(sanitized.contains('abc'), isFalse);
    });
  });

  group('3. Workspace Isolation & Multi-Business Support', () {
    test('supports Personal and multiple Business workspaces without mixing data',
        () async {
      final store = InMemorySecretStore();
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final wsRepo = DriftWorkspaceRepository(database: db, secretStore: store);
      final accountRepo = DriftAccountRepository(db);
      final txRepo = DriftTransactionRepository(db);

      final secondBiz = await wsRepo.createWorkspace(
        ownerUserId: LocalSeedData.localUserId,
        name: 'Pokhara Cafe',
        type: WorkspaceType.business,
        businessCategory: 'Food & Beverage',
      );

      final workspaces = await wsRepo.listWorkspaces();
      expect(workspaces.length, 3);

      // Balances in Pokhara Cafe start at 0 and are isolated from Personal/Small Shop
      expect(await accountRepo.getTotalBalancePaisa(secondBiz.id), 0);
      expect(
        await accountRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        12545000,
      );

      // Attempting to post a Personal transaction into a Business account throws
      await expectLater(
        txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: secondBiz.id,
            accountId: LocalSeedData.personalCashAccountId,
            transactionType: TransactionType.income,
            amountPaisa: 100000,
            description: 'Cross workspace attempt',
            transactionDate: DateTime.now(),
          ),
        ),
        throwsA(isA<WorkspaceIsolationException>()),
      );

      // Workspace switch persists across repository lookup
      await wsRepo.setPersistedActiveWorkspaceId(secondBiz.id);
      final active = await wsRepo.getDefaultOrFirstWorkspace();
      expect(active.id, secondBiz.id);
    });
  });

  group('4. Transactions, Drafts, Reversals, Balances & Outbox', () {
    test('handles draft updates, posted immutability, reversals, and outbox atomically',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final txRepo = DriftTransactionRepository(db);
      final accountRepo = DriftAccountRepository(db);
      final syncQueueRepo = DriftSyncQueueRepository(db);

      final initialBalance = await accountRepo.getTotalBalancePaisa(
        LocalSeedData.personalWorkspaceId,
      );

      // Create draft (does NOT change balance yet)
      final draft = await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.expense,
          amountPaisa: 50000,
          description: 'Draft Taxi',
          transactionDate: DateTime.now(),
          status: FinancialRecordStatus.draft,
          idempotencyKey: 'draft-taxi-1',
        ),
      );
      expect(
        await accountRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        initialBalance,
      );

      // Update draft & post it
      final posted = await txRepo.updateDraftTransaction(
        UpdateDraftTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          transactionId: draft.id,
          amountPaisa: 60000, // रू 600
          description: 'Posted Taxi Fare',
          postImmediately: true,
        ),
      );
      expect(posted.status, FinancialRecordStatus.posted);
      expect(
        await accountRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        initialBalance - 60000,
      );

      // Updating a posted transaction must be rejected
      await expectLater(
        txRepo.updateDraftTransaction(
          UpdateDraftTransactionInput(
            workspaceId: LocalSeedData.personalWorkspaceId,
            transactionId: posted.id,
            amountPaisa: 10000,
          ),
        ),
        throwsA(isA<ImmutableRecordException>()),
      );

      // Hard-deleting a posted transaction at SQLite level must fail via trigger
      await expectLater(
        (db.delete(db.transactions)..where((t) => t.id.equals(posted.id))).go(),
        throwsA(anything),
      );

      // Duplicate idempotency key must be rejected
      await expectLater(
        txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: LocalSeedData.personalWorkspaceId,
            accountId: LocalSeedData.personalCashAccountId,
            transactionType: TransactionType.expense,
            amountPaisa: 60000,
            description: 'Duplicate Taxi',
            transactionDate: DateTime.now(),
            idempotencyKey: 'draft-taxi-1',
          ),
        ),
        throwsA(isA<DuplicateOperationException>()),
      );

      // Record reversal: restores balance & preserves both original + reversal rows
      final reversal = await txRepo.reversePostedTransaction(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: posted.id,
        reason: 'Entered twice',
      );
      expect(reversal.reversedTransactionId, posted.id);
      expect(
        await accountRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        initialBalance,
      );

      // Summary totals exclude reversed pair accurately
      final summary = await txRepo.loadDashboardSummary(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );
      expect(summary.monthlyIncomePaisa, 8500000);
      expect(summary.monthlyExpensePaisa, 3250000);

      // Transactional outbox captured create + post + reverse events
      final outbox = await syncQueueRepo.listPendingItems(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );
      expect(outbox.length, greaterThanOrEqualTo(3));
    });
  });

  group('5. Double-Entry Accounting Foundation & Sync Conflicts', () {
    test('enforces balanced debits == credits, atomic rollback, and reversals',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final accountingRepo = DriftAccountingRepository(db);
      final syncRepo = DriftSyncRepository(db);

      // Unbalanced entry rejected
      await expectLater(
        accountingRepo.postJournalEntry(
          PostJournalEntryInput(
            workspaceId: LocalSeedData.businessWorkspaceId,
            description: 'Unbalanced sale',
            transactionDate: DateTime.now(),
            lines: [
              const JournalLineInput(
                accountId: LocalSeedData.businessCashAccountId,
                debitAmountPaisa: 500000,
              ),
              const JournalLineInput(
                accountId: LocalSeedData.businessSalesAccountId,
                creditAmountPaisa: 400000,
              ),
            ],
          ),
        ),
        throwsA(isA<AccountingInvariantException>()),
      );

      // Cross-workspace account reference triggers rollback
      await expectLater(
        accountingRepo.postJournalEntry(
          PostJournalEntryInput(
            workspaceId: LocalSeedData.businessWorkspaceId,
            description: 'Cross workspace leak',
            transactionDate: DateTime.now(),
            lines: [
              const JournalLineInput(
                accountId: LocalSeedData.businessCashAccountId,
                debitAmountPaisa: 100000,
              ),
              const JournalLineInput(
                accountId: LocalSeedData.personalCashAccountId,
                creditAmountPaisa: 100000,
              ),
            ],
          ),
        ),
        throwsA(isA<WorkspaceIsolationException>()),
      );

      // Balanced entry posts atomically
      final posted = await accountingRepo.postJournalEntry(
        PostJournalEntryInput(
          workspaceId: LocalSeedData.businessWorkspaceId,
          description: 'Inventory cash sale',
          transactionDate: DateTime.now(),
          idempotencyKey: 'je-sale-100',
          lines: [
            const JournalLineInput(
              accountId: LocalSeedData.businessCashAccountId,
              debitAmountPaisa: 250000,
              lineMemo: 'Cash in',
            ),
            const JournalLineInput(
              accountId: LocalSeedData.businessSalesAccountId,
              creditAmountPaisa: 250000,
              lineMemo: 'Revenue',
            ),
          ],
        ),
      );
      expect(posted.isBalanced, isTrue);
      expect(posted.totalDebitsPaisa, 250000);

      // Duplicate idempotency rejected
      await expectLater(
        accountingRepo.postJournalEntry(
          PostJournalEntryInput(
            workspaceId: LocalSeedData.businessWorkspaceId,
            description: 'Inventory cash sale',
            transactionDate: DateTime.now(),
            idempotencyKey: 'je-sale-100',
            lines: [
              const JournalLineInput(
                accountId: LocalSeedData.businessCashAccountId,
                debitAmountPaisa: 250000,
              ),
              const JournalLineInput(
                accountId: LocalSeedData.businessSalesAccountId,
                creditAmountPaisa: 250000,
              ),
            ],
          ),
        ),
        throwsA(isA<DuplicateOperationException>()),
      );

      // Reversal creates swapped balanced entry & audit log
      final reversal = await accountingRepo.reverseJournalEntry(
        workspaceId: LocalSeedData.businessWorkspaceId,
        entryId: posted.id,
        reason: 'Customer returned goods',
      );
      expect(reversal.isBalanced, isTrue);
      expect(reversal.reversedEntryId, posted.id);

      final logs = await accountingRepo.listAuditLogs(
        LocalSeedData.businessWorkspaceId,
      );
      expect(logs.length, greaterThanOrEqualTo(2));

      // Conflict preservation without last-write-wins
      await syncRepo.recordConflict(
        workspaceId: LocalSeedData.businessWorkspaceId,
        entityType: 'journal_entry',
        entityId: posted.id,
        localRevision: 2,
        remoteRevision: 3,
        localPayloadJson: '{"amount_paisa":250000}',
        remotePayloadJson: '{"amount_paisa":260000}',
      );
      final conflicts = await syncRepo.listUnresolvedConflicts(
        LocalSeedData.businessWorkspaceId,
      );
      expect(conflicts.length, 1);
      expect(conflicts.first.localPayloadJson, '{"amount_paisa":250000}');
      expect(conflicts.first.remotePayloadJson, '{"amount_paisa":260000}');
    });
  });

  group('6. Encrypted Backup, Restore & Private Receipt Storage', () {
    test('creates passphrase-encrypted backup, verifies checksum, and restores',
        () async {
      final backupService = const BackupRestoreService();
      final liveFile = File(p.join(tempDir.path, 'live.db'));
      final restoredFile = File(p.join(tempDir.path, 'restored.db'));
      final backupDir = Directory(p.join(tempDir.path, 'backups'));
      final receiptsDir = Directory(p.join(tempDir.path, 'receipts'));

      final liveKey = EncryptionKeyService.formatRawPragmaKey(
        EncryptionKeyService.generateRandom256BitHex(),
      );
      final db = DatabaseOpener.openEncryptedFileDatabase(
        file: liveFile,
        rawPragmaKey: liveKey,
      );
      await LocalSeedData.seedIfEmpty(db);
      final txRepo = DriftTransactionRepository(db);
      await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.income,
          amountPaisa: 900000,
          description: 'Backup Verify Bonus',
          transactionDate: DateTime.now(),
        ),
      );
      await db.close();

      // Save private receipt
      final receipt = await backupService.savePrivateReceipt(
        privateReceiptsDir: receiptsDir,
        workspaceId: LocalSeedData.personalWorkspaceId,
        fileName: 'nea_bill.png',
        bytes: [1, 2, 3, 4, 5],
      );
      expect(File(receipt.path).existsSync(), isTrue);

      // Export encrypted backup with user passphrase
      final meta = await backupService.createEncryptedBackup(
        liveDatabaseFile: liveFile,
        livePragmaKey: liveKey,
        backupDirectory: backupDir,
        backupPassphrase: 'NepalStrongBackupPass#2026',
        schemaVersion: AppConstants.databaseSchemaVersion,
      );
      expect(File(meta.backupFilePath).existsSync(), isTrue);
      expect(File(meta.manifestFilePath).existsSync(), isTrue);

      // Wrong passphrase restore fails safely
      final newDeviceKey = EncryptionKeyService.formatRawPragmaKey(
        EncryptionKeyService.generateRandom256BitHex(),
      );
      await expectLater(
        backupService.restoreEncryptedBackup(
          backupFile: File(meta.backupFilePath),
          manifestFile: File(meta.manifestFilePath),
          backupPassphrase: 'WrongPassword123',
          targetDatabaseFile: restoredFile,
          targetPragmaKey: newDeviceKey,
        ),
        throwsA(isA<BackupRestoreException>()),
      );

      // Correct passphrase restores onto a fresh device key
      await backupService.restoreEncryptedBackup(
        backupFile: File(meta.backupFilePath),
        manifestFile: File(meta.manifestFilePath),
        backupPassphrase: 'NepalStrongBackupPass#2026',
        targetDatabaseFile: restoredFile,
        targetPragmaKey: newDeviceKey,
      );

      final restoredDb = DatabaseOpener.openEncryptedFileDatabase(
        file: restoredFile,
        rawPragmaKey: newDeviceKey,
      );
      addTearDown(restoredDb.close);

      final restoredTxs = await DriftTransactionRepository(restoredDb)
          .listTransactions(workspaceId: LocalSeedData.personalWorkspaceId);
      expect(
        restoredTxs.any((t) => t.description == 'Backup Verify Bonus'),
        isTrue,
      );
    });
  });
}
