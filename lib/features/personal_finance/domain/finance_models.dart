import '../../../core/constants/app_constants.dart';

enum DatePeriodPreset {
  today('Today'),
  thisWeek('This Week'),
  thisMonth('This Month'),
  thisYear('This Year'),
  custom('Custom');

  const DatePeriodPreset(this.label);
  final String label;
}

class DateRangeFilter {
  const DateRangeFilter({
    required this.preset,
    required this.startInclusive,
    required this.endExclusive,
  });

  final DatePeriodPreset preset;
  final DateTime startInclusive;
  final DateTime endExclusive;

  factory DateRangeFilter.fromPreset(
    DatePeriodPreset preset, {
    DateTime? now,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    final ref = (now ?? DateTime.now()).toLocal();
    final todayStart = DateTime(ref.year, ref.month, ref.day);
    switch (preset) {
      case DatePeriodPreset.today:
        return DateRangeFilter(
          preset: preset,
          startInclusive: todayStart.toUtc(),
          endExclusive: todayStart.add(const Duration(days: 1)).toUtc(),
        );
      case DatePeriodPreset.thisWeek:
        // Nepal week runs Sunday–Saturday or Monday–Sunday; use Monday start
        // consistent with ISO calendars, inclusive of today.
        final daysSinceMonday = ref.weekday - DateTime.monday;
        final weekStart = todayStart.subtract(Duration(days: daysSinceMonday));
        return DateRangeFilter(
          preset: preset,
          startInclusive: weekStart.toUtc(),
          endExclusive: weekStart.add(const Duration(days: 7)).toUtc(),
        );
      case DatePeriodPreset.thisMonth:
        final monthStart = DateTime(ref.year, ref.month, 1);
        final nextMonth = ref.month == 12
            ? DateTime(ref.year + 1, 1, 1)
            : DateTime(ref.year, ref.month + 1, 1);
        return DateRangeFilter(
          preset: preset,
          startInclusive: monthStart.toUtc(),
          endExclusive: nextMonth.toUtc(),
        );
      case DatePeriodPreset.thisYear:
        final yearStart = DateTime(ref.year, 1, 1);
        final nextYear = DateTime(ref.year + 1, 1, 1);
        return DateRangeFilter(
          preset: preset,
          startInclusive: yearStart.toUtc(),
          endExclusive: nextYear.toUtc(),
        );
      case DatePeriodPreset.custom:
        final s = customStart ?? todayStart;
        final e = customEnd ?? todayStart;
        final normStart = DateTime(s.year, s.month, s.day);
        final normEndExclusive =
            DateTime(e.year, e.month, e.day).add(const Duration(days: 1));
        return DateRangeFilter(
          preset: preset,
          startInclusive: normStart.toUtc(),
          endExclusive: normEndExclusive.toUtc(),
        );
    }
  }
}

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
  final String accountKind; // cash | bank | wallet | other | ...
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
    this.accountName,
    this.destinationAccountId,
    this.destinationAccountName,
    this.transferGroupId,
    this.categoryId,
    this.categoryName,
    this.categoryIconName,
    this.categoryColorHex,
    required this.transactionType,
    required this.amountPaisa,
    required this.description,
    this.notes,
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
  final String? accountName;
  final String? destinationAccountId;
  final String? destinationAccountName;
  final String? transferGroupId;
  final String? categoryId;
  final String? categoryName;
  final String? categoryIconName;
  final String? categoryColorHex;
  final TransactionType transactionType;

  /// Exact monetary amount in integer paisa (1 NPR = 100 paisa).
  final int amountPaisa;
  final String description;
  final String? notes;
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
    this.notes,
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
  final String? notes;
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
    this.notes,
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
  final String? notes;
  final DateTime? transactionDate;
  final bool postImmediately;
}

class TransferInput {
  const TransferInput({
    required this.workspaceId,
    required this.sourceAccountId,
    required this.destinationAccountId,
    required this.amountPaisa,
    required this.description,
    this.notes,
    required this.transactionDate,
    this.idempotencyKey,
  });

  final String workspaceId;
  final String sourceAccountId;
  final String destinationAccountId;
  final int amountPaisa;
  final String description;
  final String? notes;
  final DateTime transactionDate;
  final String? idempotencyKey;
}

enum TransactionSortOrder {
  dateDesc('Newest First'),
  dateAsc('Oldest First'),
  amountDesc('Highest Amount'),
  amountAsc('Lowest Amount');

  const TransactionSortOrder(this.label);
  final String label;
}

class TransactionFilter {
  const TransactionFilter({
    required this.workspaceId,
    this.type,
    this.dateRange,
    this.categoryId,
    this.accountId,
    this.searchQuery,
    this.sortOrder = TransactionSortOrder.dateDesc,
    this.limit = 40,
    this.offset = 0,
  });

  final String workspaceId;
  final TransactionType? type;
  final DateRangeFilter? dateRange;
  final String? categoryId;
  final String? accountId;
  final String? searchQuery;
  final TransactionSortOrder sortOrder;
  final int limit;
  final int offset;
}

enum BudgetHealthStatus { normal, warning, danger }

