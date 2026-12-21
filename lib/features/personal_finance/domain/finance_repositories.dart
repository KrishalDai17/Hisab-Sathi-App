import 'dart:io';
import '../../../core/constants/app_constants.dart';
import '../../accounting/domain/journal_models.dart';
import 'finance_models.dart';

abstract interface class AccountRepository {
  Future<List<AccountEntity>> listAccounts(
    String workspaceId, {
    bool includeArchived = false,
  });

  Stream<List<AccountEntity>> watchAccounts(
    String workspaceId, {
    bool includeArchived = false,
  });

  Future<AccountEntity> createAccount({
    required String workspaceId,
    required String name,
    required String accountKind,
    int openingBalancePaisa = 0,
    String? code,
  });

  Future<AccountEntity> updateAccount({
    required String workspaceId,
    required String accountId,
    required String name,
    required String accountKind,
  });

  Future<void> setAccountArchived({
    required String workspaceId,
    required String accountId,
    required bool archived,
  });

  /// Atomically moves [amountPaisa] between two accounts in the same workspace
  /// without counting the transfer as income or expense.
  Future<TransactionEntity> transferBetweenAccounts(TransferInput input);

  /// Computes exact total balance in integer paisa for [workspaceId].
  Future<int> getTotalBalancePaisa(String workspaceId);
}

abstract interface class CategoryRepository {
  Future<List<CategoryEntity>> listCategories(String workspaceId);

  Stream<List<CategoryEntity>> watchCategories(String workspaceId);

  Future<CategoryEntity> createCategory({
    required String workspaceId,
    required String name,
    String? nameNe,
    required String categoryType,
    String iconName = 'category',
    String colorHex = '#14593E',
  });

  Future<void> ensureDefaultPersonalCategories(String workspaceId);
}

abstract interface class TransactionRepository {
  /// Creates a draft or posted transaction atomically alongside account balance
  /// updates, audit logging, and a transactional sync outbox event.
  Future<TransactionEntity> createTransaction(CreateTransactionInput input);

  Future<TransactionEntity?> getTransactionById({
    required String workspaceId,
    required String transactionId,
  });

  Future<List<TransactionEntity>> listTransactions({
    required String workspaceId,
    int limit = 50,
  });

  Future<List<TransactionEntity>> listTransactionsFiltered(
    TransactionFilter filter,
  );

  Stream<List<TransactionEntity>> watchTransactions({
    required String workspaceId,
    int limit = 50,
  });

  /// Updates only `draft` transactions. Rejects mutation of `posted` or
  /// `reversed` transactions with [ImmutableRecordException].
  Future<TransactionEntity> updateDraftTransaction(
    UpdateDraftTransactionInput input,
  );

  /// Permanently deletes an unposted `draft` transaction. Rejects `posted` or
  /// `reversed` transactions with [ImmutableRecordException].
  Future<void> deleteDraftTransaction({
    required String workspaceId,
    required String transactionId,
  });

  /// Records an equal-and-opposite reversal transaction instead of deleting
  /// or mutating a posted financial record.
  Future<TransactionEntity> reversePostedTransaction({
    required String workspaceId,
    required String transactionId,
    required String reason,
    String? idempotencyKey,
  });

  Future<List<AuditLogEntity>> listEntityAuditLogs({
    required String workspaceId,
    required String entityId,
  });

  /// Aggregates exact integer paisa balances, period income/expenses,
  /// budget utilization percentage, category breakdown, and recent transactions.
  Future<WorkspaceDashboardSummary> loadDashboardSummary({
    required String workspaceId,
    DateRangeFilter? dateRange,
  });
}

abstract interface class BudgetRepository {
  Future<List<BudgetEntity>> listBudgetsForPeriod({
    required String workspaceId,
    required int year,
    required int month,
  });

  Stream<List<BudgetEntity>> watchBudgetsForPeriod({
    required String workspaceId,
    required int year,
    required int month,
  });

  Future<BudgetEntity> createBudget({
    required String workspaceId,
    String? categoryId,
    required String name,
    required int limitPaisa,
    required int year,
    required int month,
    int warningThresholdPercent = 80,
    int dangerThresholdPercent = 100,
  });

  Future<BudgetEntity> updateBudget({
    required String workspaceId,
    required String budgetId,
    required String name,
    required int limitPaisa,
    int? warningThresholdPercent,
    int? dangerThresholdPercent,
  });

  Future<void> deleteBudget({
    required String workspaceId,
    required String budgetId,
  });
}

abstract interface class SavingsGoalRepository {
  Future<List<SavingsGoalEntity>> listGoals(String workspaceId);

  Stream<List<SavingsGoalEntity>> watchGoals(String workspaceId);

  Future<SavingsGoalEntity> createGoal({
    required String workspaceId,
    required String name,
    required int targetAmountPaisa,
    DateTime? targetDate,
    int initialSavedPaisa = 0,
  });

  /// Tracks a goal contribution without modifying cash account balances
  /// unless the caller explicitly initiates a separate account transfer.
  Future<SavingsGoalEntity> addContribution({
    required String workspaceId,
    required String goalId,
    required int amountPaisa,
    String? note,
  });

  Future<SavingsGoalEntity> recordWithdrawalOrAdjustment({
    required String workspaceId,
    required String goalId,
    required int deltaPaisa,
    required String reason,
  });

  Future<List<AuditLogEntity>> listGoalAuditHistory({
    required String workspaceId,
    required String goalId,
  });
}

abstract interface class RecurringTransactionRepository {
  Future<List<RecurringTransactionEntity>> listRecurring(String workspaceId);

  Stream<List<RecurringTransactionEntity>> watchRecurring(String workspaceId);

  Future<RecurringTransactionEntity> createRecurring({
    required String workspaceId,
    required String accountId,
    String? categoryId,
    required TransactionType transactionType,
    required int amountPaisa,
    required String description,
    required RecurringFrequency frequency,
    required DateTime nextDueDate,
  });

  Future<RecurringTransactionEntity> updateRecurring({
    required String workspaceId,
    required String recurringId,
    String? accountId,
    String? categoryId,
    int? amountPaisa,
    String? description,
    RecurringFrequency? frequency,
    DateTime? nextDueDate,
  });

  Future<void> setPaused({
    required String workspaceId,
    required String recurringId,
    required bool paused,
  });

  Future<void> cancelRecurring({
    required String workspaceId,
    required String recurringId,
  });

  /// Explicitly materializes the due occurrence (either as a `draft` or `posted`
  /// after user confirmation) with a deterministic cycle idempotency key so
  /// duplicate executions cannot post twice for the same due date.
  Future<TransactionEntity> materializeDueOccurrence({
    required String workspaceId,
    required String recurringId,
    bool postImmediately = false,
  });
}

abstract interface class DocumentRepository {
  Future<ReceiptDocumentEntity> attachReceiptToTransaction({
    required String workspaceId,
    required String transactionId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
    Directory? overrideReceiptsDirectory,
  });

  Future<List<ReceiptDocumentEntity>> listReceiptsForTransaction({
    required String workspaceId,
    required String transactionId,
  });

  Future<void> removeReceipt({
    required String workspaceId,
    required String documentId,
  });
}

abstract interface class ReportRepository {
  Future<PersonalReportData> buildPersonalReport({
    required String workspaceId,
    required DateRangeFilter dateRange,
  });
}
