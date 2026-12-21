import 'package:intl/intl.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/npr_formatter.dart';
import '../../business/domain/business_repositories.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../personal_finance/domain/finance_repositories.dart';
import '../domain/ai_models.dart';

class FinancialQueryResult {
  const FinancialQueryResult({
    required this.replyText,
    required this.highlight,
    required this.isNepali,
  });

  final String replyText;
  final AiQueryHighlight? highlight;
  final bool isNepali;
}

/// Executes read-only natural-language financial queries strictly against the
/// authenticated user's local SQLite repositories while enforcing workspace
/// isolation and explicitly stating date ranges and accounting distinctions.
class FinancialQueryService {
  FinancialQueryService({
    required AccountRepository accountRepository,
    required TransactionRepository transactionRepository,
    required BudgetRepository budgetRepository,
    required SavingsGoalRepository savingsGoalRepository,
    required ReportRepository reportRepository,
    required CustomerRepository customerRepository,
    required SupplierRepository supplierRepository,
    required InventoryRepository inventoryRepository,
    required InvoiceAndPaymentRepository invoiceAndPaymentRepository,
    required BusinessReportRepository businessReportRepository,
  })  : _acctRepo = accountRepository,
        _txRepo = transactionRepository,
        _budgetRepo = budgetRepository,
        _goalRepo = savingsGoalRepository,
        _personalReportRepo = reportRepository,
        _custRepo = customerRepository,
        _supRepo = supplierRepository,
        _invRepo = inventoryRepository,
        _invPayRepo = invoiceAndPaymentRepository,
        _bizReportRepo = businessReportRepository;

  final AccountRepository _acctRepo;
  final TransactionRepository _txRepo;
  final BudgetRepository _budgetRepo;
  final SavingsGoalRepository _goalRepo;
  final ReportRepository _personalReportRepo;
  final CustomerRepository _custRepo;
  final SupplierRepository _supRepo;
  final InventoryRepository _invRepo;
  final InvoiceAndPaymentRepository _invPayRepo;
  final BusinessReportRepository _bizReportRepo;

  static final DateFormat _fmt = DateFormat('MMM d, yyyy');

