import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../accounting/domain/journal_models.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../domain/business_models.dart';
import '../domain/business_repositories.dart';
import 'drift_business_settings_repository.dart';
import 'drift_customer_and_supplier_repositories.dart';
import 'drift_inventory_repository.dart';
import 'drift_invoice_and_payment_repository.dart';

class DriftBusinessReportRepository implements BusinessReportRepository {
  DriftBusinessReportRepository(this._db);

  final AppDatabase _db;

  @override
  Future<BusinessDashboardSummary> loadBusinessDashboard({
    required String workspaceId,
    DateRangeFilter? dateRange,
  }) async {
    final range =
        dateRange ?? DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(workspaceId);

    final invPayRepo = DriftInvoiceAndPaymentRepository(_db);
    final inventoryRepo = DriftInventoryRepository(_db);
    final custRepo = DriftCustomerRepository(_db);
    final supRepo = DriftSupplierRepository(_db);

    final bundle = await buildBusinessReports(
      workspaceId: workspaceId,
      dateRange: range,
    );

    final allInvoices = await invPayRepo.listInvoices(
      workspaceId: workspaceId,
    );
    final allPayments = await invPayRepo.listPayments(workspaceId);
    final customers = await custRepo.listCustomers(workspaceId);
    final suppliers = await supRepo.listSuppliers(workspaceId);
    final products = await inventoryRepo.listProducts(workspaceId);

    final paymentAccounts = await settingsRepo.listBusinessPaymentAccounts(
      workspaceId,
    );
    final cashAndBankBalance = paymentAccounts.fold<int>(
      0,
      (sum, a) => sum + a.currentBalancePaisa,
    );

    final totalPurchases = bundle.purchaseInvoices
        .where(
          (i) =>
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .fold<int>(0, (s, i) => s + (i.totalAmountPaisa - i.taxAmountPaisa));

    final customerDues = customers
        .where((c) => c.receivableBalancePaisa > 0)
        .fold<int>(0, (s, c) => s + c.receivableBalancePaisa);
    final supplierDues = suppliers
        .where((s) => s.payableBalancePaisa > 0)
        .fold<int>(0, (sum, s) => sum + s.payableBalancePaisa);

    final inventoryValue = products.fold<int>(
      0,
      (s, p) => s + p.inventoryValuationPaisa,
    );
    final lowStockProducts = products
        .where((p) => p.isOutOfStock || p.isLowStock)
        .toList()
      ..sort((a, b) => a.quantityOnHand.compareTo(b.quantityOnHand));

    final trendPoints = await _buildMonthlyTrend(workspaceId);

    return BusinessDashboardSummary(
      workspaceId: workspaceId,
      dateRange: range,
      totalSalesPaisa: bundle.profitAndLoss.netSalesPaisa,
      totalPurchasesPaisa: totalPurchases,
      totalMoneyReceivedPaisa: bundle.totalCashInPaisa,
      totalMoneyPaidPaisa: bundle.totalCashOutPaisa,
      outstandingCustomerDuesPaisa: customerDues,
      outstandingSupplierDuesPaisa: supplierDues,
      totalExpensesPaisa: bundle.profitAndLoss.operatingExpensesPaisa,
      estimatedProfitPaisa: bundle.profitAndLoss.netProfitPaisa,
      inventoryValuePaisa: inventoryValue,
      cashAndBankBalancePaisa: cashAndBankBalance,
      lowStockProducts: lowStockProducts,
      recentInvoices: allInvoices.take(8).toList(),
      recentPayments: allPayments.take(8).toList(),
      trendPoints: trendPoints,
    );
  }

  @override
  Future<BusinessReportsBundle> buildBusinessReports({
    required String workspaceId,
    required DateRangeFilter dateRange,
  }) async {
    final settingsRepo = DriftBusinessSettingsRepository(_db);
    await settingsRepo.ensureBusinessWorkspaceProvisioned(workspaceId);

    final invPayRepo = DriftInvoiceAndPaymentRepository(_db);
    final inventoryRepo = DriftInventoryRepository(_db);
    final custRepo = DriftCustomerRepository(_db);
    final supRepo = DriftSupplierRepository(_db);

    final invoicesInRange = await invPayRepo.listInvoices(
      workspaceId: workspaceId,
      dateRange: dateRange,
    );
    final salesInvoices = invoicesInRange
        .where(
          (i) =>
              i.invoiceType == InvoiceType.sale &&
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .toList();
    final purchaseInvoices = invoicesInRange
        .where(
          (i) =>
              i.invoiceType == InvoiceType.purchase &&
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .toList();
    final salesReturnInvoices = invoicesInRange
        .where(
          (i) =>
              i.invoiceType == InvoiceType.salesReturn &&
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .toList();
    final purchaseReturnInvoices = invoicesInRange
        .where(
          (i) =>
              i.invoiceType == InvoiceType.purchaseReturn &&
              i.status != InvoiceStatus.draft &&
              i.status != InvoiceStatus.cancelled,
        )
        .toList();

    final expenses = await invPayRepo.listBusinessExpenses(
      workspaceId: workspaceId,
      dateRange: dateRange,
    );

    final customers = await custRepo.listCustomers(workspaceId);
    final suppliers = await supRepo.listSuppliers(workspaceId);
    final products = await inventoryRepo.listProducts(workspaceId);

    final allMovements = await inventoryRepo.listStockMovements(workspaceId);
    final movementsInRange = allMovements
        .where(
          (m) =>
              !m.occurredAt.isBefore(dateRange.startInclusive) &&
              m.occurredAt.isBefore(dateRange.endExclusive),
        )
        .toList();

    final paymentsInRange = await (_db.select(_db.payments)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.paidAt.isBiggerOrEqualValue(dateRange.startInclusive) &
                t.paidAt.isSmallerThanValue(dateRange.endExclusive),
          ))
        .get();

    final totalCashIn = paymentsInRange
        .where((p) => p.paymentDirection == 'inbound')
        .fold<int>(0, (s, p) => s + p.amountPaisa);
    final totalCashOut = paymentsInRange
        .where((p) => p.paymentDirection == 'outbound')
        .fold<int>(0, (s, p) => s + p.amountPaisa);

    // Load posted journal entries in dateRange for true accounting P&L + Ledger
    final acctRows = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.code)]))
        .get();
    final acctById = {for (final a in acctRows) a.id: a};

