import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../personal_finance/domain/finance_models.dart';
import '../../domain/business_models.dart';
import '../../services/invoice_pdf_service.dart';

class BusinessReportsScreen extends ConsumerStatefulWidget {
  const BusinessReportsScreen({super.key});

  @override
  ConsumerState<BusinessReportsScreen> createState() =>
      _BusinessReportsScreenState();
}

class _BusinessReportsScreenState extends ConsumerState<BusinessReportsScreen> {
  static final _dateFmt = DateFormat('MMM d, yyyy');
  String _selectedReport = 'pnl';

  static const _reportTabs = <(String, String)>[
    ('pnl', '1. Profit & Loss'),
    ('sales', '2. Sales'),
    ('purchases', '3. Purchases'),
    ('expenses', '4. Expenses'),
    ('cust_dues', '5. Customer Dues'),
    ('sup_dues', '6. Supplier Dues'),
    ('inv_val', '7. Inventory Val.'),
    ('stock_mov', '8. Stock Moves'),
    ('cash_flow', '9. Cash Flow'),
    ('tax', '10. Tax Summary'),
    ('ledger', '11. Acct Ledger'),
    ('trial_bal', '12. Trial Balance'),
  ];

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      ref.read(businessReportDateRangeProvider.notifier).state =
          DateRangeFilter.fromPreset(
        DatePeriodPreset.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final range = ref.watch(businessReportDateRangeProvider);
    final bundleAsync = ref.watch(businessReportsProvider);
    final settingsAsync = ref.watch(businessSettingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Business Reports'),
        actions: [
          IconButton(
            tooltip: 'Print / Export PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () {
              final b = bundleAsync.valueOrNull;
              final s = settingsAsync.valueOrNull;
              if (b != null && s != null) {
                InvoicePdfService.printBusinessReport(bundle: b, settings: s);
              }
            },
          ),
          IconButton(
            tooltip: 'Share Report PDF',
            icon: const Icon(Icons.share_outlined),
            onPressed: () {
              final b = bundleAsync.valueOrNull;
              final s = settingsAsync.valueOrNull;
              if (b != null && s != null) {
                InvoicePdfService.shareBusinessReport(bundle: b, settings: s);
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final p in const [
                        DatePeriodPreset.today,
                        DatePeriodPreset.thisWeek,
                        DatePeriodPreset.thisMonth,
                        DatePeriodPreset.thisYear,
                      ]) ...[
                        ChoiceChip(
                          label: Text(p.label),
                          selected: range.preset == p,
                          onSelected: (_) => ref
                              .read(businessReportDateRangeProvider.notifier)
                              .state = DateRangeFilter.fromPreset(p),
                        ),
                        const SizedBox(width: 6),
                      ],
                      ActionChip(
                        avatar: const Icon(Icons.date_range_rounded, size: 16),
                        label: Text(
                          range.preset == DatePeriodPreset.custom
                              ? 'Custom Range'
                              : 'Custom',
                        ),
                        onPressed: _pickCustomRange,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _reportTabs.map((t) {
                      final selected = _selectedReport == t.$1;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(t.$2),
                          selected: selected,
                          selectedColor: AppColors.mintTint,
                          onSelected: (_) =>
                              setState(() => _selectedReport = t.$1),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: bundleAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (b) => ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                children: [_buildSelectedReport(b)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedReport(BusinessReportsBundle b) {
    switch (_selectedReport) {
      case 'pnl':
        final p = b.profitAndLoss;
        return _ReportCard(
          title: 'Profit & Loss (Double-Entry Accrual)',
          subtitle:
              'Accrual accounting excludes loan collections or capital cash; inventory COGS uses Weighted Average Cost.',
          rows: [
            _KV('Sales Revenue (4001)', NprFormatter.format(p.salesRevenuePaisa)),
            _KV('Sales Returns (4002)', '- ${NprFormatter.format(p.salesReturnsPaisa)}'),
            _KV('Net Sales', NprFormatter.format(p.netSalesPaisa), bold: true),
            _KV('Cost of Goods Sold (5001)', '- ${NprFormatter.format(p.costOfGoodsSoldPaisa)}'),
            _KV('Gross Profit', NprFormatter.format(p.grossProfitPaisa), bold: true),
            _KV('Operating Expenses (5200)', '- ${NprFormatter.format(p.operatingExpensesPaisa)}'),
            _KV(
              'Net Accounting Profit',
              NprFormatter.format(p.netProfitPaisa),
              bold: true,
              valueColor: p.netProfitPaisa >= 0
                  ? AppColors.incomeGreen
                  : AppColors.expenseRed,
            ),
          ],
        );
      case 'sales':
        final total = b.salesInvoices.fold<int>(0, (s, i) => s + i.totalAmountPaisa);
        return _ReportCard(
          title: 'Sales Report (${b.salesInvoices.length} invoices)',
          subtitle: 'Total Billed Sales: ${NprFormatter.format(total)}',
          rows: b.salesInvoices.isEmpty
              ? [const _KV('No sales in selected period', '—')]
              : b.salesInvoices
                  .map(
                    (i) => _KV(
                      '${i.invoiceNumber} • ${i.customerName ?? 'Cash'}',
                      NprFormatter.format(i.totalAmountPaisa),
                    ),
                  )
                  .toList(),
        );
      case 'purchases':
        final total =
            b.purchaseInvoices.fold<int>(0, (s, i) => s + i.totalAmountPaisa);
        return _ReportCard(
          title: 'Purchase Report (${b.purchaseInvoices.length} bills)',
          subtitle: 'Total Purchases: ${NprFormatter.format(total)}',
          rows: b.purchaseInvoices.isEmpty
              ? [const _KV('No purchases in selected period', '—')]
              : b.purchaseInvoices
                  .map(
                    (i) => _KV(
                      '${i.invoiceNumber} • ${i.supplierName ?? 'Cash'}',
                      NprFormatter.format(i.totalAmountPaisa),
                    ),
                  )
                  .toList(),
        );
      case 'expenses':
        final total = b.expenses.fold<int>(0, (s, e) => s + e.amountPaisa);
        return _ReportCard(
          title: 'Expense Report (${b.expenses.length} entries)',
          subtitle: 'Total Expenses: ${NprFormatter.format(total)}',
          rows: b.expenses.isEmpty
              ? [const _KV('No expenses in selected period', '—')]
              : b.expenses
                  .map(
                    (e) => _KV(
                      '${e.description} (${e.categoryName ?? ''})',
                      NprFormatter.format(e.amountPaisa),
                    ),
                  )
                  .toList(),
        );
      case 'cust_dues':
        final total = b.customersWithDues.fold<int>(
          0,
          (s, c) => s + c.receivableBalancePaisa,
        );
        return _ReportCard(
          title: 'Customer Outstanding Report',
          subtitle: 'Total Receivables: ${NprFormatter.format(total)}',
          rows: b.customersWithDues.isEmpty
              ? [const _KV('All customer dues settled', 'रू 0')]
              : b.customersWithDues
                  .map(
                    (c) => _KV(
                      c.name,
                      NprFormatter.format(c.receivableBalancePaisa),
                      valueColor: AppColors.expenseRed,
                    ),
                  )
                  .toList(),
        );
      case 'sup_dues':
        final total = b.suppliersWithDues.fold<int>(
          0,
          (s, sup) => s + sup.payableBalancePaisa,
        );
        return _ReportCard(
          title: 'Supplier Outstanding Report',
          subtitle: 'Total Payables: ${NprFormatter.format(total)}',
          rows: b.suppliersWithDues.isEmpty
              ? [const _KV('All supplier dues settled', 'रू 0')]
              : b.suppliersWithDues
                  .map(
                    (s) => _KV(
                      s.name,
                      NprFormatter.format(s.payableBalancePaisa),
                      valueColor: AppColors.warningAmber,
                    ),
                  )
                  .toList(),
        );
      case 'inv_val':
        final total = b.products.fold<int>(
          0,
          (s, p) => s + p.inventoryValuationPaisa,
        );
        return _ReportCard(
          title: 'Inventory Valuation Report (WAC)',
          subtitle: 'Total Stock Asset Value: ${NprFormatter.format(total)}',
          rows: b.products.isEmpty
              ? [const _KV('No inventory products', '—')]
              : b.products
                  .map(
                    (p) => _KV(
                      '${p.name} (${p.quantityOnHand} ${p.unit} @ ${NprFormatter.format(p.weightedAvgCostPaisa)})',
                      NprFormatter.format(p.inventoryValuationPaisa),
                    ),
                  )
                  .toList(),
        );
      case 'stock_mov':
        return _ReportCard(
          title: 'Stock Movement Report (${b.stockMovements.length})',
          subtitle: 'Chronological stock in/out/adjustment audit log',
          rows: b.stockMovements.isEmpty
              ? [const _KV('No stock movements in period', '—')]
              : b.stockMovements
                  .map(
                    (m) => _KV(
                      '${_dateFmt.format(m.occurredAt.toLocal())} • ${m.productName} (${m.movementType})',
                      '${m.quantityDelta >= 0 ? '+' : ''}${m.quantityDelta}',
                      valueColor: m.quantityDelta >= 0
                          ? AppColors.incomeGreen
                          : AppColors.expenseRed,
                    ),
                  )
                  .toList(),
        );
      case 'cash_flow':
        final net = b.totalCashInPaisa - b.totalCashOutPaisa;
        return _ReportCard(
          title: 'Cash Flow Summary',
          subtitle:
              'Tracks actual cash, bank, and wallet inflows/outflows (distinct from accrual profit).',
          rows: [
            _KV(
              'Total Cash/Bank Received In',
              NprFormatter.format(b.totalCashInPaisa),
              valueColor: AppColors.incomeGreen,
            ),
            _KV(
              'Total Cash/Bank Paid Out',
              NprFormatter.format(b.totalCashOutPaisa),
              valueColor: AppColors.expenseRed,
            ),
            _KV(
              'Net Cash Movement',
              NprFormatter.format(net),
              bold: true,
              valueColor:
                  net >= 0 ? AppColors.incomeGreen : AppColors.expenseRed,
            ),
          ],
        );
      case 'tax':
        final t = b.taxSummary;
        return _ReportCard(
          title: 'Tax Summary Report',
          subtitle:
              'Configurable tax summary; businesses must verify applicable Nepal IRD VAT/PAN filing rules.',
          rows: [
            _KV('Taxable Net Sales', NprFormatter.format(t.taxableSalesPaisa)),
            _KV('Output Tax Collected', NprFormatter.format(t.outputTaxCollectedPaisa)),
            _KV('Taxable Net Purchases', NprFormatter.format(t.taxablePurchasesPaisa)),
            _KV('Input Tax Paid', NprFormatter.format(t.inputTaxPaidPaisa)),
            _KV(
              'Net Tax Position (Output - Input)',
              NprFormatter.format(t.netTaxPayablePaisa),
              bold: true,
            ),
          ],
        );
      case 'ledger':
        return _ReportCard(
          title: 'Account Ledger (${b.journalEntries.length} posted entries)',
          subtitle: 'Immutable double-entry journal lines for this period',
          rows: b.journalEntries.isEmpty
              ? [const _KV('No posted journal entries in period', '—')]
              : b.journalEntries
                  .map(
                    (je) => _KV(
                      '${_dateFmt.format(je.transactionDate.toLocal())} • ${je.description}',
                      'Dr ${NprFormatter.format(je.totalDebitsPaisa)} / Cr ${NprFormatter.format(je.totalCreditsPaisa)}',
                    ),
                  )
                  .toList(),
        );
      case 'trial_bal':
      default:
        return _ReportCard(
          title: 'Trial Balance (Cumulative Posted Journal)',
          subtitle:
              'Total Debits = Total Credits verifies ledger integrity. Note: Not a complete statutory Balance Sheet.',
          rows: [
            ...b.trialBalance.map(
              (tb) => _KV(
                '${tb.accountCode} ${tb.accountName}',
                'Dr ${NprFormatter.format(tb.debitTotalPaisa)} | Cr ${NprFormatter.format(tb.creditTotalPaisa)}',
              ),
            ),
            const _KV('---', '---'),
            _KV(
              'TOTALS',
              'Dr ${NprFormatter.format(b.trialBalanceTotalDebitsPaisa)} | Cr ${NprFormatter.format(b.trialBalanceTotalCreditsPaisa)}',
              bold: true,
              valueColor: b.trialBalanceTotalDebitsPaisa ==
                      b.trialBalanceTotalCreditsPaisa
                  ? AppColors.incomeGreen
                  : AppColors.expenseRed,
            ),
          ],
        );
    }
  }
}

class _KV {
  const _KV(this.label, this.value, {this.bold = false, this.valueColor});
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.title,
    required this.subtitle,
    required this.rows,
  });

  final String title;
  final String subtitle;
  final List<_KV> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: AppSpacing.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTypography.titleMedium),
          const SizedBox(height: 4),
          Text(subtitle, style: AppTypography.bodySmall),
          const Divider(height: 22),
          ...rows.map(
            (r) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      r.label,
                      style: r.bold
                          ? AppTypography.titleSmall
                          : AppTypography.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    r.value,
                    style: (r.bold
                            ? AppTypography.titleSmall
                            : AppTypography.amountMedium)
                        .copyWith(color: r.valueColor),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class BusinessSettingsScreen extends ConsumerStatefulWidget {
  const BusinessSettingsScreen({super.key});

  @override
  ConsumerState<BusinessSettingsScreen> createState() =>
      _BusinessSettingsScreenState();
}

class _BusinessSettingsScreenState
    extends ConsumerState<BusinessSettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _panCtrl = TextEditingController();
  final _vatCtrl = TextEditingController();
  final _taxPercentCtrl = TextEditingController();
  bool _isTaxInclusive = false;
  bool _allowNegativeStock = false;
  bool _loaded = false;
  bool _saving = false;
  late String _workspaceId;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _categoryCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _panCtrl.dispose();
    _vatCtrl.dispose();
    _taxPercentCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final taxPct = double.tryParse(_taxPercentCtrl.text.trim()) ?? 0;
    final taxBps = (taxPct * 100).round().clamp(0, 10000);
    setState(() => _saving = true);
    try {
      await ref.read(businessSettingsRepositoryProvider).updateSettings(
            UpdateBusinessSettingsInput(
              workspaceId: _workspaceId,
              businessName: _nameCtrl.text,
              businessCategory: _categoryCtrl.text,
              businessAddress: _addressCtrl.text,
              businessPhone: _phoneCtrl.text,
              businessEmail: _emailCtrl.text,
              panNumber: _panCtrl.text,
              vatNumber: _vatCtrl.text,
              defaultTaxRateBps: taxBps,
              isTaxInclusive: _isTaxInclusive,
              allowNegativeStock: _allowNegativeStock,
            ),
          );
      if (mounted) {
        refreshBusinessModule(ref);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Business & Nepal tax settings saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(businessSettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Business & Nepal Tax Settings')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (s) {
          if (!_loaded) {
            _loaded = true;
            _workspaceId = s.workspaceId;
            _nameCtrl.text = s.businessName;
            _categoryCtrl.text = s.businessCategory ?? '';
            _addressCtrl.text = s.businessAddress ?? '';
            _phoneCtrl.text = s.businessPhone ?? '';
            _emailCtrl.text = s.businessEmail ?? '';
            _panCtrl.text = s.panNumber ?? '';
            _vatCtrl.text = s.vatNumber ?? '';
            _taxPercentCtrl.text =
                (s.defaultTaxRateBps / 100).toStringAsFixed(s.defaultTaxRateBps % 100 == 0 ? 0 : 2);
            _isTaxInclusive = s.isTaxInclusive;
            _allowNegativeStock = s.allowNegativeStock;
          }

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text('Business Profile', style: AppTypography.titleMedium),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Business Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _categoryCtrl,
                decoration: const InputDecoration(
                  labelText: 'Category (e.g. Kirana, Hardware, Cafe)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _phoneCtrl,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _emailCtrl,
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Nepal Tax Configuration', style: AppTypography.titleMedium),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _panCtrl,
                      decoration:
                          const InputDecoration(labelText: 'PAN Number'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _vatCtrl,
                      decoration:
                          const InputDecoration(labelText: 'VAT Reg. Number'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _taxPercentCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Default Configurable Tax Rate (%)',
                  helperText: 'Set 0 for non-VAT, or 13 for standard VAT.',
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tax-inclusive default pricing'),
                value: _isTaxInclusive,
                onChanged: (v) => setState(() => _isTaxInclusive = v),
              ),
              const Divider(height: 24),
              Text('Inventory Controls', style: AppTypography.titleMedium),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Allow negative stock on sales'),
                subtitle: const Text(
                  'Warning: Enabling this allows billing even when stock on hand is 0 or less.',
                ),
                value: _allowNegativeStock,
                onChanged: (v) async {
                  if (v) {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Enable Negative Stock?'),
                        content: const Text(
                          'Negative stock can cause inaccurate inventory valuation until purchases are recorded. Continue?',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Enable'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true && mounted) {
                      setState(() => _allowNegativeStock = true);
                    }
                  } else {
                    setState(() => _allowNegativeStock = false);
                  }
                },
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                ),
                child: Text(
                  'Disclaimer: Tax rates and invoice layouts are configurable tools. Businesses must verify applicable Nepal Inland Revenue Department (IRD) rules.',
                  style: AppTypography.bodySmall,
                ),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Saving...' : 'Save Business Settings'),
              ),
            ],
          );
        },
      ),
    );
  }
}
