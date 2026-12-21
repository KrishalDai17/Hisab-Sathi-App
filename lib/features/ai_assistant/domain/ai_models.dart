import '../../personal_finance/domain/finance_models.dart';

enum AiLanguageMode {
  nepali('ne-NP', 'नेपाली'),
  mixed('ne-NP', 'Mixed'),
  english('en-US', 'English');

  const AiLanguageMode(this.sttLocaleId, this.label);
  final String sttLocaleId;
  final String label;
}

enum AiIntentType {
  // Personal Finance Write Actions (always require confirmation)
  addPersonalExpense('add_personal_expense', 'Add Personal Expense', true),
  addPersonalIncome('add_personal_income', 'Add Personal Income', true),
  personalTransfer('personal_transfer', 'Account Transfer', true),

  // Personal Finance Read Queries
  queryBalance('query_balance', 'Check Balance', false),
  queryTodayExpense('query_today_expense', "Today's Expenses", false),
  queryMonthlyExpense('query_monthly_expense', 'Period Expenses', false),
  queryIncome('query_income', 'Income Summary', false),
  queryTopExpenseCategory(
    'query_top_expense_category',
    'Top Expense Category',
    false,
  ),
  querySavingsProgress('query_savings_progress', 'Savings Progress', false),
  queryBudgetStatus('query_budget_status', 'Budget Status', false),
  queryTransactions('query_transactions', 'Transaction Search & History', false),
  querySpendingTrends('query_spending_trends', 'Spending Trends', false),

  // Business Accounting Write Actions (always require confirmation)
  createSalesInvoice('create_sales_invoice', 'Create Sales Invoice', true),
  recordCustomerPayment(
    'record_customer_payment',
    'Record Customer Payment',
    true,
  ),
  recordPurchase('record_purchase', 'Record Purchase', true),
  recordBusinessExpense('record_business_expense', 'Record Business Expense', true),

  // Business Accounting Read Queries
  queryCustomerDue('query_customer_due', 'Customer Outstanding Due', false),
  querySupplierDue('query_supplier_due', 'Supplier Outstanding Due', false),
  queryInventory('query_inventory', 'Inventory Status', false),
  queryLowStock('query_low_stock', 'Low Stock Alerts', false),
  queryMonthlySales('query_monthly_sales', 'Sales Summary', false),
  queryBusinessProfit('query_business_profit', 'Business Profit & Loss', false),
  searchInvoices('search_invoices', 'Search Invoices', false),
  showCustomerLedger('show_customer_ledger', 'Customer Ledger', false),

  // Clarification / Fallback
  clarificationNeeded('clarification_needed', 'Needs Clarification', false),
  unknown('unknown', 'Unknown', false);

  const AiIntentType(this.value, this.label, this.isWriteAction);
  final String value;
  final String label;
  final bool isWriteAction;

  bool get isBusinessIntent => switch (this) {
        AiIntentType.createSalesInvoice ||
        AiIntentType.recordCustomerPayment ||
        AiIntentType.recordPurchase ||
        AiIntentType.recordBusinessExpense ||
        AiIntentType.queryCustomerDue ||
        AiIntentType.querySupplierDue ||
        AiIntentType.queryInventory ||
        AiIntentType.queryLowStock ||
        AiIntentType.queryMonthlySales ||
        AiIntentType.queryBusinessProfit ||
        AiIntentType.searchInvoices ||
        AiIntentType.showCustomerLedger =>
          true,
        _ => false,
      };
}

enum AiAmbiguityType {
  customer,
  supplier,
  businessWorkspace,
  account,
  category,
  dateConfirmation,
}

class AiAmbiguityOption {
  const AiAmbiguityOption({
    required this.id,
    required this.label,
    this.subtitle,
  });

  final String id;
  final String label;
  final String? subtitle;
}

