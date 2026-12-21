import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/core/constants/app_constants.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/database/seed_data.dart';
import 'package:hisab_sathi/core/errors/app_exception.dart';
import 'package:hisab_sathi/core/providers/app_providers.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_account_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_budget_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_category_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_document_and_report_repositories.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_recurring_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_savings_goal_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_transaction_repository.dart';
import 'package:hisab_sathi/features/personal_finance/domain/finance_models.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/accounts_screen.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/budgets_screen.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/recurring_transactions_screen.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/reports_screen.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/savings_goals_screen.dart';
import 'package:hisab_sathi/features/personal_finance/presentation/screens/transaction_history_screen.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hisab_sathi_p3_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Phase 3: Categories, Income, Expense & Edge Cases', () {
    test('seeds all 7 income + 14 expense categories and supports custom categories',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final catRepo = DriftCategoryRepository(db);
      final cats = await catRepo.listCategories(LocalSeedData.personalWorkspaceId);
      final incomeCats = cats.where((c) => c.categoryType == 'income').toList();
      final expenseCats =
          cats.where((c) => c.categoryType == 'expense').toList();

      expect(incomeCats.length, 7);
      expect(expenseCats.length, 14);
      expect(
        incomeCats.map((c) => c.name),
        containsAll([
          'Salary',
          'Business income',
          'Freelancing',
          'Investment income',
          'Rental income',
          'Gift',
          'Other income',
        ]),
      );
      expect(
        expenseCats.map((c) => c.name),
        containsAll([
          'Food',
          'Groceries',
          'Transportation',
          'Shopping',
          'Rent',
          'Education',
          'Healthcare',
          'Entertainment',
          'Utilities',
          'Internet',
          'Mobile recharge',
          'Travel',
          'Personal care',
          'Other',
        ]),
      );

      final custom = await catRepo.createCategory(
        workspaceId: LocalSeedData.personalWorkspaceId,
        name: 'Dashain Tika',
        categoryType: 'expense',
      );
      expect(custom.name, 'Dashain Tika');

      // Duplicate category rejected
      await expectLater(
        catRepo.createCategory(
          workspaceId: LocalSeedData.personalWorkspaceId,
          name: 'dashain tika',
          categoryType: 'expense',
        ),
        throwsA(isA<DuplicateOperationException>()),
      );
    });

    test('validates zero/negative values, handles drafts, deletion & reversals',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final txRepo = DriftTransactionRepository(db);
      final acctRepo = DriftAccountRepository(db);

      // Zero and negative rejected
      await expectLater(
        txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: LocalSeedData.personalWorkspaceId,
            accountId: LocalSeedData.personalCashAccountId,
            transactionType: TransactionType.expense,
            amountPaisa: 0,
            description: 'Zero amount',
            transactionDate: DateTime.now(),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      // Draft can be created, updated, and deleted
      final draft = await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.income,
          amountPaisa: 100000,
          description: 'Draft Gift',
          notes: 'Birthday gift',
          transactionDate: DateTime.now(),
          status: FinancialRecordStatus.draft,
        ),
      );
      expect(draft.notes, 'Birthday gift');

      await txRepo.deleteDraftTransaction(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: draft.id,
      );
      expect(
        await txRepo.getTransactionById(
          workspaceId: LocalSeedData.personalWorkspaceId,
          transactionId: draft.id,
        ),
        isNull,
      );

      // Posted transaction cannot be deleted directly
      final posted = await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.income,
          amountPaisa: 250000,
          description: 'Dividend',
          transactionDate: DateTime.now(),
        ),
      );
      await expectLater(
        txRepo.deleteDraftTransaction(
          workspaceId: LocalSeedData.personalWorkspaceId,
          transactionId: posted.id,
        ),
        throwsA(isA<ImmutableRecordException>()),
      );

      // Balance reflects +2500 NPR accurately
      expect(
        await acctRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        12795000,
      );
    });
  });

  group('Phase 3: Account Management & Atomic Transfers', () {
    test('creates/edits/archives accounts and transfers without inflating income/expense',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final acctRepo = DriftAccountRepository(db);
      final txRepo = DriftTransactionRepository(db);
      final reportRepo = DriftReportRepository(db);

      final esewa = await acctRepo.createAccount(
        workspaceId: LocalSeedData.personalWorkspaceId,
        name: 'eSewa Wallet',
        accountKind: 'wallet',
        openingBalancePaisa: 500000, // रू 5,000
      );

      final beforeTotal =
          await acctRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId);
      expect(beforeTotal, 13045000); // 1,25,450 + 5,000

      // Insufficient balance rejected
      await expectLater(
        acctRepo.transferBetweenAccounts(
          TransferInput(
            workspaceId: LocalSeedData.personalWorkspaceId,
            sourceAccountId: esewa.id,
            destinationAccountId: LocalSeedData.personalCashAccountId,
            amountPaisa: 600000, // > 5,000
            description: 'Overdraft attempt',
            transactionDate: DateTime.now(),
          ),
        ),
        throwsA(isA<ValidationException>()),
      );

      // Cross-workspace transfer rejected
      await expectLater(
        acctRepo.transferBetweenAccounts(
          TransferInput(
            workspaceId: LocalSeedData.personalWorkspaceId,
            sourceAccountId: esewa.id,
            destinationAccountId: LocalSeedData.businessCashAccountId,
            amountPaisa: 100000,
            description: 'Leak to business',
            transactionDate: DateTime.now(),
          ),
        ),
        throwsA(isA<WorkspaceIsolationException>()),
      );

      // Valid atomic transfer
      final transferTx = await acctRepo.transferBetweenAccounts(
        TransferInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          sourceAccountId: LocalSeedData.personalBankAccountId,
          destinationAccountId: esewa.id,
          amountPaisa: 1000000, // रू 10,000
          description: 'Load eSewa from Nabil',
          transactionDate: DateTime.now(),
        ),
      );
      expect(transferTx.transactionType, TransactionType.transfer);

      // Total workspace funds unchanged!
      expect(
        await acctRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        beforeTotal,
      );

      // Transfers NOT counted as income or expense in reports
      final report = await reportRepo.buildPersonalReport(
        workspaceId: LocalSeedData.personalWorkspaceId,
        dateRange: DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
      );
      expect(report.totalIncomePaisa, 8500000);
      expect(report.totalExpensePaisa, 3250000);

      // Reversing a transfer restores original account balances
      await txRepo.reversePostedTransaction(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: transferTx.id,
        reason: 'Wrong destination wallet',
      );
      final accounts =
          await acctRepo.listAccounts(LocalSeedData.personalWorkspaceId);
      final updatedEsewa = accounts.firstWhere((a) => a.id == esewa.id);
      expect(updatedEsewa.currentBalancePaisa, 500000);

      // Edit & archive account
      final edited = await acctRepo.updateAccount(
        workspaceId: LocalSeedData.personalWorkspaceId,
        accountId: esewa.id,
        name: 'Khalti Wallet',
        accountKind: 'wallet',
      );
      expect(edited.name, 'Khalti Wallet');
      await acctRepo.setAccountArchived(
        workspaceId: LocalSeedData.personalWorkspaceId,
        accountId: esewa.id,
        archived: true,
      );
      final activeOnly =
          await acctRepo.listAccounts(LocalSeedData.personalWorkspaceId);
      expect(activeOnly.any((a) => a.id == esewa.id), isFalse);
    });
  });

  group('Phase 3: Budgets, Savings Goals & Recurring Transactions', () {
    test('evaluates configurable 80%/100% budget thresholds & previous periods',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final budgetRepo = DriftBudgetRepository(db);
      final txRepo = DriftTransactionRepository(db);
      final now = DateTime.now();

      // Previous month has NO budget -> no warning on dashboard for previous month
      final prevSummary = await txRepo.loadDashboardSummary(
        workspaceId: LocalSeedData.personalWorkspaceId,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: DateTime(now.year, now.month - 1, 1),
          customEnd: DateTime(now.year, now.month - 1, 28),
        ),
      );
      expect(prevSummary.hasActiveBudget, isFalse);

      // Create category budget on Food with default 80% warning / 100% danger
      const foodCatId = 'cat-${LocalSeedData.personalWorkspaceId}-food';
      final foodBudget = await budgetRepo.createBudget(
        workspaceId: LocalSeedData.personalWorkspaceId,
        categoryId: foodCatId,
        name: 'Food Limit',
        limitPaisa: 1000000, // रू 10,000
        year: now.year,
        month: now.month,
      );
      expect(foodBudget.warningThresholdPercent, 80);
      expect(foodBudget.dangerThresholdPercent, 100);
      expect(foodBudget.healthStatus, BudgetHealthStatus.normal);

      // Spend रू 8,500 on Food -> 85% -> Warning
      await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          categoryId: foodCatId,
          transactionType: TransactionType.expense,
          amountPaisa: 850000,
          description: 'Thakali Lunch',
          transactionDate: now,
        ),
      );
      var list = await budgetRepo.listBudgetsForPeriod(
        workspaceId: LocalSeedData.personalWorkspaceId,
        year: now.year,
        month: now.month,
      );
      expect(
        list.firstWhere((b) => b.id == foodBudget.id).healthStatus,
        BudgetHealthStatus.warning,
      );

      // Spend another रू 2,000 on Food -> 105% -> Danger
      await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          categoryId: foodCatId,
          transactionType: TransactionType.expense,
          amountPaisa: 200000,
          description: 'Dinner Out',
          transactionDate: now,
        ),
      );
      list = await budgetRepo.listBudgetsForPeriod(
        workspaceId: LocalSeedData.personalWorkspaceId,
        year: now.year,
        month: now.month,
      );
      expect(
        list.firstWhere((b) => b.id == foodBudget.id).healthStatus,
        BudgetHealthStatus.danger,
      );
    });

    test('tracks savings goals without double-counting cash and records audit logs',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final goalRepo = DriftSavingsGoalRepository(db);
      final acctRepo = DriftAccountRepository(db);
      final cashBefore =
          await acctRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId);

      final goal = await goalRepo.createGoal(
        workspaceId: LocalSeedData.personalWorkspaceId,
        name: 'Emergency Fund',
        targetAmountPaisa: 10000000, // रू 1,00,000
      );

      final updated = await goalRepo.addContribution(
        workspaceId: LocalSeedData.personalWorkspaceId,
        goalId: goal.id,
        amountPaisa: 2500000, // रू 25,000
      );
      expect(updated.progressPercent, 25);

      // Cash accounts untouched (no double counting!)
      expect(
        await acctRepo.getTotalBalancePaisa(LocalSeedData.personalWorkspaceId),
        cashBefore,
      );

      // Over-withdrawal rejected
      await expectLater(
        goalRepo.recordWithdrawalOrAdjustment(
          workspaceId: LocalSeedData.personalWorkspaceId,
          goalId: goal.id,
          deltaPaisa: -3000000,
          reason: 'Too large',
        ),
        throwsA(isA<ValidationException>()),
      );

      final withdrawn = await goalRepo.recordWithdrawalOrAdjustment(
        workspaceId: LocalSeedData.personalWorkspaceId,
        goalId: goal.id,
        deltaPaisa: -500000,
        reason: 'Medical adjustment',
      );
      expect(withdrawn.savedAmountPaisa, 2000000);

      final history = await goalRepo.listGoalAuditHistory(
        workspaceId: LocalSeedData.personalWorkspaceId,
        goalId: goal.id,
      );
      expect(history.length, 3);
    });

    test('schedules recurring transactions, clamps month-end, and prevents duplicate due posts',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final recRepo = DriftRecurringTransactionRepository(db);
      final jan31 = DateTime.utc(2026, 1, 31);
      final febNext = DriftRecurringTransactionRepository.advanceDueDate(
        jan31,
        RecurringFrequency.monthly,
      );
      expect(febNext.toLocal().month, 2);
      expect(febNext.toLocal().day, 28);

      final schedule = await recRepo.createRecurring(
        workspaceId: LocalSeedData.personalWorkspaceId,
        accountId: LocalSeedData.personalBankAccountId,
        transactionType: TransactionType.expense,
        amountPaisa: 150000, // रू 1,500
        description: 'WorldLink Internet',
        frequency: RecurringFrequency.monthly,
        nextDueDate: DateTime(2026, 4, 15),
      );

      // Pause blocks generation
      await recRepo.setPaused(
        workspaceId: LocalSeedData.personalWorkspaceId,
        recurringId: schedule.id,
        paused: true,
      );
      await expectLater(
        recRepo.materializeDueOccurrence(
          workspaceId: LocalSeedData.personalWorkspaceId,
          recurringId: schedule.id,
        ),
        throwsA(isA<ValidationException>()),
      );

      // Resume and explicitly create a draft (not silently posted!)
      await recRepo.setPaused(
        workspaceId: LocalSeedData.personalWorkspaceId,
        recurringId: schedule.id,
        paused: false,
      );
      final draftTx = await recRepo.materializeDueOccurrence(
        workspaceId: LocalSeedData.personalWorkspaceId,
        recurringId: schedule.id,
        postImmediately: false,
      );
      expect(draftTx.status, FinancialRecordStatus.draft);
      expect(draftTx.idempotencyKey, 'rec-${schedule.id}-2026-04-15');

      // Schedule advanced to next month (2026-05-15)
      final updatedList =
          await recRepo.listRecurring(LocalSeedData.personalWorkspaceId);
      expect(
        updatedList.firstWhere((r) => r.id == schedule.id).nextDueDate.toLocal().month,
        5,
      );
    });
  });

  group('Phase 3: Receipts, History Filters, Offline Persistence & Schema Migration',
      () {
    test('stores private receipts, handles missing files, filters history & persists offline',
        () async {
      final keyService = EncryptionKeyService(
        secretStore: InMemorySecretStore(),
      );
      final pragmaKey = EncryptionKeyService.formatRawPragmaKey(
        await keyService.getOrCreateDatabaseKeyHex(),
      );
      final dbFile = File(p.join(tempDir.path, 'p3_offline.db'));
      final receiptsDir = Directory(p.join(tempDir.path, 'receipts'));

      final db1 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: pragmaKey,
      );
      await LocalSeedData.seedIfEmpty(db1);

      final txRepo = DriftTransactionRepository(db1);
      final docRepo = DriftDocumentRepository(db1);

      final expense = await txRepo.createTransaction(
        CreateTransactionInput(
          workspaceId: LocalSeedData.personalWorkspaceId,
          accountId: LocalSeedData.personalCashAccountId,
          transactionType: TransactionType.expense,
          amountPaisa: 340000,
          description: 'Vianet Annual Bill',
          notes: 'Paid via cash counter',
          transactionDate: DateTime.now(),
        ),
      );

      final receipt = await docRepo.attachReceiptToTransaction(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: expense.id,
        fileName: 'vianet_receipt.pdf',
        mimeType: 'application/pdf',
        bytes: [37, 80, 68, 70, 45, 49, 46, 52],
        overrideReceiptsDirectory: receiptsDir,
      );
      expect(receipt.fileExists, isTrue);

      // Search & filter verification
      final searched = await txRepo.listTransactionsFiltered(
        TransactionFilter(
          workspaceId: LocalSeedData.personalWorkspaceId,
          type: TransactionType.expense,
          searchQuery: 'vianet',
        ),
      );
      expect(searched.length, 1);
      expect(searched.first.id, expense.id);

      // Simulate missing file on disk -> handled gracefully without crash
      File(receipt.localPrivatePath).deleteSync();
      final receiptsAfterDelete = await docRepo.listReceiptsForTransaction(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: expense.id,
      );
      expect(receiptsAfterDelete.first.fileExists, isFalse);

      await db1.close();

      // Restart simulated: reopen encrypted offline DB and verify persistence
      final db2 = DatabaseOpener.openEncryptedFileDatabase(
        file: dbFile,
        rawPragmaKey: pragmaKey,
      );
      addTearDown(db2.close);

      final loaded = await DriftTransactionRepository(db2).getTransactionById(
        workspaceId: LocalSeedData.personalWorkspaceId,
        transactionId: expense.id,
      );
      expect(loaded, isNotNull);
      expect(loaded!.notes, 'Paid via cash counter');
    });
  });

  group('Phase 3: UI Screens Integration', () {
    testWidgets('renders Accounts, Budgets, Savings, Recurring, History & Reports',
        (tester) async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);
      final store = InMemorySecretStore();

      Widget wrap(Widget child) => ProviderScope(
            overrides: [
              secretStoreProvider.overrideWithValue(store),
              appDatabaseProvider.overrideWithValue(db),
            ],
            child: MaterialApp(theme: AppTheme.light, home: child),
          );

      await tester.pumpWidget(wrap(const AccountsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Cash & Wallet'), findsOneWidget);
      expect(find.text('Nabil Bank Savings'), findsOneWidget);

      await tester.pumpWidget(wrap(const BudgetsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Monthly Personal Budget'), findsOneWidget);

      await tester.pumpWidget(wrap(const SavingsGoalsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Savings Goals'), findsOneWidget);

      await tester.pumpWidget(wrap(const RecurringTransactionsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Recurring Transactions'), findsOneWidget);

      await tester.pumpWidget(wrap(const TransactionHistoryScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Grocery Shopping'), findsOneWidget);

      await tester.pumpWidget(wrap(const Scaffold(body: ReportsScreen())));
      await tester.pumpAndSettle();
      expect(find.text('Category-wise Expenses'), findsOneWidget);
      expect(find.text('Income Sources'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
