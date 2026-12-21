import '../../accounting/domain/journal_models.dart';
import '../../personal_finance/domain/finance_models.dart';

/// Standard Chart of Accounts codes provisioned per Business workspace.
abstract final class BusinessAccountCodes {
  static const String cashDrawer = '1101';
  static const String bankAccount = '1102';
  static const String digitalWallet = '1103';
  static const String accountsReceivable = '1200';
  static const String inventoryAsset = '1300';
  static const String accountsPayable = '2100';
  static const String taxPayable = '2200';
  static const String ownerEquity = '3100';
  static const String salesRevenue = '4001';
  static const String salesReturns = '4002';
  static const String costOfGoodsSold = '5001';
  static const String purchases = '5100';
  static const String operatingExpenses = '5200';
}

enum InvoiceType {
  sale('sale', 'Sales Invoice'),
  purchase('purchase', 'Purchase Bill'),
  salesReturn('sales_return', 'Sales Return'),
  purchaseReturn('purchase_return', 'Purchase Return');

  const InvoiceType(this.value, this.label);
  final String value;
  final String label;

  static InvoiceType fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => InvoiceType.sale,
      );
}

enum InvoiceStatus {
  draft('draft', 'Draft'),
  unpaid('unpaid', 'Unpaid'),
  partiallyPaid('partially_paid', 'Partially Paid'),
  paid('paid', 'Paid'),
  overdue('overdue', 'Overdue'),
  cancelled('cancelled', 'Cancelled'),
  reversed('reversed', 'Reversed');

  const InvoiceStatus(this.value, this.label);
  final String value;
  final String label;

  static InvoiceStatus fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => InvoiceStatus.unpaid,
      );
}

class BusinessSettingsModel {
  const BusinessSettingsModel({
    required this.workspaceId,
    required this.businessName,
    this.businessCategory,
    this.businessAddress,
    this.businessPhone,
    this.businessEmail,
    this.panNumber,
    this.vatNumber,
    required this.defaultTaxRateBps,
    required this.isTaxInclusive,
    required this.allowNegativeStock,
    this.businessLogoPath,
  });

  final String workspaceId;
  final String businessName;
  final String? businessCategory;
  final String? businessAddress;
  final String? businessPhone;
  final String? businessEmail;
  final String? panNumber;
  final String? vatNumber;

  /// Configurable tax rate in basis points (e.g. 1300 = 13.00%, 0 = 0%).
  final int defaultTaxRateBps;
  final bool isTaxInclusive;
  final bool allowNegativeStock;
  final String? businessLogoPath;

  String get formattedTaxRate =>
      '${(defaultTaxRateBps / 100).toStringAsFixed(defaultTaxRateBps % 100 == 0 ? 0 : 2)}%';
}

class UpdateBusinessSettingsInput {
  const UpdateBusinessSettingsInput({
    required this.workspaceId,
    this.businessName,
    this.businessCategory,
    this.businessAddress,
    this.businessPhone,
    this.businessEmail,
    this.panNumber,
    this.vatNumber,
    this.defaultTaxRateBps,
    this.isTaxInclusive,
    this.allowNegativeStock,
    this.businessLogoPath,
  });

  final String workspaceId;
  final String? businessName;
  final String? businessCategory;
  final String? businessAddress;
  final String? businessPhone;
  final String? businessEmail;
  final String? panNumber;
  final String? vatNumber;
  final int? defaultTaxRateBps;
  final bool? isTaxInclusive;
  final bool? allowNegativeStock;
  final String? businessLogoPath;
}