class AiExtractedEntities {
  const AiExtractedEntities({
    required this.intent,
    required this.rawInput,
    required this.isNepaliPreferred,
    this.amountPaisa,
    this.currency = 'NPR',
    this.categoryId,
    this.categoryName,
    this.accountId,
    this.accountName,
    this.destinationAccountId,
    this.destinationAccountName,
    this.customerId,
    this.customerName,
    this.supplierId,
    this.supplierName,
    this.productId,
    this.productName,
    this.quantity = 1,
    this.workspaceId,
    this.workspaceName,
    this.paymentMethod = 'cash',
    this.isCredit = false,
    this.paidAmountPaisa,
    required this.date,
    this.bsDateLabel,
    this.isDateUncertain = false,
    this.dateRange,
    this.description,
    this.notes,
    this.searchQuery,
    this.missingFields = const [],
    this.ambiguityType,
    this.ambiguityOptions = const [],
  });

  final AiIntentType intent;
  final String rawInput;
  final bool isNepaliPreferred;
  final int? amountPaisa;
  final String currency;
  final String? categoryId;
  final String? categoryName;
  final String? accountId;
  final String? accountName;
  final String? destinationAccountId;
  final String? destinationAccountName;
  final String? customerId;
  final String? customerName;
  final String? supplierId;
  final String? supplierName;
  final String? productId;
  final String? productName;
  final int quantity;
  final String? workspaceId;
  final String? workspaceName;
  final String paymentMethod;
  final bool isCredit;
  final int? paidAmountPaisa;
  final DateTime date;
  final String? bsDateLabel;
  final bool isDateUncertain;
  final DateRangeFilter? dateRange;
  final String? description;
  final String? notes;
  final String? searchQuery;
  final List<String> missingFields;
  final AiAmbiguityType? ambiguityType;
  final List<AiAmbiguityOption> ambiguityOptions;

  AiExtractedEntities copyWith({
    AiIntentType? intent,
    String? rawInput,
    bool? isNepaliPreferred,
    int? amountPaisa,
    String? categoryId,
    String? categoryName,
    String? accountId,
    String? accountName,
    String? destinationAccountId,
    String? destinationAccountName,
    String? customerId,
    String? customerName,
    String? supplierId,
    String? supplierName,
    String? productId,
    String? productName,
    int? quantity,
    String? workspaceId,
    String? workspaceName,
    String? paymentMethod,
    bool? isCredit,
    int? paidAmountPaisa,
    DateTime? date,
    String? bsDateLabel,
    bool? isDateUncertain,
    DateRangeFilter? dateRange,
    String? description,
    String? notes,
    String? searchQuery,
    List<String>? missingFields,
    AiAmbiguityType? ambiguityType,
    List<AiAmbiguityOption>? ambiguityOptions,
    bool clearAmbiguity = false,
  }) {
    return AiExtractedEntities(
      intent: intent ?? this.intent,
      rawInput: rawInput ?? this.rawInput,
      isNepaliPreferred: isNepaliPreferred ?? this.isNepaliPreferred,
      amountPaisa: amountPaisa ?? this.amountPaisa,
      currency: currency,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      accountId: accountId ?? this.accountId,
      accountName: accountName ?? this.accountName,
      destinationAccountId: destinationAccountId ?? this.destinationAccountId,
      destinationAccountName:
          destinationAccountName ?? this.destinationAccountName,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      supplierId: supplierId ?? this.supplierId,
      supplierName: supplierName ?? this.supplierName,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      workspaceId: workspaceId ?? this.workspaceId,
      workspaceName: workspaceName ?? this.workspaceName,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      isCredit: isCredit ?? this.isCredit,
      paidAmountPaisa: paidAmountPaisa ?? this.paidAmountPaisa,
      date: date ?? this.date,
      bsDateLabel: bsDateLabel ?? this.bsDateLabel,
      isDateUncertain: isDateUncertain ?? this.isDateUncertain,
      dateRange: dateRange ?? this.dateRange,
      description: description ?? this.description,
      notes: notes ?? this.notes,
      searchQuery: searchQuery ?? this.searchQuery,
      missingFields: missingFields ?? this.missingFields,
      ambiguityType:
          clearAmbiguity ? null : (ambiguityType ?? this.ambiguityType),
      ambiguityOptions:
          clearAmbiguity ? const [] : (ambiguityOptions ?? this.ambiguityOptions),
    );
  }
}