  Future<FinancialQueryResult> answerQuery({
    required AiExtractedEntities entities,
    required String personalWorkspaceId,
  }) async {
    final ne = entities.isNepaliPreferred;
    final bizWsId = entities.workspaceId;

    switch (entities.intent) {
      case AiIntentType.queryBalance:
        final accounts = await _acctRepo.listAccounts(personalWorkspaceId);
        final lower = entities.rawInput.toLowerCase();
        final bankFilter =
            lower.contains('bank') || lower.contains('बैंक');
        final relevant = bankFilter
            ? accounts.where((a) => a.accountKind == 'bank').toList()
            : accounts;
        final list = relevant.isEmpty ? accounts : relevant;
        final total =
            list.fold<int>(0, (s, a) => s + a.currentBalancePaisa);
        final title = bankFilter ? 'Bank Account Balance' : 'Personal Balance';
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'तपाईंको ${bankFilter ? "बैंक खातामा" : "व्यक्तिगत खातामा"} जम्मा ${NprFormatter.format(total)} उपलब्ध छ।'
              : 'Your available ${bankFilter ? "bank" : "personal"} balance is ${NprFormatter.format(total)}.',
          highlight: AiQueryHighlight(
            title: title,
            primaryMetric: NprFormatter.format(total),
            periodLabel: 'As of ${_fmt.format(DateTime.now())}',
            details: list
                .map(
                  (a) => AiDraftPreviewRow(
                    label: a.name,
                    value: NprFormatter.format(a.currentBalancePaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryTodayExpense:
        final range = DateRangeFilter.fromPreset(DatePeriodPreset.today);
        final report = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: range,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'आज तपाईंको जम्मा खर्च ${NprFormatter.format(report.totalExpensePaisa)} भएको छ।'
              : 'Today you have spent ${NprFormatter.format(report.totalExpensePaisa)}.',
          highlight: AiQueryHighlight(
            title: "Today's Personal Expenses",
            primaryMetric: NprFormatter.format(report.totalExpensePaisa),
            periodLabel: range.preset.label,
            details: report.expenseByCategory
                .take(4)
                .map(
                  (c) => AiDraftPreviewRow(
                    label: c.categoryName,
                    value: NprFormatter.format(c.totalPaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryMonthlyExpense:
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final report = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: range,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${range.preset.label} अवधिमा जम्मा खर्च ${NprFormatter.format(report.totalExpensePaisa)} भएको छ।'
              : 'Total personal expenses for ${range.preset.label}: ${NprFormatter.format(report.totalExpensePaisa)}.',
          highlight: AiQueryHighlight(
            title: 'Personal Expenses (${range.preset.label})',
            primaryMetric: NprFormatter.format(report.totalExpensePaisa),
            periodLabel: _periodSpan(range),
            details: report.expenseByCategory
                .take(4)
                .map(
                  (c) => AiDraftPreviewRow(
                    label: c.categoryName,
                    value:
                        '${NprFormatter.format(c.totalPaisa)} (${c.percentage}%)',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryIncome:
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final report = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: range,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${range.preset.label} अवधिमा तपाईंको कुल आम्दानी ${NprFormatter.format(report.totalIncomePaisa)} छ।'
              : 'Your total personal income for ${range.preset.label} is ${NprFormatter.format(report.totalIncomePaisa)}.',
          highlight: AiQueryHighlight(
            title: 'Personal Income (${range.preset.label})',
            primaryMetric: NprFormatter.format(report.totalIncomePaisa),
            periodLabel: _periodSpan(range),
            details: report.incomeByCategory
                .take(4)
                .map(
                  (c) => AiDraftPreviewRow(
                    label: c.categoryName,
                    value: NprFormatter.format(c.totalPaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryTopExpenseCategory:
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final report = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: range,
        );
        if (report.expenseByCategory.isEmpty) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: ne
                ? '${range.preset.label} अवधिमा कुनै खर्च रेकर्ड भेटिएन।'
                : 'No personal expenses were recorded for ${range.preset.label}.',
            highlight: null,
          );
        }
        final top = report.expenseByCategory.first;
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${range.preset.label} मा सबैभन्दा धेरै खर्च "${top.categoryName}" मा ${NprFormatter.format(top.totalPaisa)} (${top.percentage}%) भएको छ।'
              : 'Your highest expense category in ${range.preset.label} is ${top.categoryName} at ${NprFormatter.format(top.totalPaisa)} (${top.percentage}%).',
          highlight: AiQueryHighlight(
            title: 'Top Expense Category',
            primaryMetric: '${top.categoryName}: ${NprFormatter.format(top.totalPaisa)}',
            periodLabel: _periodSpan(range),
            details: report.expenseByCategory
                .take(4)
                .map(
                  (c) => AiDraftPreviewRow(
                    label: c.categoryName,
                    value:
                        '${NprFormatter.format(c.totalPaisa)} (${c.percentage}%)',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryBudgetStatus:
        final now = DateTime.now();
        final budgets = await _budgetRepo.listBudgetsForPeriod(
          workspaceId: personalWorkspaceId,
          year: now.year,
          month: now.month,
        );
        if (budgets.isEmpty) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: ne
                ? 'यो महिनाको लागि कुनै बजेट सेट गरिएको छैन।'
                : 'No budgets are configured for this month.',
            highlight: null,
          );
        }
        final totalLimit = budgets.fold<int>(0, (s, b) => s + b.limitPaisa);
        final totalSpent = budgets.fold<int>(0, (s, b) => s + b.spentPaisa);
        final remaining = totalLimit - totalSpent;
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'यो महिनाको कुल बजेट ${NprFormatter.format(totalLimit)} मध्ये ${NprFormatter.format(totalSpent)} खर्च भयो, बाँकी ${NprFormatter.format(remaining)} छ।'
              : 'You have ${NprFormatter.format(remaining)} remaining out of ${NprFormatter.format(totalLimit)} budgeted this month (${NprFormatter.format(totalSpent)} spent).',
          highlight: AiQueryHighlight(
            title: 'Monthly Budget Status',
            primaryMetric: '${NprFormatter.format(remaining)} remaining',
            periodLabel: DateFormat('MMMM yyyy').format(now),
            details: budgets
                .map(
                  (b) => AiDraftPreviewRow(
                    label: b.name,
                    value:
                        '${NprFormatter.format(b.spentPaisa)} / ${NprFormatter.format(b.limitPaisa)} (${b.utilizationPercent}%)',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.querySavingsProgress:
        final goals = await _goalRepo.listGoals(personalWorkspaceId);
        if (goals.isEmpty) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: ne
                ? 'तपाईंको व्यक्तिगत खातामा कुनै बचत लक्ष्य सेट गरिएको छैन।'
                : 'No personal savings goals have been created yet.',
            highlight: null,
          );
        }
        final saved = goals.fold<int>(0, (s, g) => s + g.savedAmountPaisa);
        final target = goals.fold<int>(0, (s, g) => s + g.targetAmountPaisa);
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'कुल बचत लक्ष्य ${NprFormatter.format(target)} मध्ये ${NprFormatter.format(saved)} जम्मा भएको छ।'
              : 'You have saved ${NprFormatter.format(saved)} toward total goal targets of ${NprFormatter.format(target)}.',
          highlight: AiQueryHighlight(
            title: 'Savings Goals Progress',
            primaryMetric: NprFormatter.format(saved),
            periodLabel: '${goals.length} active/completed goals',
            details: goals
                .map(
                  (g) => AiDraftPreviewRow(
                    label: g.name,
                    value:
                        '${NprFormatter.format(g.savedAmountPaisa)} / ${NprFormatter.format(g.targetAmountPaisa)} (${g.progressPercent}%)',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryTransactions:
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final list = await _txRepo.listTransactionsFiltered(
          TransactionFilter(
            workspaceId: personalWorkspaceId,
            categoryId: entities.categoryId,
            dateRange: range,
            limit: 15,
          ),
        );
        final total = list.fold<int>(0, (s, t) => s + t.amountPaisa);
        return FinancialQueryResult(
          isNepali: ne,
          replyText: list.isEmpty
              ? (ne
                  ? '${_periodSpan(range)} अवधिमा कुनै कारोबार भेटिएन।'
                  : 'No matching transactions found for ${_periodSpan(range)}.')
              : (ne
                  ? '${list.length} वटा कारोबार भेटिए, जम्मा रकम ${NprFormatter.format(total)}।'
                  : 'Found ${list.length} matching transactions totaling ${NprFormatter.format(total)} for ${_periodSpan(range)}.'),
          highlight: AiQueryHighlight(
            title: 'Transactions (${entities.categoryName ?? "All"})',
            primaryMetric: NprFormatter.format(total),
            periodLabel: _periodSpan(range),
            details: list
                .take(5)
                .map(
                  (t) => AiDraftPreviewRow(
                    label: t.description,
                    value: NprFormatter.format(
                      t.transactionType == TransactionType.expense
                          ? -t.amountPaisa
                          : t.amountPaisa,
                      showSign: true,
                    ),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.querySpendingTrends:
        final now = DateTime.now();
        final curRange = DateRangeFilter.fromPreset(
          DatePeriodPreset.thisMonth,
          now: now,
        );
        final prevEnd = DateTime(now.year, now.month, 0);
        final prevStart = DateTime(prevEnd.year, prevEnd.month, 1);
        final prevRange = DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: prevStart,
          customEnd: prevEnd,
        );
        final curReport = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: curRange,
        );
        final prevReport = await _personalReportRepo.buildPersonalReport(
          workspaceId: personalWorkspaceId,
          dateRange: prevRange,
        );
        final prevByCat = {
          for (final c in prevReport.expenseByCategory) c.categoryName: c.totalPaisa,
        };
        final increases = <({String name, int diff, int cur})>[];
        for (final c in curReport.expenseByCategory) {
          final prev = prevByCat[c.categoryName] ?? 0;
          if (c.totalPaisa > prev) {
            increases.add(
              (name: c.categoryName, diff: c.totalPaisa - prev, cur: c.totalPaisa),
            );
          }
        }
        increases.sort((a, b) => b.diff.compareTo(a.diff));
        if (increases.isEmpty) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: ne
                ? 'गत महिनाको तुलनामा यो महिना कुनै category को खर्च बढेको छैन।'
                : 'No expense category has exceeded last month yet (${NprFormatter.format(curReport.totalExpensePaisa)} spent vs ${NprFormatter.format(prevReport.totalExpensePaisa)} last month).',
            highlight: null,
          );
        }
        final topInc = increases.first;
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'गत महिनाको तुलनामा यो महिना "${topInc.name}" खर्च ${NprFormatter.format(topInc.diff)} ले बढेको छ।'
              : '${topInc.name} increased the most this month (+${NprFormatter.format(topInc.diff)} compared to last month).',
          highlight: AiQueryHighlight(
            title: 'Monthly Spending Trend',
            primaryMetric:
                '${topInc.name} +${NprFormatter.format(topInc.diff)}',
            periodLabel: 'This Month vs Last Month',
            details: increases
                .take(4)
                .map(
                  (i) => AiDraftPreviewRow(
                    label: i.name,
                    value:
                        '+${NprFormatter.format(i.diff)} (Now ${NprFormatter.format(i.cur)})',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryCustomerDue:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        if (entities.customerId != null) {
          final cust = await _custRepo.getCustomer(bizWsId, entities.customerId!);
          if (cust != null) {
            return FinancialQueryResult(
              isNepali: ne,
              replyText: ne
                  ? '${cust.name} ले तिर्न बाँकी उधारो ${NprFormatter.format(cust.receivableBalancePaisa)} छ।'
                  : '${cust.name} currently owes ${NprFormatter.format(cust.receivableBalancePaisa)}.',
              highlight: AiQueryHighlight(
                title: 'Customer Udhaar (${cust.name})',
                primaryMetric: NprFormatter.format(cust.receivableBalancePaisa),
                periodLabel: entities.workspaceName ?? 'Business',
              ),
            );
          }
        }
        final udhaar = await _invPayRepo.getUdhaarSummary(bizWsId);
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'ग्राहकहरूबाट उठ्न बाँकी जम्मा उधारो ${NprFormatter.format(udhaar.totalReceivablesPaisa)} छ।'
              : 'Total customer receivables: ${NprFormatter.format(udhaar.totalReceivablesPaisa)} across ${udhaar.customersWithDues.length} customers.',
          highlight: AiQueryHighlight(
            title: 'Customer Receivables (Udhaar)',
            primaryMetric: NprFormatter.format(udhaar.totalReceivablesPaisa),
            periodLabel: entities.workspaceName ?? 'Business',
            details: udhaar.customersWithDues
                .take(5)
                .map(
                  (c) => AiDraftPreviewRow(
                    label: c.name,
                    value: NprFormatter.format(c.receivableBalancePaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.querySupplierDue:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final sups = await _supRepo.listSuppliers(bizWsId);
        final dueList =
            sups.where((s) => s.payableBalancePaisa > 0).toList();
        final total =
            dueList.fold<int>(0, (s, e) => s + e.payableBalancePaisa);
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'सप्लायरहरूलाई तिर्न बाँकी जम्मा रकम ${NprFormatter.format(total)} छ।'
              : 'You owe suppliers a total of ${NprFormatter.format(total)}.',
          highlight: AiQueryHighlight(
            title: 'Supplier Payables',
            primaryMetric: NprFormatter.format(total),
            periodLabel: entities.workspaceName ?? 'Business',
            details: dueList
                .take(5)
                .map(
                  (s) => AiDraftPreviewRow(
                    label: s.name,
                    value: NprFormatter.format(s.payableBalancePaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryInventory:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final products = await _invRepo.listProducts(bizWsId);
        final totalVal =
            products.fold<int>(0, (s, p) => s + p.inventoryValuationPaisa);
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'तपाईंको पसलमा ${products.length} प्रकारका सामानको जम्मा स्टक मूल्य (WAC) ${NprFormatter.format(totalVal)} छ।'
              : 'Current inventory valuation (WAC) across ${products.length} items is ${NprFormatter.format(totalVal)}.',
          highlight: AiQueryHighlight(
            title: 'Inventory Valuation (WAC)',
            primaryMetric: NprFormatter.format(totalVal),
            periodLabel: entities.workspaceName ?? 'Business',
            details: products
                .take(5)
                .map(
                  (p) => AiDraftPreviewRow(
                    label: '${p.name} (${p.quantityOnHand} ${p.unit})',
                    value: NprFormatter.format(p.inventoryValuationPaisa),
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryLowStock:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final products = await _invRepo.listProducts(bizWsId);
        final low =
            products.where((p) => p.isOutOfStock || p.isLowStock).toList();
        return FinancialQueryResult(
          isNepali: ne,
          replyText: low.isEmpty
              ? (ne
                  ? 'कुनै सामानको स्टक कम छैन।'
                  : 'All inventory products are sufficiently stocked.')
              : (ne
                  ? '${low.length} वटा सामानको स्टक कम वा सकिएको छ: ${low.take(3).map((e) => e.name).join(", ")}।'
                  : '${low.length} products are low or out of stock: ${low.take(3).map((e) => e.name).join(", ")}.'),
          highlight: AiQueryHighlight(
            title: 'Low & Out-of-Stock Alerts',
            primaryMetric: '${low.length} items need restock',
            periodLabel: entities.workspaceName ?? 'Business',
            details: low
                .take(5)
                .map(
                  (p) => AiDraftPreviewRow(
                    label: p.name,
                    value: '${p.quantityOnHand} ${p.unit} left',
                  ),
                )
                .toList(),
          ),
        );

      case AiIntentType.queryMonthlySales:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final bundle = await _bizReportRepo.buildBusinessReports(
          workspaceId: bizWsId,
          dateRange: range,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${range.preset.label} मा कुल बिक्री ${NprFormatter.format(bundle.profitAndLoss.netSalesPaisa)} भयो (${bundle.salesInvoices.length} बिल)।'
              : 'Total net sales for ${range.preset.label}: ${NprFormatter.format(bundle.profitAndLoss.netSalesPaisa)} across ${bundle.salesInvoices.length} invoices.',
          highlight: AiQueryHighlight(
            title: 'Business Sales (${range.preset.label})',
            primaryMetric:
                NprFormatter.format(bundle.profitAndLoss.netSalesPaisa),
            periodLabel: _periodSpan(range),
          ),
        );

      case AiIntentType.queryBusinessProfit:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final range = entities.dateRange ??
            DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);
        final bundle = await _bizReportRepo.buildBusinessReports(
          workspaceId: bizWsId,
          dateRange: range,
        );
        final dash = await _bizReportRepo.loadBusinessDashboard(
          workspaceId: bizWsId,
          dateRange: range,
        );
        final pnl = bundle.profitAndLoss;
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${range.preset.label} मा खुद नाफा (Accrual P&L) ${NprFormatter.format(pnl.netProfitPaisa)} छ। उपलब्ध नगद र बैंक मौज्दात ${NprFormatter.format(dash.cashAndBankBalancePaisa)} छ।'
              : 'Accrual net profit for ${range.preset.label} is ${NprFormatter.format(pnl.netProfitPaisa)} (Net Sales ${NprFormatter.format(pnl.netSalesPaisa)} - COGS ${NprFormatter.format(pnl.costOfGoodsSoldPaisa)} - Expenses ${NprFormatter.format(pnl.operatingExpensesPaisa)}). Cash & Bank balance is ${NprFormatter.format(dash.cashAndBankBalancePaisa)}.',
          highlight: AiQueryHighlight(
            title: 'Business Profit (Accrual P&L)',
            primaryMetric: NprFormatter.format(pnl.netProfitPaisa),
            periodLabel: _periodSpan(range),
            details: [
              AiDraftPreviewRow(
                label: 'Net Sales',
                value: NprFormatter.format(pnl.netSalesPaisa),
              ),
              AiDraftPreviewRow(
                label: 'Cost of Goods Sold',
                value: '- ${NprFormatter.format(pnl.costOfGoodsSoldPaisa)}',
              ),
              AiDraftPreviewRow(
                label: 'Operating Expenses',
                value: '- ${NprFormatter.format(pnl.operatingExpensesPaisa)}',
              ),
              AiDraftPreviewRow(
                label: 'Cash & Bank Balance',
                value: NprFormatter.format(dash.cashAndBankBalancePaisa),
              ),
            ],
          ),
        );

      case AiIntentType.searchInvoices:
        if (bizWsId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: 'No business workspace found.',
            highlight: null,
          );
        }
        final list = await _invPayRepo.listInvoices(
          workspaceId: bizWsId,
          searchQuery: entities.searchQuery ?? entities.customerName,
          dateRange: entities.dateRange,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: list.isEmpty
              ? (ne
                  ? 'खोजिएको इनभ्वाइस भेटिएन।'
                  : 'No matching invoices found.')
              : (ne
                  ? '${list.length} वटा इनभ्वाइस भेटिए।'
                  : 'Found ${list.length} matching invoice(s).'),
          highlight: list.isEmpty
              ? null
              : AiQueryHighlight(
                  title: 'Matching Invoices',
                  primaryMetric: '${list.length} invoice(s)',
                  periodLabel: entities.workspaceName ?? 'Business',
                  details: list
                      .take(5)
                      .map(
                        (i) => AiDraftPreviewRow(
                          label:
                              '${i.invoiceNumber} (${i.customerName ?? i.supplierName ?? "Cash"})',
                          value: NprFormatter.format(i.totalAmountPaisa),
                        ),
                      )
                      .toList(),
                ),
        );

      case AiIntentType.showCustomerLedger:
        if (bizWsId == null || entities.customerId == null) {
          return FinancialQueryResult(
            isNepali: ne,
            replyText: ne
                ? 'कुन ग्राहकको लेजर हेर्ने हो, नाम खुलाउनुहोस्।'
                : 'Please name the customer whose ledger you want to view.',
            highlight: null,
          );
        }
        final ledger = await _custRepo.getCustomerLedger(
          workspaceId: bizWsId,
          customerId: entities.customerId!,
        );
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? '${ledger.customer.name} को लेजर: जम्मा बिक्री ${NprFormatter.format(ledger.totalSalesPaisa)}, प्राप्त ${NprFormatter.format(ledger.totalPaymentsReceivedPaisa)}, बाँकी उधारो ${NprFormatter.format(ledger.outstandingBalancePaisa)}।'
              : '${ledger.customer.name} ledger: Billed ${NprFormatter.format(ledger.totalSalesPaisa)}, Received ${NprFormatter.format(ledger.totalPaymentsReceivedPaisa)}, Remaining due ${NprFormatter.format(ledger.outstandingBalancePaisa)}.',
          highlight: AiQueryHighlight(
            title: '${ledger.customer.name} Ledger',
            primaryMetric:
                NprFormatter.format(ledger.outstandingBalancePaisa),
            periodLabel: '${ledger.entries.length} ledger entries',
            details: ledger.entries.reversed
                .take(4)
                .map(
                  (e) => AiDraftPreviewRow(
                    label: e.title,
                    value: NprFormatter.format(
                      e.debitPaisa > 0 ? e.debitPaisa : e.creditPaisa,
                    ),
                  ),
                )
                .toList(),
          ),
        );

      default:
        return FinancialQueryResult(
          isNepali: ne,
          replyText: ne
              ? 'माफ गर्नुहोस्, मैले स्पष्ट बुझिन। उदाहरण: "आज ५०० खाना खर्च भयो", "Ram ले ५ हजार तिर्यो", वा "आजको खर्च कति भयो?"'
              : 'I could not determine the financial action yet. Try "Add NPR 500 expense for food", "Ram paid 5000", or "How much did I spend today?".',
          highlight: null,
        );
    }
  }

  String _periodSpan(DateRangeFilter range) {
    final start = _fmt.format(range.startInclusive.toLocal());
    final end = _fmt.format(
      range.endExclusive.subtract(const Duration(days: 1)).toLocal(),
    );
    return start == end ? start : '$start – $end';
  }
}
