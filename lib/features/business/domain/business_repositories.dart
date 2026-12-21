import '../../personal_finance/domain/finance_models.dart';
import 'business_models.dart';

abstract interface class BusinessSettingsRepository {
  Future<void> ensureBusinessWorkspaceProvisioned(
    String workspaceId, {
    int openingCashPaisa = 0,
  });

  Future<BusinessSettingsModel> getSettings(String workspaceId);

  Future<BusinessSettingsModel> updateSettings(UpdateBusinessSettingsInput input);

  Future<List<AccountEntity>> listBusinessPaymentAccounts(String workspaceId);
}

abstract interface class CustomerRepository {
  Future<List<CustomerModel>> listCustomers(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
  });

  Future<CustomerModel?> getCustomer(String workspaceId, String customerId);

  Future<CustomerModel> saveCustomer(SaveCustomerInput input);

  Future<void> setArchived({
    required String workspaceId,
    required String customerId,
    required bool archived,
  });

  Future<CustomerLedgerSummary> getCustomerLedger({
    required String workspaceId,
    required String customerId,
  });
}

abstract interface class SupplierRepository {
  Future<List<SupplierModel>> listSuppliers(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
  });

  Future<SupplierModel?> getSupplier(String workspaceId, String supplierId);

  Future<SupplierModel> saveSupplier(SaveSupplierInput input);

  Future<void> setArchived({
    required String workspaceId,
    required String supplierId,
    required bool archived,
  });

  Future<SupplierLedgerSummary> getSupplierLedger({
    required String workspaceId,
    required String supplierId,
  });
}

abstract interface class InventoryRepository {
  Future<List<ProductModel>> listProducts(
    String workspaceId, {
    bool includeArchived = false,
    String? searchQuery,
    String? categoryFilter,
  });

  Future<ProductModel?> getProduct(String workspaceId, String productId);

  Future<ProductModel> saveProduct(SaveProductInput input);

  Future<void> setProductArchived({
    required String workspaceId,
    required String productId,
    required bool archived,
  });

  Future<ProductModel> adjustStock({
    required String workspaceId,
    required String productId,
    required int quantityDelta,
    required String reason,
    int? unitCostPaisa,
  });

  Future<List<StockMovementModel>> listStockMovements(
    String workspaceId, {
    String? productId,
  });
}

abstract interface class InvoiceAndPaymentRepository {
  Future<InvoiceModel> createAndPostInvoice(CreateInvoiceInput input);

  Future<InvoiceModel> confirmDraftInvoice({
    required String workspaceId,
    required String invoiceId,
    int amountPaidPaisa = 0,
    String? paymentAccountId,
    String paymentMethod = 'cash',
  });

  Future<void> cancelDraftInvoice({
    required String workspaceId,
    required String invoiceId,
  });

  Future<List<InvoiceModel>> listInvoices({
    required String workspaceId,
    InvoiceType? type,
    InvoiceStatus? status,
    String? searchQuery,
    DateRangeFilter? dateRange,
  });

  Future<InvoiceModel?> getInvoice(String workspaceId, String invoiceId);

  Future<BusinessPaymentModel> recordPayment(RecordBusinessPaymentInput input);

  Future<List<BusinessPaymentModel>> listPayments(String workspaceId);

  Future<UdhaarSummaryModel> getUdhaarSummary(String workspaceId);

  Future<TransactionEntity> recordBusinessExpense(
    RecordBusinessExpenseInput input,
  );

  Future<List<TransactionEntity>> listBusinessExpenses({
    required String workspaceId,
    DateRangeFilter? dateRange,
    String? searchQuery,
  });
}

abstract interface class BusinessReportRepository {
  Future<BusinessDashboardSummary> loadBusinessDashboard({
    required String workspaceId,
    DateRangeFilter? dateRange,
  });

  Future<BusinessReportsBundle> buildBusinessReports({
    required String workspaceId,
    required DateRangeFilter dateRange,
  });
}
