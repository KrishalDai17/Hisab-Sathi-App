import 'package:drift/drift.dart';
import '../constants/app_constants.dart';
import 'app_database.dart';

/// Deterministic local seed data for first launch so Phase 1 UI screens open
/// immediately with realistic Nepal NPR balances and separate Personal & Business
/// workspaces while remaining 100% persisted in local SQLite.
abstract final class LocalSeedData {
  static const String localUserId = '00000000-0000-4000-8000-000000000001';
  static const String personalWorkspaceId =
      '00000000-0000-4000-8000-000000000101';
  static const String businessWorkspaceId =
      '00000000-0000-4000-8000-000000000201';

  static const String personalCashAccountId =
      '00000000-0000-4000-8000-000000001001';
  static const String personalBankAccountId =
      '00000000-0000-4000-8000-000000001002';

  static const String businessCashAccountId =
      '00000000-0000-4000-8000-000000002001';
  static const String businessSalesAccountId =
      '00000000-0000-4000-8000-000000002002';

  static Future<void> seedIfEmpty(AppDatabase db) async {
    final existingUsers = await db.select(db.userProfiles).get();
    if (existingUsers.isNotEmpty) return;

    final now = DateTime.now().toUtc();

    await db.transaction(() async {
      // 1. Local User Profile (explicitly marked local-only, not verified cloud auth)
      await db.into(db.userProfiles).insert(
            UserProfilesCompanion.insert(
              id: localUserId,
              fullName: 'Ram Kumar',
              email: const Value('ram@gmail.com'),
              phone: const Value('+977-9800000000'),
              preferredLanguage: const Value('en'),
              isLocalOnly: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 2. Personal Workspace & Business Workspace ("Small Shop")
      await db.into(db.workspaces).insert(
            WorkspacesCompanion.insert(
              id: personalWorkspaceId,
              ownerUserId: localUserId,
              name: 'Personal',
              workspaceType: WorkspaceType.personal.value,
              currencyCode: const Value(AppConstants.defaultCurrency),
              isDefault: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.workspaces).insert(
            WorkspacesCompanion.insert(
              id: businessWorkspaceId,
              ownerUserId: localUserId,
              name: 'Small Shop',
              workspaceType: WorkspaceType.business.value,
              businessCategory: const Value('Retail & Kirana'),
              currencyCode: const Value(AppConstants.defaultCurrency),
              isDefault: const Value(false),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 3. Memberships & Settings per Workspace
      for (final wsId in [personalWorkspaceId, businessWorkspaceId]) {
        await db.into(db.workspaceMembers).insert(
              WorkspaceMembersCompanion.insert(
                id: 'member-$wsId',
                workspaceId: wsId,
                userId: localUserId,
                role: const Value('owner'),
                membershipStatus: const Value('active'),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db.into(db.workspaceSettings).insert(
              WorkspaceSettingsCompanion.insert(
                id: 'settings-$wsId',
                workspaceId: wsId,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // 4. Workspace-specific Accounts
      // Opening balance + net monthly flows = NPR 1,25,450 (12,545,000 paisa)
      // Personal flows below: Income 85,000 (35,000 Salary + 8,000 Freelance + 42,000 Bonus),
      // Expenses 32,500 (1,200 Grocery + 2,300 NEA + 4,500 Online + 24,500 Rent/Household).
      // Net flow = +52,500 -> Opening 72,950 -> Current = 1,25,450 NPR!
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: personalCashAccountId,
              workspaceId: personalWorkspaceId,
              name: 'Cash & Wallet',
              accountKind: 'cash',
              code: const Value('1001'),
              openingBalancePaisa: const Value(2295000), // रू 22,950
              currentBalancePaisa: const Value(3945000), // रू 39,450
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: personalBankAccountId,
              workspaceId: personalWorkspaceId,
              name: 'Nabil Bank Savings',
              accountKind: 'bank',
              code: const Value('1002'),
              openingBalancePaisa: const Value(5000000), // रू 50,000
              currentBalancePaisa: const Value(8600000), // रू 86,000
              createdAt: now,
              updatedAt: now,
            ),
          );

      // Business workspace isolated accounts
      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: businessCashAccountId,
              workspaceId: businessWorkspaceId,
              name: 'Shop Cash Drawer',
              accountKind: 'asset',
              code: const Value('1101'),
              openingBalancePaisa: const Value(24000000),
              currentBalancePaisa: const Value(24500000), // रू 2,45,000
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.accounts).insert(
            AccountsCompanion.insert(
              id: businessSalesAccountId,
              workspaceId: businessWorkspaceId,
              name: 'Sales Revenue',
              accountKind: 'revenue',
              code: const Value('4001'),
              openingBalancePaisa: const Value(0),
              currentBalancePaisa: const Value(500000),
              isSystemAccount: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 5. Categories (Personal & Business isolated)
      const catGroceries = 'cat-pers-groceries';
      const catSalary = 'cat-pers-salary';
      const catUtilities = 'cat-pers-utilities';
      const catShopping = 'cat-pers-shopping';
      const catFreelance = 'cat-pers-freelance';
      const catHousehold = 'cat-pers-household';
      const catBizSales = 'cat-biz-sales';
      const catBizPurchases = 'cat-biz-purchases';

      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catGroceries,
              workspaceId: personalWorkspaceId,
              name: 'Groceries',
              nameNe: const Value('किराना'),
              categoryType: 'expense',
              iconName: const Value('shopping_cart'),
              colorHex: const Value('#14593E'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catSalary,
              workspaceId: personalWorkspaceId,
              name: 'Salary',
              nameNe: const Value('तलब'),
              categoryType: 'income',
              iconName: const Value('wallet'),
              colorHex: const Value('#187A4E'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catUtilities,
              workspaceId: personalWorkspaceId,
              name: 'Utilities',
              nameNe: const Value('बिजुली / पानी'),
              categoryType: 'expense',
              iconName: const Value('bolt'),
              colorHex: const Value('#CF3131'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catShopping,
              workspaceId: personalWorkspaceId,
              name: 'Shopping',
              nameNe: const Value('किनमेल'),
              categoryType: 'expense',
              iconName: const Value('shopping_bag'),
              colorHex: const Value('#2563EB'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catFreelance,
              workspaceId: personalWorkspaceId,
              name: 'Freelance',
              nameNe: const Value('फ्रिल्यान्स'),
              categoryType: 'income',
              iconName: const Value('laptop'),
              colorHex: const Value('#E09112'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catHousehold,
              workspaceId: personalWorkspaceId,
              name: 'Household & Rent',
              nameNe: const Value('घरभाडा'),
              categoryType: 'expense',
              iconName: const Value('home'),
              colorHex: const Value('#CF3131'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catBizSales,
              workspaceId: businessWorkspaceId,
              name: 'Daily Sales',
              nameNe: const Value('दैनिक बिक्री'),
              categoryType: 'income',
              iconName: const Value('storefront'),
              colorHex: const Value('#187A4E'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: catBizPurchases,
              workspaceId: businessWorkspaceId,
              name: 'Stock Purchase',
              nameNe: const Value('सामान खरिद'),
              categoryType: 'expense',
              iconName: const Value('inventory'),
              colorHex: const Value('#CF3131'),
              isSystem: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 6. Personal Monthly Budget: NPR 45,000 -> 32,500 spent = 72%
      await db.into(db.budgets).insert(
            BudgetsCompanion.insert(
              id: 'budget-pers-monthly',
              workspaceId: personalWorkspaceId,
              name: 'Monthly Personal Budget',
              limitPaisa: 4500000, // रू 45,000
              periodType: const Value('monthly'),
              year: now.year,
              month: now.month,
              alertThresholdPercent: const Value(70),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // 7. Personal Transactions (Income = 85,000 NPR, Expense = 32,500 NPR)
      final txList = [
        TransactionsCompanion.insert(
          id: 'seed-tx-1',
          workspaceId: personalWorkspaceId,
          accountId: personalCashAccountId,
          categoryId: const Value(catGroceries),
          transactionType: TransactionType.expense.value,
          amountPaisa: 120000, // रू 1,200
          description: 'Grocery Shopping',
          transactionDate: now.subtract(const Duration(hours: 2)),
          idempotencyKey: 'seed-tx-1',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-2',
          workspaceId: personalWorkspaceId,
          accountId: personalBankAccountId,
          categoryId: const Value(catSalary),
          transactionType: TransactionType.income.value,
          amountPaisa: 3500000, // रू 35,000
          description: 'Salary',
          transactionDate: now.subtract(const Duration(days: 1)),
          idempotencyKey: 'seed-tx-2',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-3',
          workspaceId: personalWorkspaceId,
          accountId: personalCashAccountId,
          categoryId: const Value(catUtilities),
          transactionType: TransactionType.expense.value,
          amountPaisa: 230000, // रू 2,300
          description: 'Electricity Bill (NEA)',
          transactionDate: now.subtract(const Duration(days: 2)),
          idempotencyKey: 'seed-tx-3',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-4',
          workspaceId: personalWorkspaceId,
          accountId: personalBankAccountId,
          categoryId: const Value(catShopping),
          transactionType: TransactionType.expense.value,
          amountPaisa: 450000, // रू 4,500
          description: 'Online Purchase',
          transactionDate: now.subtract(const Duration(days: 4)),
          idempotencyKey: 'seed-tx-4',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-5',
          workspaceId: personalWorkspaceId,
          accountId: personalCashAccountId,
          categoryId: const Value(catFreelance),
          transactionType: TransactionType.income.value,
          amountPaisa: 800000, // रू 8,000
          description: 'Freelance Work',
          transactionDate: now.subtract(const Duration(days: 5)),
          idempotencyKey: 'seed-tx-5',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-6',
          workspaceId: personalWorkspaceId,
          accountId: personalBankAccountId,
          categoryId: const Value(catSalary),
          transactionType: TransactionType.income.value,
          amountPaisa: 4200000, // रू 42,000
          description: 'Consulting Retainer',
          transactionDate: now.subtract(const Duration(days: 7)),
          idempotencyKey: 'seed-tx-6',
          createdAt: now,
          updatedAt: now,
        ),
        TransactionsCompanion.insert(
          id: 'seed-tx-7',
          workspaceId: personalWorkspaceId,
          accountId: personalBankAccountId,
          categoryId: const Value(catHousehold),
          transactionType: TransactionType.expense.value,
          amountPaisa: 2450000, // रू 24,500
          description: 'Monthly Rent & Household',
          transactionDate: now.subtract(const Duration(days: 8)),
          idempotencyKey: 'seed-tx-7',
          createdAt: now,
          updatedAt: now,
        ),
        // Separate Business Workspace Transactions
        TransactionsCompanion.insert(
          id: 'seed-biz-tx-1',
          workspaceId: businessWorkspaceId,
          accountId: businessCashAccountId,
          categoryId: const Value(catBizSales),
          transactionType: TransactionType.income.value,
          amountPaisa: 500000, // रू 5,000
          description: 'Sale to Customer',
          transactionDate: now.subtract(const Duration(hours: 1)),
          idempotencyKey: 'seed-biz-tx-1',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      for (final item in txList) {
        await db.into(db.transactions).insert(item);
      }

      // 8. Sample Balanced Double-Entry Journal Entry in Business Workspace
      const journalId = 'seed-je-1';
      await db.into(db.journalEntries).insert(
            JournalEntriesCompanion.insert(
              id: journalId,
              workspaceId: businessWorkspaceId,
              description: 'Cash sale to customer (Small Shop)',
              transactionDate: now.subtract(const Duration(hours: 1)),
              status: const Value('posted'),
              idempotencyKey: 'seed-je-1',
              sourceEntityType: const Value('transaction'),
              sourceEntityId: const Value('seed-biz-tx-1'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await db.into(db.journalLines).insert(
            JournalLinesCompanion.insert(
              id: 'seed-jl-1',
              journalEntryId: journalId,
              workspaceId: businessWorkspaceId,
              accountId: businessCashAccountId,
              debitAmountPaisa: const Value(500000),
              creditAmountPaisa: const Value(0),
              lineMemo: const Value('Cash received'),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.journalLines).insert(
            JournalLinesCompanion.insert(
              id: 'seed-jl-2',
              journalEntryId: journalId,
              workspaceId: businessWorkspaceId,
              accountId: businessSalesAccountId,
              debitAmountPaisa: const Value(0),
              creditAmountPaisa: const Value(500000),
              lineMemo: const Value('Shop sales revenue'),
              createdAt: now,
              updatedAt: now,
            ),
          );
    });
  }
}