class BudgetEntity {
  const BudgetEntity({
    required this.id,
    required this.workspaceId,
    this.categoryId,
    this.categoryName,
    required this.name,
    required this.limitPaisa,
    required this.spentPaisa,
    required this.remainingPaisa,
    required this.utilizationPercent,
    required this.periodType,
    required this.year,
    required this.month,
    required this.warningThresholdPercent,
    required this.dangerThresholdPercent,
    required this.healthStatus,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String? categoryId;
  final String? categoryName;
  final String name;
  final int limitPaisa;
  final int spentPaisa;
  final int remainingPaisa;
  final int utilizationPercent;
  final String periodType;
  final int year;
  final int month;
  final int warningThresholdPercent;
  final int dangerThresholdPercent;
  final BudgetHealthStatus healthStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class SavingsGoalEntity {
  const SavingsGoalEntity({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.targetAmountPaisa,
    required this.savedAmountPaisa,
    this.targetDate,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final int targetAmountPaisa;
  final int savedAmountPaisa;
  final DateTime? targetDate;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isCompleted => savedAmountPaisa >= targetAmountPaisa;

  int get progressPercent => targetAmountPaisa > 0
      ? ((savedAmountPaisa * 100) ~/ targetAmountPaisa).clamp(0, 100)
      : 0;
}

enum RecurringFrequency {
  daily('daily', 'Daily'),
  weekly('weekly', 'Weekly'),
  monthly('monthly', 'Monthly'),
  yearly('yearly', 'Yearly');

  const RecurringFrequency(this.value, this.label);
  final String value;
  final String label;

  static RecurringFrequency fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => RecurringFrequency.monthly,
      );
}

class RecurringTransactionEntity {
  const RecurringTransactionEntity({
    required this.id,
    required this.workspaceId,
    required this.accountId,
    this.accountName,
    this.categoryId,
    this.categoryName,
    required this.transactionType,
    required this.amountPaisa,
    required this.description,
    required this.frequency,
    required this.nextDueDate,
    this.lastGeneratedDueDate,
    required this.isActive,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String accountId;
  final String? accountName;
  final String? categoryId;
  final String? categoryName;
  final TransactionType transactionType;
  final int amountPaisa;
  final String description;
  final RecurringFrequency frequency;
  final DateTime nextDueDate;
  final DateTime? lastGeneratedDueDate;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isDueNow {
    if (!isActive) return false;
    final now = DateTime.now().toLocal();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    return !nextDueDate.toLocal().isAfter(endOfToday);
  }
}

class ReceiptDocumentEntity {
  const ReceiptDocumentEntity({
    required this.id,
    required this.workspaceId,
    required this.linkedEntityType,
    required this.linkedEntityId,
    required this.fileName,
    required this.mimeType,
    required this.localPrivatePath,
    required this.sha256Checksum,
    required this.sizeBytes,
    required this.createdAt,
    required this.fileExists,
  });

  final String id;
  final String workspaceId;
  final String linkedEntityType;
  final String linkedEntityId;
  final String fileName;
  final String mimeType;
  final String localPrivatePath;
  final String sha256Checksum;
  final int sizeBytes;
  final DateTime createdAt;
  final bool fileExists;
}

class CategoryBreakdownItem {
  const CategoryBreakdownItem({
    required this.categoryId,
    required this.categoryName,
    required this.colorHex,
    required this.iconName,
    required this.totalPaisa,
    required this.percentage,
  });

  final String? categoryId;
  final String categoryName;
  final String colorHex;
  final String iconName;
  final int totalPaisa;
  final int percentage;
}

class PeriodTrendPoint {
  const PeriodTrendPoint({
    required this.label,
    required this.incomePaisa,
    required this.expensePaisa,
  });

  final String label;
  final int incomePaisa;
  final int expensePaisa;
}

class PersonalReportData {
  const PersonalReportData({
    required this.workspaceId,
    required this.dateRange,
    required this.totalIncomePaisa,
    required this.totalExpensePaisa,
    required this.netSavingsPaisa,
    required this.expenseByCategory,
    required this.incomeByCategory,
    required this.accounts,
    required this.trendPoints,
    required this.budgets,
  });

  final String workspaceId;
  final DateRangeFilter dateRange;
  final int totalIncomePaisa;
  final int totalExpensePaisa;
  final int netSavingsPaisa;
  final List<CategoryBreakdownItem> expenseByCategory;
  final List<CategoryBreakdownItem> incomeByCategory;
  final List<AccountEntity> accounts;
  final List<PeriodTrendPoint> trendPoints;
  final List<BudgetEntity> budgets;
}

class WorkspaceDashboardSummary {
  const WorkspaceDashboardSummary({
    required this.workspaceId,
    required this.dateRange,
    required this.totalBalancePaisa,
    required this.monthlyIncomePaisa,
    required this.monthlyExpensePaisa,
    required this.monthlyBudgetLimitPaisa,
    required this.budgetUsedPercent,
    required this.budgetHealthStatus,
    required this.hasActiveBudget,
    required this.recentTransactions,
    required this.accounts,
    required this.expenseBreakdown,
    required this.budgets,
    required this.savingsGoals,
    required this.dueRecurringCount,
  });

  final String workspaceId;
  final DateRangeFilter dateRange;
  final int totalBalancePaisa;
  final int monthlyIncomePaisa;
  final int monthlyExpensePaisa;
  final int monthlyBudgetLimitPaisa;
  final int budgetUsedPercent;
  final BudgetHealthStatus budgetHealthStatus;
  final bool hasActiveBudget;
  final List<TransactionEntity> recentTransactions;
  final List<AccountEntity> accounts;
  final List<CategoryBreakdownItem> expenseBreakdown;
  final List<BudgetEntity> budgets;
  final List<SavingsGoalEntity> savingsGoals;
  final int dueRecurringCount;
}
