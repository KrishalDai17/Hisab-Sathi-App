import 'finance_models.dart';

abstract interface class AccountRepository {
  Future<List<AccountEntity>> listAccounts(String workspaceId);

  Stream<List<AccountEntity>> watchAccounts(String workspaceId);

  Future<AccountEntity> createAccount({
    required String workspaceId,
    required String name,
    required String accountKind,
    int openingBalancePaisa = 0,
    String? code,
  });

  /// Computes exact total balance in integer paisa for [workspaceId].
  Future<int> getTotalBalancePaisa(String workspaceId);
}

abstract interface class CategoryRepository {
  Future<List<CategoryEntity>> listCategories(String workspaceId);

  Future<CategoryEntity> createCategory({
    required String workspaceId,
    required String name,
    String? nameNe,
    required String categoryType,
    String iconName = 'category',
    String colorHex = '#14593E',
  });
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

  Stream<List<TransactionEntity>> watchTransactions({
    required String workspaceId,
    int limit = 50,
  });

  /// Updates only `draft` transactions. Rejects mutation of `posted` or
  /// `reversed` transactions with [ImmutableRecordException].
  Future<TransactionEntity> updateDraftTransaction(
    UpdateDraftTransactionInput input,
  );

  /// Records an equal-and-opposite reversal transaction instead of deleting
  /// or mutating a posted financial record.
  Future<TransactionEntity> reversePostedTransaction({
    required String workspaceId,
    required String transactionId,
    required String reason,
    String? idempotencyKey,
  });

  /// Aggregates exact integer paisa balances, monthly income/expenses,
  /// budget utilization percentage, and recent transactions for [workspaceId].
  Future<WorkspaceDashboardSummary> loadDashboardSummary({
    required String workspaceId,
    DateTime? referenceMonth,
  });
}