enum AiDraftStatus {
  pendingConfirmation('pending_confirmation'),
  confirmed('confirmed'),
  cancelled('cancelled'),
  superseded('superseded');

  const AiDraftStatus(this.value);
  final String value;

  static AiDraftStatus fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => AiDraftStatus.pendingConfirmation,
      );
}

class AiDraftPreviewRow {
  const AiDraftPreviewRow({required this.label, required this.value});
  final String label;
  final String value;
}

class AiActionDraft {
  const AiActionDraft({
    required this.id,
    required this.requestId,
    required this.workspaceId,
    required this.entities,
    required this.previewTitle,
    required this.previewRows,
    required this.status,
    required this.idempotencyKey,
    this.isHighImpact = false,
    this.validationError,
    this.createdAt,
    this.confirmedAt,
  });

  final String id;
  final String requestId;
  final String workspaceId;
  final AiExtractedEntities entities;
  final String previewTitle;
  final List<AiDraftPreviewRow> previewRows;
  final AiDraftStatus status;
  final String idempotencyKey;

  /// High-impact threshold (>= NPR 50,000 or credit sales/purchases) asks explicit extra check.
  final bool isHighImpact;
  final String? validationError;
  final DateTime? createdAt;
  final DateTime? confirmedAt;

  bool get isReadyToConfirm =>
      status == AiDraftStatus.pendingConfirmation &&
      entities.missingFields.isEmpty &&
      entities.ambiguityType == null &&
      validationError == null;

  AiActionDraft copyWith({
    AiExtractedEntities? entities,
    String? previewTitle,
    List<AiDraftPreviewRow>? previewRows,
    AiDraftStatus? status,
    bool? isHighImpact,
    String? validationError,
    bool clearValidationError = false,
    DateTime? confirmedAt,
  }) {
    return AiActionDraft(
      id: id,
      requestId: requestId,
      workspaceId: workspaceId,
      entities: entities ?? this.entities,
      previewTitle: previewTitle ?? this.previewTitle,
      previewRows: previewRows ?? this.previewRows,
      status: status ?? this.status,
      idempotencyKey: idempotencyKey,
      isHighImpact: isHighImpact ?? this.isHighImpact,
      validationError: clearValidationError
          ? null
          : (validationError ?? this.validationError),
      createdAt: createdAt,
      confirmedAt: confirmedAt ?? this.confirmedAt,
    );
  }
}

class AiQueryHighlight {
  const AiQueryHighlight({
    required this.title,
    required this.primaryMetric,
    required this.periodLabel,
    this.details = const [],
  });

  final String title;
  final String primaryMetric;
  final String periodLabel;
  final List<AiDraftPreviewRow> details;
}

class AiConversationMessage {
  const AiConversationMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.timestamp,
    this.isNepali = false,
    this.draft,
    this.queryHighlight,
    this.errorText,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime timestamp;
  final bool isNepali;
  final AiActionDraft? draft;
  final AiQueryHighlight? queryHighlight;
  final String? errorText;

  AiConversationMessage copyWith({
    String? text,
    AiActionDraft? draft,
    bool clearDraft = false,
  }) {
    return AiConversationMessage(
      id: id,
      isUser: isUser,
      text: text ?? this.text,
      timestamp: timestamp,
      isNepali: isNepali,
      draft: clearDraft ? null : (draft ?? this.draft),
      queryHighlight: queryHighlight,
      errorText: errorText,
    );
  }
}