    final jeRowsInRange = await (_db.select(_db.journalEntries)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals('posted') &
                t.transactionDate.isBiggerOrEqualValue(dateRange.startInclusive) &
                t.transactionDate.isSmallerThanValue(dateRange.endExclusive),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.transactionDate)]))
        .get();

    final jeIdsInRange = jeRowsInRange.map((e) => e.id).toList();
    final jlRowsInRange = jeIdsInRange.isEmpty
        ? <JournalLineRow>[]
        : await (_db.select(_db.journalLines)
              ..where((t) => t.journalEntryId.isIn(jeIdsInRange)))
            .get();

    final linesByJe = <String, List<JournalLineEntity>>{};
    final debitSumByCode = <String, int>{};
    final creditSumByCode = <String, int>{};

    for (final l in jlRowsInRange) {
      linesByJe.putIfAbsent(l.journalEntryId, () => []).add(
            JournalLineEntity(
              id: l.id,
              journalEntryId: l.journalEntryId,
              workspaceId: l.workspaceId,
              accountId: l.accountId,
              debitAmountPaisa: l.debitAmountPaisa,
              creditAmountPaisa: l.creditAmountPaisa,
              lineMemo: l.lineMemo,
            ),
          );
      final acct = acctById[l.accountId];
      final code = acct?.code;
      if (code != null) {
        debitSumByCode[code] = (debitSumByCode[code] ?? 0) + l.debitAmountPaisa;
        creditSumByCode[code] =
            (creditSumByCode[code] ?? 0) + l.creditAmountPaisa;
      }
    }

    final salesRev = (creditSumByCode[BusinessAccountCodes.salesRevenue] ?? 0) -
        (debitSumByCode[BusinessAccountCodes.salesRevenue] ?? 0);
    final salesRet = (debitSumByCode[BusinessAccountCodes.salesReturns] ?? 0) -
        (creditSumByCode[BusinessAccountCodes.salesReturns] ?? 0);
    final netSales = salesRev - salesRet;
    final cogs = (debitSumByCode[BusinessAccountCodes.costOfGoodsSold] ?? 0) -
        (creditSumByCode[BusinessAccountCodes.costOfGoodsSold] ?? 0);
    final grossProfit = netSales - cogs;
    final opEx =
        (debitSumByCode[BusinessAccountCodes.operatingExpenses] ?? 0) -
            (creditSumByCode[BusinessAccountCodes.operatingExpenses] ?? 0);
    final netProfit = grossProfit - opEx;

    final profitAndLoss = ProfitAndLossReport(
      salesRevenuePaisa: salesRev,
      salesReturnsPaisa: salesRet,
      netSalesPaisa: netSales,
      costOfGoodsSoldPaisa: cogs,
      grossProfitPaisa: grossProfit,
      operatingExpensesPaisa: opEx,
      netProfitPaisa: netProfit,
    );

    // Tax summary (net taxable sales vs output tax, taxable purchases vs input tax)
    final taxableSales = salesInvoices.fold<int>(
          0,
          (s, i) => s + (i.totalAmountPaisa - i.taxAmountPaisa),
        ) -
        salesReturnInvoices.fold<int>(
          0,
          (s, i) => s + (i.totalAmountPaisa - i.taxAmountPaisa),
        );
    final outputTax = salesInvoices.fold<int>(0, (s, i) => s + i.taxAmountPaisa) -
        salesReturnInvoices.fold<int>(0, (s, i) => s + i.taxAmountPaisa);
    final taxablePurchases = purchaseInvoices.fold<int>(
          0,
          (s, i) => s + (i.totalAmountPaisa - i.taxAmountPaisa),
        ) -
        purchaseReturnInvoices.fold<int>(
          0,
          (s, i) => s + (i.totalAmountPaisa - i.taxAmountPaisa),
        );
    final inputTax =
        purchaseInvoices.fold<int>(0, (s, i) => s + i.taxAmountPaisa) -
            purchaseReturnInvoices.fold<int>(0, (s, i) => s + i.taxAmountPaisa);

    final taxSummary = TaxSummaryReport(
      taxableSalesPaisa: taxableSales,
      outputTaxCollectedPaisa: outputTax,
      taxablePurchasesPaisa: taxablePurchases,
      inputTaxPaidPaisa: inputTax,
      netTaxPayablePaisa: outputTax - inputTax,
    );

    // Cumulative Trial Balance across all posted journal entries up to dateRange.endExclusive
    final allPostedJeUpToEnd = await (_db.select(_db.journalEntries)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals('posted') &
                t.transactionDate.isSmallerThanValue(dateRange.endExclusive),
          ))
        .get();
    final allPostedIds = allPostedJeUpToEnd.map((e) => e.id).toList();
    final allLines = allPostedIds.isEmpty
        ? <JournalLineRow>[]
        : await (_db.select(_db.journalLines)
              ..where((t) => t.journalEntryId.isIn(allPostedIds)))
            .get();

    final tbDebits = <String, int>{};
    final tbCredits = <String, int>{};
    for (final l in allLines) {
      tbDebits[l.accountId] = (tbDebits[l.accountId] ?? 0) + l.debitAmountPaisa;
      tbCredits[l.accountId] =
          (tbCredits[l.accountId] ?? 0) + l.creditAmountPaisa;
    }

    final trialBalance = <TrialBalanceLine>[];
    for (final a in acctRows) {
      final d = tbDebits[a.id] ?? 0;
      final c = tbCredits[a.id] ?? 0;
      if (d == 0 && c == 0) continue;
      trialBalance.add(
        TrialBalanceLine(
          accountId: a.id,
          accountCode: a.code ?? '—',
          accountName: a.name,
          accountKind: a.accountKind,
          debitTotalPaisa: d,
          creditTotalPaisa: c,
        ),
      );
    }

    final journalEntities = jeRowsInRange
        .map(
          (e) => JournalEntryEntity(
            id: e.id,
            workspaceId: e.workspaceId,
            description: e.description,
            transactionDate: e.transactionDate,
            status: FinancialRecordStatus.fromValue(e.status),
            idempotencyKey: e.idempotencyKey,
            reversedEntryId: e.reversedEntryId,
            lines: linesByJe[e.id] ?? const [],
            createdAt: e.createdAt,
            updatedAt: e.updatedAt,
            revision: e.revision,
            syncStatus: SyncStatus.fromValue(e.syncStatus),
          ),
        )
        .toList();

    return BusinessReportsBundle(
      workspaceId: workspaceId,
      dateRange: dateRange,
      profitAndLoss: profitAndLoss,
      taxSummary: taxSummary,
      salesInvoices: salesInvoices,
      purchaseInvoices: purchaseInvoices,
      expenses: expenses,
      customersWithDues:
          customers.where((c) => c.receivableBalancePaisa > 0).toList(),
      suppliersWithDues:
          suppliers.where((s) => s.payableBalancePaisa > 0).toList(),
      products: products,
      stockMovements: movementsInRange,
      totalCashInPaisa: totalCashIn,
      totalCashOutPaisa: totalCashOut,
      journalEntries: journalEntities,
      trialBalance: trialBalance,
    );
  }

  Future<List<PeriodTrendPoint>> _buildMonthlyTrend(String workspaceId) async {
    final now = DateTime.now();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    final acctRows = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull()))
        .get();
    final salesAcctId = acctRows
        .where((a) => a.code == BusinessAccountCodes.salesRevenue)
        .firstOrNull
        ?.id;
    final expAcctId = acctRows
        .where((a) => a.code == BusinessAccountCodes.operatingExpenses)
        .firstOrNull
        ?.id;
    final cogsAcctId = acctRows
        .where((a) => a.code == BusinessAccountCodes.costOfGoodsSold)
        .firstOrNull
        ?.id;

    final startWindow = DateTime(now.year, now.month - 5, 1).toUtc();
    final jeRows = await (_db.select(_db.journalEntries)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals('posted') &
                t.transactionDate.isBiggerOrEqualValue(startWindow),
          ))
        .get();
    final jeIds = jeRows.map((e) => e.id).toList();
    final lines = jeIds.isEmpty
        ? <JournalLineRow>[]
        : await (_db.select(_db.journalLines)
              ..where((t) => t.journalEntryId.isIn(jeIds)))
            .get();
    final jeDateById = {
      for (final e in jeRows) e.id: e.transactionDate.toLocal(),
    };

    final points = <PeriodTrendPoint>[];
    for (var offset = 5; offset >= 0; offset--) {
      final mDate = DateTime(now.year, now.month - offset, 1);
      var sales = 0;
      var costs = 0;
      for (final l in lines) {
        final d = jeDateById[l.journalEntryId];
        if (d == null || d.year != mDate.year || d.month != mDate.month) {
          continue;
        }
        if (l.accountId == salesAcctId) {
          sales += l.creditAmountPaisa - l.debitAmountPaisa;
        } else if (l.accountId == expAcctId || l.accountId == cogsAcctId) {
          costs += l.debitAmountPaisa - l.creditAmountPaisa;
        }
      }
      points.add(
        PeriodTrendPoint(
          label: months[mDate.month - 1],
          incomePaisa: sales < 0 ? 0 : sales,
          expensePaisa: costs < 0 ? 0 : costs,
        ),
      );
    }
    return points;
  }
}