class CustomerModel {
  const CustomerModel({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.phone,
    this.address,
    this.email,
    required this.openingBalancePaisa,
    required this.receivableBalancePaisa,
    this.creditLimitPaisa,
    required this.isArchived,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String? phone;
  final String? address;
  final String? email;
  final int openingBalancePaisa;
  final int receivableBalancePaisa;
  final int? creditLimitPaisa;
  final bool isArchived;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class SaveCustomerInput {
  const SaveCustomerInput({
    this.id,
    required this.workspaceId,
    required this.name,
    this.phone,
    this.address,
    this.email,
    this.openingBalancePaisa = 0,
    this.creditLimitPaisa,
    this.notes,
  });

  final String? id;
  final String workspaceId;
  final String name;
  final String? phone;
  final String? address;
  final String? email;
  final int openingBalancePaisa;
  final int? creditLimitPaisa;
  final String? notes;
}

class SupplierModel {
  const SupplierModel({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.phone,
    this.address,
    this.email,
    required this.openingBalancePaisa,
    required this.payableBalancePaisa,
    required this.isArchived,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String? phone;
  final String? address;
  final String? email;
  final int openingBalancePaisa;
  final int payableBalancePaisa;
  final bool isArchived;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class SaveSupplierInput {
  const SaveSupplierInput({
    this.id,
    required this.workspaceId,
    required this.name,
    this.phone,
    this.address,
    this.email,
    this.openingBalancePaisa = 0,
    this.notes,
  });

  final String? id;
  final String workspaceId;
  final String name;
  final String? phone;
  final String? address;
  final String? email;
  final int openingBalancePaisa;
  final String? notes;
}

class PartyLedgerItem {
  const PartyLedgerItem({
    required this.id,
    required this.date,
    required this.entryType,
    required this.title,
    this.referenceNumber,
    required this.debitPaisa,
    required this.creditPaisa,
    required this.runningBalancePaisa,
    this.notes,
  });

  final String id;
  final DateTime date;
  final String entryType; // opening | invoice | payment | return | adjustment
  final String title;
  final String? referenceNumber;
  final int debitPaisa;
  final int creditPaisa;
  final int runningBalancePaisa;
  final String? notes;
}

class CustomerLedgerSummary {
  const CustomerLedgerSummary({
    required this.customer,
    required this.totalSalesPaisa,
    required this.totalPaymentsReceivedPaisa,
    required this.totalReturnsPaisa,
    required this.outstandingBalancePaisa,
    required this.entries,
  });

  final CustomerModel customer;
  final int totalSalesPaisa;
  final int totalPaymentsReceivedPaisa;
  final int totalReturnsPaisa;
  final int outstandingBalancePaisa;
  final List<PartyLedgerItem> entries;
}

class SupplierLedgerSummary {
  const SupplierLedgerSummary({
    required this.supplier,
    required this.totalPurchasesPaisa,
    required this.totalPaymentsMadePaisa,
    required this.totalReturnsPaisa,
    required this.outstandingBalancePaisa,
    required this.entries,
  });

  final SupplierModel supplier;
  final int totalPurchasesPaisa;
  final int totalPaymentsMadePaisa;
  final int totalReturnsPaisa;
  final int outstandingBalancePaisa;
  final List<PartyLedgerItem> entries;
}

class ProductModel {
  const ProductModel({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.sku,
    this.barcode,
    this.categoryName,
    required this.unit,
    required this.costPricePaisa,
    required this.sellingPricePaisa,
    required this.reorderLevel,
    required this.quantityOnHand,
    required this.weightedAvgCostPaisa,
    required this.isTaxable,
    required this.isArchived,
    this.description,
    this.imagePath,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String? sku;
  final String? barcode;
  final String? categoryName;
  final String unit;
  final int costPricePaisa;
  final int sellingPricePaisa;
  final int reorderLevel;
  final int quantityOnHand;
  final int weightedAvgCostPaisa;
  final bool isTaxable;
  final bool isArchived;
  final String? description;
  final String? imagePath;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isOutOfStock => quantityOnHand <= 0;
  bool get isLowStock => quantityOnHand > 0 && quantityOnHand <= reorderLevel;
  int get inventoryValuationPaisa =>
      quantityOnHand <= 0 ? 0 : quantityOnHand * weightedAvgCostPaisa;
}

class SaveProductInput {
  const SaveProductInput({
    this.id,
    required this.workspaceId,
    required this.name,
    this.sku,
    this.barcode,
    this.categoryName,
    this.unit = 'pcs',
    required this.costPricePaisa,
    required this.sellingPricePaisa,
    this.openingStock = 0,
    this.reorderLevel = 5,
    this.isTaxable = true,
    this.description,
    this.imagePath,
  });

  final String? id;
  final String workspaceId;
  final String name;
  final String? sku;
  final String? barcode;
  final String? categoryName;
  final String unit;
  final int costPricePaisa;
  final int sellingPricePaisa;
  final int openingStock;
  final int reorderLevel;
  final bool isTaxable;
  final String? description;
  final String? imagePath;
}

class StockMovementModel {
  const StockMovementModel({
    required this.id,
    required this.workspaceId,
    required this.productId,
    required this.productName,
    required this.movementType,
    required this.quantityDelta,
    required this.unitCostPaisa,
    this.referenceType,
    this.referenceId,
    this.notes,
    required this.occurredAt,
  });

  final String id;
  final String workspaceId;
  final String productId;
  final String productName;
  final String movementType; // in | out | adjustment
  final int quantityDelta;
  final int unitCostPaisa;
  final String? referenceType;
  final String? referenceId;
  final String? notes;
  final DateTime occurredAt;
}

class InvoiceLineInput {
  const InvoiceLineInput({
    this.productId,
    required this.itemName,
    required this.quantity,
    required this.unitPricePaisa,
    this.discountPaisa = 0,
    this.isTaxable = true,
  });

  final String? productId;
  final String itemName;
  final int quantity;
  final int unitPricePaisa;
  final int discountPaisa;
  final bool isTaxable;
}

class CreateInvoiceInput {
  const CreateInvoiceInput({
    required this.workspaceId,
    required this.invoiceType,
    this.customerId,
    this.supplierId,
    required this.items,
    this.invoiceDiscountPaisa = 0,
    this.taxRateBasisPoints = 0,
    this.isTaxInclusive = false,
    this.amountPaidPaisa = 0,
    this.paymentAccountId,
    this.paymentMethod = 'cash',
    required this.issuedAt,
    this.dueAt,
    this.notes,
    this.paymentTerms,
    this.parentInvoiceId,
    this.saveAsDraft = false,
    this.restockReturnedItems = true,
    this.idempotencyKey,
  });

  final String workspaceId;
  final InvoiceType invoiceType;
  final String? customerId;
  final String? supplierId;
  final List<InvoiceLineInput> items;
  final int invoiceDiscountPaisa;
  final int taxRateBasisPoints;
  final bool isTaxInclusive;
  final int amountPaidPaisa;
  final String? paymentAccountId;
  final String paymentMethod;
  final DateTime issuedAt;
  final DateTime? dueAt;
  final String? notes;
  final String? paymentTerms;
  final String? parentInvoiceId;
  final bool saveAsDraft;
  final bool restockReturnedItems;
  final String? idempotencyKey;
}

class InvoiceLineModel {
  const InvoiceLineModel({
    required this.id,
    this.productId,
    required this.itemName,
    required this.quantity,
    required this.unitPricePaisa,
    required this.discountPaisa,
    required this.taxAmountPaisa,
    required this.isTaxable,
    required this.costPriceAtSalePaisa,
    required this.lineTotalPaisa,
  });

  final String id;
  final String? productId;
  final String itemName;
  final int quantity;
  final int unitPricePaisa;
  final int discountPaisa;
  final int taxAmountPaisa;
  final bool isTaxable;
  final int costPriceAtSalePaisa;
  final int lineTotalPaisa;
}

class InvoiceModel {
  const InvoiceModel({
    required this.id,
    required this.workspaceId,
    this.customerId,
    this.customerName,
    this.supplierId,
    this.supplierName,
    required this.invoiceNumber,
    required this.invoiceType,
    required this.subtotalPaisa,
    required this.discountPaisa,
    required this.taxAmountPaisa,
    required this.taxRateBasisPoints,
    required this.isTaxInclusive,
    required this.totalAmountPaisa,
    required this.paidAmountPaisa,
    required this.outstandingAmountPaisa,
    required this.status,
    this.notes,
    this.paymentTerms,
    this.parentInvoiceId,
    required this.issuedAt,
    this.dueAt,
    required this.items,
    required this.createdAt,
  });

  final String id;
  final String workspaceId;
  final String? customerId;
  final String? customerName;
  final String? supplierId;
  final String? supplierName;
  final String invoiceNumber;
  final InvoiceType invoiceType;
  final int subtotalPaisa;
  final int discountPaisa;
  final int taxAmountPaisa;
  final int taxRateBasisPoints;
  final bool isTaxInclusive;
  final int totalAmountPaisa;
  final int paidAmountPaisa;
  final int outstandingAmountPaisa;
  final InvoiceStatus status;
  final String? notes;
  final String? paymentTerms;
  final String? parentInvoiceId;
  final DateTime issuedAt;
  final DateTime? dueAt;
  final List<InvoiceLineModel> items;
  final DateTime createdAt;

  bool get isOverdue =>
      dueAt != null &&
      outstandingAmountPaisa > 0 &&
      status != InvoiceStatus.cancelled &&
      status != InvoiceStatus.draft &&
      dueAt!.toLocal().isBefore(DateTime.now());
}

class BusinessPaymentModel {
  const BusinessPaymentModel({
    required this.id,
    required this.workspaceId,
    this.invoiceId,
    this.invoiceNumber,
    this.customerId,
    this.customerName,
    this.supplierId,
    this.supplierName,
    required this.accountId,
    this.accountName,
    required this.paymentDirection,
    required this.paymentMethod,
    required this.paymentCategory,
    required this.amountPaisa,
    required this.paidAt,
    this.notes,
  });

  final String id;
  final String workspaceId;
  final String? invoiceId;
  final String? invoiceNumber;
  final String? customerId;
  final String? customerName;
  final String? supplierId;
  final String? supplierName;
  final String accountId;
  final String? accountName;
  final String paymentDirection; // inbound | outbound
  final String paymentMethod; // cash | bank | wallet | other
  final String paymentCategory; // customer_receipt | supplier_payment | expense | other
  final int amountPaisa;
  final DateTime paidAt;
  final String? notes;
}

class RecordBusinessPaymentInput {
  const RecordBusinessPaymentInput({
    required this.workspaceId,
    this.invoiceId,
    this.customerId,
    this.supplierId,
    required this.accountId,
    required this.paymentDirection,
    required this.paymentMethod,
    required this.paymentCategory,
    required this.amountPaisa,
    required this.paidAt,
    this.notes,
    this.idempotencyKey,
  });

  final String workspaceId;
  final String? invoiceId;
  final String? customerId;
  final String? supplierId;
  final String accountId;
  final String paymentDirection; // inbound | outbound
  final String paymentMethod;
  final String paymentCategory;
  final int amountPaisa;
  final DateTime paidAt;
  final String? notes;
  final String? idempotencyKey;
}

class RecordBusinessExpenseInput {
  const RecordBusinessExpenseInput({
    required this.workspaceId,
    required this.accountId,
    required this.categoryId,
    required this.amountPaisa,
    required this.description,
    required this.date,
    this.notes,
    this.paymentMethod = 'cash',
    this.idempotencyKey,
  });

  final String workspaceId;
  final String accountId;
  final String categoryId;
  final int amountPaisa;
  final String description;
  final DateTime date;
  final String? notes;
  final String paymentMethod;
  final String? idempotencyKey;
}

class UdhaarSummaryModel {
  const UdhaarSummaryModel({
    required this.totalReceivablesPaisa,
    required this.totalPayablesPaisa,
    required this.overdueReceivablesPaisa,
    required this.overduePayablesPaisa,
    required this.customersWithDues,
    required this.suppliersWithDues,
    required this.creditInvoices,
    required this.recentPayments,
  });

  final int totalReceivablesPaisa;
  final int totalPayablesPaisa;
  final int overdueReceivablesPaisa;
  final int overduePayablesPaisa;
  final List<CustomerModel> customersWithDues;
  final List<SupplierModel> suppliersWithDues;
  final List<InvoiceModel> creditInvoices;
  final List<BusinessPaymentModel> recentPayments;
}

class BusinessDashboardSummary {
  const BusinessDashboardSummary({
    required this.workspaceId,
    required this.dateRange,
    required this.totalSalesPaisa,
    required this.totalPurchasesPaisa,
    required this.totalMoneyReceivedPaisa,
    required this.totalMoneyPaidPaisa,
    required this.outstandingCustomerDuesPaisa,
    required this.outstandingSupplierDuesPaisa,
    required this.totalExpensesPaisa,
    required this.estimatedProfitPaisa,
    required this.inventoryValuePaisa,
    required this.cashAndBankBalancePaisa,
    required this.lowStockProducts,
    required this.recentInvoices,
    required this.recentPayments,
    required this.trendPoints,
  });

  final String workspaceId;
  final DateRangeFilter dateRange;
  final int totalSalesPaisa;
  final int totalPurchasesPaisa;
  final int totalMoneyReceivedPaisa;
  final int totalMoneyPaidPaisa;
  final int outstandingCustomerDuesPaisa;
  final int outstandingSupplierDuesPaisa;
  final int totalExpensesPaisa;
  final int estimatedProfitPaisa;
  final int inventoryValuePaisa;
  final int cashAndBankBalancePaisa;
  final List<ProductModel> lowStockProducts;
  final List<InvoiceModel> recentInvoices;
  final List<BusinessPaymentModel> recentPayments;
  final List<PeriodTrendPoint> trendPoints;
}

class TrialBalanceLine {
  const TrialBalanceLine({
    required this.accountId,
    required this.accountCode,
    required this.accountName,
    required this.accountKind,
    required this.debitTotalPaisa,
    required this.creditTotalPaisa,
  });

  final String accountId;
  final String accountCode;
  final String accountName;
  final String accountKind;
  final int debitTotalPaisa;
  final int creditTotalPaisa;
}

class ProfitAndLossReport {
  const ProfitAndLossReport({
    required this.salesRevenuePaisa,
    required this.salesReturnsPaisa,
    required this.netSalesPaisa,
    required this.costOfGoodsSoldPaisa,
    required this.grossProfitPaisa,
    required this.operatingExpensesPaisa,
    required this.netProfitPaisa,
  });

  final int salesRevenuePaisa;
  final int salesReturnsPaisa;
  final int netSalesPaisa;
  final int costOfGoodsSoldPaisa;
  final int grossProfitPaisa;
  final int operatingExpensesPaisa;
  final int netProfitPaisa;
}

class TaxSummaryReport {
  const TaxSummaryReport({
    required this.taxableSalesPaisa,
    required this.outputTaxCollectedPaisa,
    required this.taxablePurchasesPaisa,
    required this.inputTaxPaidPaisa,
    required this.netTaxPayablePaisa,
  });

  final int taxableSalesPaisa;
  final int outputTaxCollectedPaisa;
  final int taxablePurchasesPaisa;
  final int inputTaxPaidPaisa;
  final int netTaxPayablePaisa;
}

class BusinessReportsBundle {
  const BusinessReportsBundle({
    required this.workspaceId,
    required this.dateRange,
    required this.profitAndLoss,
    required this.taxSummary,
    required this.salesInvoices,
    required this.purchaseInvoices,
    required this.expenses,
    required this.customersWithDues,
    required this.suppliersWithDues,
    required this.products,
    required this.stockMovements,
    required this.totalCashInPaisa,
    required this.totalCashOutPaisa,
    required this.journalEntries,
    required this.trialBalance,
  });

  final String workspaceId;
  final DateRangeFilter dateRange;
  final ProfitAndLossReport profitAndLoss;
  final TaxSummaryReport taxSummary;
  final List<InvoiceModel> salesInvoices;
  final List<InvoiceModel> purchaseInvoices;
  final List<TransactionEntity> expenses;
  final List<CustomerModel> customersWithDues;
  final List<SupplierModel> suppliersWithDues;
  final List<ProductModel> products;
  final List<StockMovementModel> stockMovements;
  final int totalCashInPaisa;
  final int totalCashOutPaisa;
  final List<JournalEntryEntity> journalEntries;
  final List<TrialBalanceLine> trialBalance;

  int get trialBalanceTotalDebitsPaisa =>
      trialBalance.fold(0, (s, l) => s + l.debitTotalPaisa);

  int get trialBalanceTotalCreditsPaisa =>
      trialBalance.fold(0, (s, l) => s + l.creditTotalPaisa);
}
