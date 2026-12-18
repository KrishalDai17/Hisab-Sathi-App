import '../../../core/constants/app_constants.dart';

class AccountEntity {
  const AccountEntity({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.accountKind,
    this.code,
    required this.openingBalancePaisa,
    required this.currentBalancePaisa,
    required this.currencyCode,
    required this.isSystemAccount,
    required this.isArchived,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String accountKind;
  final String? code;
  final int openingBalancePaisa;
  final int currentBalancePaisa;
  final String currencyCode;
  final bool isSystemAccount;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;
  final DateTime? deletedAt;
}

class CategoryEntity {
  const CategoryEntity({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.nameNe,
    required this.categoryType,
    required this.iconName,
    required this.colorHex,
    required this.isSystem,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String? nameNe;
  final String categoryType;
  final String iconName;
  final String colorHex;
  final bool isSystem;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;
}

class TransactionEntity {
  const TransactionEntity({
    required this.id,
    required this.workspaceId,
    required this.accountId,
    this.categoryId,
    this.categoryName,
    this.categoryIconName,
    this.categoryColorHex,
    required this.transactionType,
    required this.amountPaisa,
    required this.description,
    required this.transactionDate,
    required this.status,
    this.reversedTransactionId,
    required this.idempotencyKey,
    required this.currencyCode,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String accountId;
  final String? categoryId;
  final String? categoryName;
  final String? categoryIconName;
  final String? categoryColorHex;
  final TransactionType transactionType;

  /// Exact monetary amount in integer paisa (1 NPR = 100 paisa).
  final int amountPaisa;
  final String description;
  final DateTime transactionDate;
  final FinancialRecordStatus status;
  final String? reversedTransactionId;
  final String idempotencyKey;
  final String currencyCode;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;
  final DateTime? deletedAt;
}

class CreateTransactionInput {
  const CreateTransactionInput({
    required this.workspaceId,
    required this.accountId,
    this.categoryId,
    required this.transactionType,
    required this.amountPaisa,
    required this.description,
    required this.transactionDate,
    this.status = FinancialRecordStatus.posted,
    this.idempotencyKey,
  });

  final String workspaceId;
  final String accountId;
  final String? categoryId;
  final TransactionType transactionType;
  final int amountPaisa;
  final String description;
  final DateTime transactionDate;
  final FinancialRecordStatus status;
  final String? idempotencyKey;
}

class UpdateDraftTransactionInput {
  const UpdateDraftTransactionInput({
    required this.workspaceId,
    required this.transactionId,
    this.accountId,
    this.categoryId,
    this.transactionType,
    this.amountPaisa,
    this.description,
    this.transactionDate,
    this.postImmediately = false,
  });

  final String workspaceId;
  final String transactionId;
  final String? accountId;
  final String? categoryId;
  final TransactionType? transactionType;
  final int? amountPaisa;
  final String? description;
  final DateTime? transactionDate;
  final bool postImmediately;
}

class WorkspaceDashboardSummary {
  const WorkspaceDashboardSummary({
    required this.workspaceId,
    required this.totalBalancePaisa,
    required this.monthlyIncomePaisa,
    required this.monthlyExpensePaisa,
    required this.monthlyBudgetLimitPaisa,
    required this.budgetUsedPercent,
    required this.recentTransactions,
  });

  final String workspaceId;
  final int totalBalancePaisa;
  final int monthlyIncomePaisa;
  final int monthlyExpensePaisa;
  final int monthlyBudgetLimitPaisa;
  final int budgetUsedPercent;
  final List<TransactionEntity> recentTransactions;
}
