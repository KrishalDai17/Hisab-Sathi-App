import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/database/seed_data.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../cloud_sync/presentation/sync_and_cloud_screen.dart';
import '../../../personal_finance/domain/finance_models.dart';
import '../../../workspace/domain/workspace_models.dart';
import '../../domain/business_models.dart';
import 'business_expenses_and_payments_screen.dart';
import 'business_reports_and_settings_screen.dart';
import 'customers_screen.dart';
import 'inventory_screen.dart';
import 'invoices_screen.dart';
import 'suppliers_screen.dart';
import 'udhaar_screen.dart';

class BusinessDashboardScreen extends ConsumerStatefulWidget {
  const BusinessDashboardScreen({super.key});

  @override
  ConsumerState<BusinessDashboardScreen> createState() =>
      _BusinessDashboardScreenState();
}

class _BusinessDashboardScreenState
    extends ConsumerState<BusinessDashboardScreen> {
  static final _dateFmt = DateFormat('MMM d, h:mm a');

  Future<void> _showBusinessWorkspaceSelector(
    WorkspaceEntity active,
    List<WorkspaceEntity> businesses,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Business Workspaces', style: AppTypography.headlineMedium),
            const SizedBox(height: 4),
            Text(
              'Each business maintains isolated ledgers, inventory, parties, and invoices.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: 14),
            ...businesses.map(
              (ws) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: CircleAvatar(
                  backgroundColor: AppColors.mintTint,
                  child: const Icon(
                    Icons.storefront_rounded,
                    color: AppColors.forestGreen,
                  ),
                ),
                title: Text(ws.name, style: AppTypography.titleSmall),
                subtitle: Text(
                  ws.businessCategory ?? 'Business Accounting',
                  style: AppTypography.bodySmall,
                ),
                trailing: ws.id == active.id
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.forestGreen,
                      )
                    : null,
                onTap: () {
                  ref.read(selectedBusinessWorkspaceIdProvider.notifier).state =
                      ws.id;
                  refreshBusinessModule(ref);
                  Navigator.of(ctx).pop();
                },
              ),
            ),
            const Divider(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showCreateBusinessDialog();
                },
                icon: const Icon(Icons.add_business_rounded),
                label: const Text('Create New Business Workspace'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCreateBusinessDialog() async {
    final nameCtrl = TextEditingController();
    final catCtrl = TextEditingController();
    final cashCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Business Workspace'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Business Name *',
                hintText: 'e.g. Pokhara Kirana Store',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: catCtrl,
              decoration: const InputDecoration(
                labelText: 'Category (Optional)',
                hintText: 'Retail, Wholesale, Service',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: cashCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Opening Cash Balance (NPR)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Create Business'),
          ),
        ],
      ),
    );

    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    final openingPaisa = NprFormatter.parsePaisa(cashCtrl.text) ?? 0;

    final profile = await ref.read(localUserProfileProvider.future);
    final created = await ref.read(workspaceRepositoryProvider).createWorkspace(
          ownerUserId: profile?.id ?? LocalSeedData.localUserId,
          name: nameCtrl.text.trim(),
          type: WorkspaceType.business,
          businessCategory:
              catCtrl.text.trim().isEmpty ? null : catCtrl.text.trim(),
        );
    if (openingPaisa > 0) {
      await ref
          .read(businessSettingsRepositoryProvider)
          .ensureBusinessWorkspaceProvisioned(
            created.id,
            openingCashPaisa: openingPaisa,
          );
    }
    if (mounted) {
      ref.read(selectedBusinessWorkspaceIdProvider.notifier).state = created.id;
      refreshBusinessModule(ref);
    }
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      ref.read(businessDateRangeProvider.notifier).state =
          DateRangeFilter.fromPreset(
        DatePeriodPreset.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  void _open(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) refreshBusinessModule(ref);
  }

  @override
  Widget build(BuildContext context) {
    final activeBizAsync = ref.watch(activeBusinessWorkspaceProvider);
    final bizList =
        ref.watch(businessWorkspacesProvider).valueOrNull ?? const [];
    final dashAsync = ref.watch(businessDashboardProvider);
    final dateRange = ref.watch(businessDateRangeProvider);

    return Scaffold(
      body: SafeArea(
        child: activeBizAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error loading business: $e')),
          data: (ws) => dashAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Dashboard error: $e')),
            data: (summary) => FutureBuilder<(int, int)>(
              future: () async {
                final custs = await ref
                    .read(customerRepositoryProvider)
                    .listCustomers(ws.id);
                final sups = await ref
                    .read(supplierRepositoryProvider)
                    .listSuppliers(ws.id);
                return (custs.length, sups.length);
              }(),
              builder: (context, countsSnap) {
                final custCount = countsSnap.data?.$1 ?? 0;
                final supCount = countsSnap.data?.$2 ?? 0;

                return RefreshIndicator(
                  onRefresh: () async => refreshBusinessModule(ref),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                    children: [
                      // Header matching Reference ("My Business" + "Small Shop v")
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () => _showBusinessWorkspaceSelector(
                                ws,
                                bizList.isEmpty ? [ws] : bizList,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'My Business',
                                    style: AppTypography.bodySmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          ws.name,
                                          style: AppTypography.headlineLarge,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        color: AppColors.textPrimary,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Cloud Sync & Backup',
                            icon: const Icon(Icons.cloud_sync_outlined),
                            onPressed: () => _open(
                              SyncAndCloudScreen(workspaceId: ws.id),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Business & Nepal Tax Settings',
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () => _open(const BusinessSettingsScreen()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // Date Filter Chips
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
                                selected: dateRange.preset == p,
                                selectedColor: AppColors.mintTint,
                                onSelected: (_) => ref
                                    .read(businessDateRangeProvider.notifier)
                                    .state = DateRangeFilter.fromPreset(p),
                              ),
                              const SizedBox(width: 6),
                            ],
                            ActionChip(
                              avatar: const Icon(
                                Icons.date_range_rounded,
                                size: 16,
                              ),
                              label: const Text('Custom'),
                              onPressed: _pickCustomDateRange,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Dark Forest-Green Business Overview Hero Card (Reference Match)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              AppColors.forestGreen,
                              AppColors.forestGreenDark,
                            ],
                          ),
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusLg),
                          boxShadow: AppSpacing.heroShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Business Overview',
                                      style: AppTypography.bodySmall.copyWith(
                                        color: AppColors.mintText,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      NprFormatter.format(
                                        summary.cashAndBankBalancePaisa,
                                      ),
                                      style: AppTypography.displayLarge
                                          .copyWith(
                                        color: AppColors.surfaceWhite,
                                      ),
                                    ),
                                    Text(
                                      'Cash, Bank & Wallet Balance',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.mintText,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(
                                  width: 84,
                                  height: 48,
                                  child: CustomPaint(
                                    painter: _SparklinePainter(),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: _HeroMetric(
                                      icon: Icons.arrow_upward_rounded,
                                      iconColor: AppColors.incomeArrowBright,
                                      label: 'Sales',
                                      value: NprFormatter.format(
                                        summary.totalSalesPaisa,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 30,
                                    color: Colors.white24,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: _HeroMetric(
                                      icon: Icons.arrow_downward_rounded,
                                      iconColor: const Color(0xFFE6B85C),
                                      label: 'Purchases',
                                      value: NprFormatter.format(
                                        summary.totalPurchasesPaisa,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // 2x2 Reference Grid: Customers | Suppliers | Udhaar | Stock Alert
                      Row(
                        children: [
                          Expanded(
                            child: _KpiTile(
                              icon: Icons.groups_outlined,
                              iconBg: AppColors.incomeIconBg,
                              iconColor: AppColors.forestGreen,
                              label: 'Customers',
                              value: '$custCount',
                              onTap: () => _open(const CustomersScreen()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _KpiTile(
                              icon: Icons.storefront_outlined,
                              iconBg: AppColors.warningBg,
                              iconColor: AppColors.warningAmber,
                              label: 'Suppliers',
                              value: '$supCount',
                              onTap: () => _open(const SuppliersScreen()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _KpiTile(
                              icon: Icons.account_balance_wallet_outlined,
                              iconBg: AppColors.infoBg,
                              iconColor: AppColors.infoBlue,
                              label: 'Udhaar Due',
                              value: NprFormatter.format(
                                summary.outstandingCustomerDuesPaisa,
                              ),
                              onTap: () => _open(const UdhaarScreen()),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _KpiTile(
                              icon: Icons.warning_amber_rounded,
                              iconBg: AppColors.expenseIconBg,
                              iconColor: AppColors.expenseRed,
                              label: 'Stock Alert',
                              value: '${summary.lowStockProducts.length}',
                              onTap: () => _open(const InventoryScreen()),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Financial Snapshot (Cash Received, Paid, Expenses, Estimated Profit, Inventory Value)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.borderLight),
                          boxShadow: AppSpacing.cardShadow,
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Money Received',
                                    value: NprFormatter.format(
                                      summary.totalMoneyReceivedPaisa,
                                    ),
                                    color: AppColors.incomeGreen,
                                  ),
                                ),
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Money Paid',
                                    value: NprFormatter.format(
                                      summary.totalMoneyPaidPaisa,
                                    ),
                                    color: AppColors.expenseRed,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Expenses',
                                    value: NprFormatter.format(
                                      summary.totalExpensesPaisa,
                                    ),
                                    color: AppColors.expenseRed,
                                  ),
                                ),
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Est. Profit (Accrual)',
                                    value: NprFormatter.format(
                                      summary.estimatedProfitPaisa,
                                    ),
                                    color: summary.estimatedProfitPaisa >= 0
                                        ? AppColors.forestGreen
                                        : AppColors.expenseRed,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 18),
                            Row(
                              children: [
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Supplier Payables',
                                    value: NprFormatter.format(
                                      summary.outstandingSupplierDuesPaisa,
                                    ),
                                    color: AppColors.warningAmber,
                                  ),
                                ),
                                Expanded(
                                  child: _SmallStat(
                                    label: 'Inventory Value',
                                    value: NprFormatter.format(
                                      summary.inventoryValuePaisa,
                                    ),
                                    color: AppColors.forestGreen,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Quick Actions Row / Grid
                      Text('Quick Actions', style: AppTypography.titleMedium),
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: 4,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 0.92,
                        children: [
                          _QuickActionTile(
                            icon: Icons.point_of_sale_rounded,
                            label: 'New Sale',
                            color: AppColors.forestGreen,
                            onTap: () => _open(
                              const CreateInvoiceScreen(
                                initialType: InvoiceType.sale,
                              ),
                            ),
                          ),
                          _QuickActionTile(
                            icon: Icons.shopping_cart_outlined,
                            label: 'Purchase',
                            color: AppColors.infoBlue,
                            onTap: () => _open(
                              const CreateInvoiceScreen(
                                initialType: InvoiceType.purchase,
                              ),
                            ),
                          ),
                          _QuickActionTile(
                            icon: Icons.receipt_long_outlined,
                            label: 'Invoices',
                            color: AppColors.forestGreen,
                            onTap: () => _open(const InvoicesScreen()),
                          ),
                          _QuickActionTile(
                            icon: Icons.inventory_2_outlined,
                            label: 'Inventory',
                            color: AppColors.warningAmber,
                            onTap: () => _open(const InventoryScreen()),
                          ),
                          _QuickActionTile(
                            icon: Icons.money_off_rounded,
                            label: 'Expenses',
                            color: AppColors.expenseRed,
                            onTap: () => _open(const BusinessExpensesScreen()),
                          ),
                          _QuickActionTile(
                            icon: Icons.payments_outlined,
                            label: 'Payments',
                            color: AppColors.incomeGreen,
                            onTap: () => _open(const PaymentsScreen()),
                          ),
                          _QuickActionTile(
                            icon: Icons.analytics_outlined,
                            label: 'Reports',
                            color: AppColors.forestGreen,
                            onTap: () => _open(const BusinessReportsScreen()),
                          ),
                          _QuickActionTile(
                            icon: Icons.tune_rounded,
                            label: 'Tax/PAN',
                            color: AppColors.textSecondary,
                            onTap: () => _open(const BusinessSettingsScreen()),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Monthly Sales & Cost Trend Chart
                      _MonthlyTrendCard(points: summary.trendPoints),
                      const SizedBox(height: 16),
                      // Low Stock Alert List if any
                      if (summary.lowStockProducts.isNotEmpty) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Low & Out-of-Stock Alerts',
                              style: AppTypography.titleMedium,
                            ),
                            TextButton(
                              onPressed: () => _open(const InventoryScreen()),
                              child: const Text('Restock ->'),
                            ),
                          ],
                        ),
                        ...summary.lowStockProducts.take(3).map(
                              (p) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppColors.alertBackground,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusSm,
                                  ),
                                  border: Border.all(
                                    color: AppColors.alertBorder,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      p.name,
                                      style: AppTypography.titleSmall,
                                    ),
                                    Text(
                                      '${p.quantityOnHand} ${p.unit} left',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: AppColors.expenseRed,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        const SizedBox(height: 12),
                      ],
                      // Recent Activity (Invoices & Payments)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Recent Activity',
                            style: AppTypography.titleMedium,
                          ),
                          TextButton(
                            onPressed: () => _open(const InvoicesScreen()),
                            child: const Text('See All ->'),
                          ),
                        ],
                      ),
                      if (summary.recentInvoices.isEmpty &&
                          summary.recentPayments.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceWhite,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                            border: Border.all(color: AppColors.borderLight),
                          ),
                          child: const Center(
                            child: Text(
                              'No invoices or payments yet. Create a sale or purchase to begin.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      else ...[
                        ...summary.recentInvoices.take(4).map(
                              (inv) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusMd,
                                    ),
                                    side: const BorderSide(
                                      color: AppColors.borderLight,
                                    ),
                                  ),
                                  tileColor: AppColors.surfaceWhite,
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        inv.invoiceType == InvoiceType.sale
                                            ? AppColors.incomeIconBg
                                            : AppColors.warningBg,
                                    child: Icon(
                                      inv.invoiceType == InvoiceType.sale
                                          ? Icons.trending_up_rounded
                                          : Icons.shopping_bag_outlined,
                                      color:
                                          inv.invoiceType == InvoiceType.sale
                                              ? AppColors.incomeGreen
                                              : AppColors.warningAmber,
                                    ),
                                  ),
                                  title: Text(
                                    '${inv.invoiceNumber} • ${inv.customerName ?? inv.supplierName ?? 'Walk-in'}',
                                    style: AppTypography.titleSmall,
                                  ),
                                  subtitle: Text(
                                    '${inv.invoiceType.label} • ${_dateFmt.format(inv.issuedAt.toLocal())}',
                                    style: AppTypography.bodySmall,
                                  ),
                                  trailing: Text(
                                    NprFormatter.format(inv.totalAmountPaisa),
                                    style: AppTypography.amountMedium,
                                  ),
                                  onTap: () => _open(
                                    InvoiceDetailScreen(
                                      workspaceId: ws.id,
                                      invoiceId: inv.id,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ...summary.recentPayments.take(3).map(
                              (p) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusMd,
                                    ),
                                    side: const BorderSide(
                                      color: AppColors.borderLight,
                                    ),
                                  ),
                                  tileColor: AppColors.surfaceWhite,
                                  leading: CircleAvatar(
                                    backgroundColor:
                                        p.paymentDirection == 'inbound'
                                            ? AppColors.incomeIconBg
                                            : AppColors.expenseIconBg,
                                    child: Icon(
                                      p.paymentDirection == 'inbound'
                                          ? Icons.south_west_rounded
                                          : Icons.north_east_rounded,
                                      color: p.paymentDirection == 'inbound'
                                          ? AppColors.incomeGreen
                                          : AppColors.expenseRed,
                                    ),
                                  ),
                                  title: Text(
                                    p.customerName ??
                                        p.supplierName ??
                                        p.notes ??
                                        'Payment',
                                    style: AppTypography.titleSmall,
                                  ),
                                  subtitle: Text(
                                    '${p.paymentMethod.toUpperCase()} • ${_dateFmt.format(p.paidAt.toLocal())}',
                                    style: AppTypography.bodySmall,
                                  ),
                                  trailing: Text(
                                    NprFormatter.format(
                                      p.paymentDirection == 'inbound'
                                          ? p.amountPaisa
                                          : -p.amountPaisa,
                                      showSign: true,
                                    ),
                                    style: AppTypography.amountMedium.copyWith(
                                      color: p.paymentDirection == 'inbound'
                                          ? AppColors.incomeGreen
                                          : AppColors.expenseRed,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.mintText,
                ),
              ),
              Text(
                value,
                style: AppTypography.titleSmall.copyWith(
                  color: AppColors.surfaceWhite,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.surfaceWhite,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.borderLight),
          boxShadow: AppSpacing.cardShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTypography.bodySmall),
                  Text(
                    value,
                    style: AppTypography.titleMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SmallStat extends StatelessWidget {
  const _SmallStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTypography.labelSmall),
        const SizedBox(height: 2),
        Text(value, style: AppTypography.amountMedium.copyWith(color: color)),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceWhite,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 6),
            Text(
              label,
              style: AppTypography.labelSmall,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyTrendCard extends StatelessWidget {
  const _MonthlyTrendCard({required this.points});
  final List<PeriodTrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final maxVal = points.fold<int>(
      1,
      (m, p) => [m, p.incomePaisa, p.expensePaisa].reduce(
        (a, b) => a > b ? a : b,
      ),
    );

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Monthly Sales & Costs', style: AppTypography.titleMedium),
              Row(
                children: [
                  _LegendDot(AppColors.forestGreen, 'Sales'),
                  const SizedBox(width: 10),
                  _LegendDot(AppColors.expenseRed, 'COGS/Exp'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: points.map((p) {
                final sH = (p.incomePaisa * 70 / maxVal).clamp(4.0, 70.0);
                final eH = (p.expensePaisa * 70 / maxVal).clamp(4.0, 70.0);
                return Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            width: 10,
                            height: sH,
                            decoration: BoxDecoration(
                              color: AppColors.forestGreen,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Container(
                            width: 10,
                            height: eH,
                            decoration: BoxDecoration(
                              color: AppColors.expenseRed,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(p.label, style: AppTypography.labelSmall),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.color, this.label);
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: AppTypography.labelSmall),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final pts = [
      Offset(0, size.height * 0.85),
      Offset(size.width * 0.22, size.height * 0.65),
      Offset(size.width * 0.44, size.height * 0.72),
      Offset(size.width * 0.68, size.height * 0.35),
      Offset(size.width, size.height * 0.12),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.incomeArrowBright.withValues(alpha: 0.35),
            AppColors.incomeArrowBright.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.incomeArrowBright
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
