import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../ai_assistant/presentation/hisab_ai_screen.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../personal_finance/presentation/screens/accounts_screen.dart';
import '../../personal_finance/presentation/screens/budgets_screen.dart';
import '../../personal_finance/presentation/screens/recurring_transactions_screen.dart';
import '../../personal_finance/presentation/screens/savings_goals_screen.dart';
import '../../personal_finance/presentation/screens/transaction_detail_screen.dart';
import '../../personal_finance/presentation/screens/transaction_form_screen.dart';
import '../../personal_finance/presentation/screens/transaction_history_screen.dart';
import '../../workspace/domain/workspace_models.dart';
import 'widgets/balance_hero_card.dart';
import 'widgets/expense_alert_banner.dart';
import 'widgets/quick_actions_row.dart';
import 'widgets/transaction_tile.dart';

/// Main Personal Finance Dashboard wired to reactive Drift SQLite repositories.
/// Preserves the Phase 1 visual layout while exposing real balances, date filters,
/// budget warnings, category breakdowns, savings progress, and account cards.
class HomeDashboardScreen extends ConsumerStatefulWidget {
  const HomeDashboardScreen({
    super.key,
    required this.onPhaseFeatureTap,
    this.onNavigateToReports,
  });

  final void Function(String title, String description) onPhaseFeatureTap;
  final VoidCallback? onNavigateToReports;

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen> {
  bool _isBalanceVisible = true;

  Future<void> _showWorkspaceSwitcher(
    WorkspaceEntity active,
    List<WorkspaceEntity> workspaces,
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
            Text('Switch Workspace', style: AppTypography.headlineMedium),
            const SizedBox(height: 6),
            Text(
              'Personal and Business records remain strictly isolated.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: 14),
            ...workspaces.map(
              (ws) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: CircleAvatar(
                  backgroundColor: AppColors.mintTint,
                  child: Icon(
                    ws.isBusiness
                        ? Icons.storefront_rounded
                        : Icons.person_outline_rounded,
                    color: AppColors.forestGreen,
                  ),
                ),
                title: Text(ws.name, style: AppTypography.titleSmall),
                subtitle: Text(
                  ws.isBusiness ? 'Business Workspace' : 'Personal Workspace',
                  style: AppTypography.bodySmall,
                ),
                trailing: ws.id == active.id
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.forestGreen,
                      )
                    : null,
                onTap: () async {
                  await ref
                      .read(activeWorkspaceProvider.notifier)
                      .switchWorkspace(ws.id);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCustomDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: now.subtract(const Duration(days: 30)),
        end: now,
      ),
    );
    if (picked != null) {
      ref.read(dashboardDateRangeProvider.notifier).state =
          DateRangeFilter.fromPreset(
        DatePeriodPreset.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  Future<void> _openTransactionForm(TransactionType type) async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => TransactionFormScreen(transactionType: type),
      ),
    );
  }

  void _showNotificationsSheet(WorkspaceDashboardSummary summary) {
    showModalBottomSheet<void>(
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
            Text('Personal Finance Alerts', style: AppTypography.headlineMedium),
            const SizedBox(height: 14),
            if (summary.hasActiveBudget &&
                summary.budgetHealthStatus != BudgetHealthStatus.normal)
              _NotificationPreviewItem(
                icon: Icons.warning_amber_rounded,
                color: AppColors.expenseRed,
                bgColor: AppColors.expenseIconBg,
                title: summary.budgetHealthStatus == BudgetHealthStatus.danger
                    ? 'Budget Exceeded (${summary.budgetUsedPercent}%)'
                    : 'Budget Warning (${summary.budgetUsedPercent}%)',
                subtitle:
                    'Expenses reached ${NprFormatter.format(summary.monthlyExpensePaisa)} of ${NprFormatter.format(summary.monthlyBudgetLimitPaisa)}.',
              ),
            if (summary.dueRecurringCount > 0) ...[
              const SizedBox(height: 10),
              _NotificationPreviewItem(
                icon: Icons.repeat_rounded,
                color: AppColors.warningAmber,
                bgColor: AppColors.warningBg,
                title:
                    '${summary.dueRecurringCount} Recurring Schedule(s) Due',
                subtitle:
                    'Open Recurring Transactions to review and confirm posting.',
              ),
            ],
            if (!(summary.hasActiveBudget &&
                    summary.budgetHealthStatus != BudgetHealthStatus.normal) &&
                summary.dueRecurringCount == 0)
              const _NotificationPreviewItem(
                icon: Icons.check_circle_outline_rounded,
                color: AppColors.forestGreen,
                bgColor: AppColors.incomeIconBg,
                title: 'All Caught Up',
                subtitle:
                    'No budget overruns or pending recurring dues right now.',
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(localUserProfileProvider);
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    final workspacesAsync = ref.watch(workspacesListProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);
    final activeDateRange = ref.watch(dashboardDateRangeProvider);

    final userName = profileAsync.valueOrNull?.fullName ?? 'Ram Kumar';
    final activeWorkspace = workspaceAsync.valueOrNull;
    final allWorkspaces = workspacesAsync.valueOrNull ?? const [];

    return SafeArea(
      bottom: false,
      child: summaryAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.forestGreen),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load local workspace: $err',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
          ),
        ),
        data: (summary) {
          final showBudgetAlert = summary.hasActiveBudget &&
              summary.budgetHealthStatus != BudgetHealthStatus.normal;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pagePadding,
              12,
              AppSpacing.pagePadding,
              28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Greeting Header + Workspace Selector Pill
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hi, $userName 👋',
                            style: AppTypography.headlineMedium.copyWith(
                              fontSize: 21,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                'Good morning!',
                                style: AppTypography.bodySmall.copyWith(
                                  fontSize: 13.5,
                                ),
                              ),
                              if (activeWorkspace != null &&
                                  allWorkspaces.length > 1) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () => _showWorkspaceSwitcher(
                                    activeWorkspace,
                                    allWorkspaces,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.mintTint,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: AppColors.mintBorder,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          activeWorkspace.name,
                                          style:
                                              AppTypography.labelSmall.copyWith(
                                            color: AppColors.forestGreen,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 14,
                                          color: AppColors.forestGreen,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        IconButton(
                          onPressed: () => _showNotificationsSheet(summary),
                          tooltip: 'Notifications',
                          icon: const Icon(
                            Icons.notifications_none_rounded,
                            size: 27,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        if (showBudgetAlert || summary.dueRecurringCount > 0)
                          Positioned(
                            right: 9,
                            top: 9,
                            child: Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: AppColors.expenseRed,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppColors.scaffoldBackground,
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Hero Total Balance Card (Backed by SQLite Account Balances)
                BalanceHeroCard(
                  totalBalancePaisa: summary.totalBalancePaisa,
                  incomePaisa: summary.monthlyIncomePaisa,
                  expensePaisa: summary.monthlyExpensePaisa,
                  isBalanceVisible: _isBalanceVisible,
                  onToggleVisibility: () =>
                      setState(() => _isBalanceVisible = !_isBalanceVisible),
                ),
                const SizedBox(height: 14),

                // Expense Alert Banner (strictly follows actual budget thresholds)
                if (showBudgetAlert) ...[
                  ExpenseAlertBanner(
                    budgetUsedPercent: summary.budgetUsedPercent,
                    onViewDetails: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const BudgetsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Date-Period Selector (Today / This Week / This Month / This Year / Custom)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: DatePeriodPreset.values.map((preset) {
                      final selected = activeDateRange.preset == preset;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(preset.label),
                          selected: selected,
                          selectedColor: AppColors.forestGreen,
                          backgroundColor: AppColors.surfaceWhite,
                          labelStyle: AppTypography.labelSmall.copyWith(
                            color: selected
                                ? AppColors.surfaceWhite
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) {
                            if (preset == DatePeriodPreset.custom) {
                              _pickCustomDateRange();
                            } else {
                              ref
                                  .read(dashboardDateRangeProvider.notifier)
                                  .state = DateRangeFilter.fromPreset(preset);
                            }
                          },
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),

                // Quick Actions Section
                _SectionHeader(
                  title: 'Quick Actions',
                  onSeeAll: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AccountsScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                QuickActionsRow(
                  onAddIncome: () =>
                      _openTransactionForm(TransactionType.income),
                  onAddExpense: () =>
                      _openTransactionForm(TransactionType.expense),
                  onVoiceAi: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const HisabAiScreen(),
                      ),
                    );
                    if (mounted) refreshBusinessModule(ref);
                  },
                  onReports: widget.onNavigateToReports ??
                      () => widget.onPhaseFeatureTap(
                            'Reports',
                            'Switch to Reports tab to view charts.',
                          ),
                ),
                const SizedBox(height: 14),

                // Personal Module Shortcuts Strip
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _ToolShortcutChip(
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'Accounts',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AccountsScreen(),
                          ),
                        ),
                      ),
                      _ToolShortcutChip(
                        icon: Icons.pie_chart_outline_rounded,
                        label: 'Budgets',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const BudgetsScreen(),
                          ),
                        ),
                      ),
                      _ToolShortcutChip(
                        icon: Icons.savings_outlined,
                        label: 'Goals',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const SavingsGoalsScreen(),
                          ),
                        ),
                      ),
                      _ToolShortcutChip(
                        icon: Icons.repeat_rounded,
                        label: summary.dueRecurringCount > 0
                            ? 'Recurring (${summary.dueRecurringCount})'
                            : 'Recurring',
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const RecurringTransactionsScreen(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Recent Transactions Section
                _SectionHeader(
                  title: 'Recent Transactions',
                  onSeeAll: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TransactionHistoryScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (summary.recentTransactions.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWhite,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Text(
                      'No transactions recorded for ${activeDateRange.preset.label.toLowerCase()}.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium,
                    ),
                  )
                else
                  ...summary.recentTransactions.map(
                    (tx) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TransactionTile(
                        transaction: tx,
                        onTap: activeWorkspace == null
                            ? () {}
                            : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => TransactionDetailScreen(
                                      workspaceId: activeWorkspace.id,
                                      transactionId: tx.id,
                                    ),
                                  ),
                                ),
                      ),
                    ),
                  ),

                // Account Balances Overview
                if (summary.accounts.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _SectionHeader(
                    title: 'Account Balances',
                    onSeeAll: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AccountsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 82,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: summary.accounts.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final acct = summary.accounts[idx];
                        return InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TransactionHistoryScreen(
                                initialAccountId: acct.id,
                                initialAccountName: acct.name,
                              ),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: 158,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceWhite,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  acct.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.labelSmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  _isBalanceVisible
                                      ? NprFormatter.format(
                                          acct.currentBalancePaisa,
                                        )
                                      : 'रू •••••',
                                  style: AppTypography.titleSmall.copyWith(
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],

                // Expense Category Breakdown Preview
                if (summary.expenseBreakdown.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _SectionHeader(
                    title: 'Expense Breakdown',
                    onSeeAll: widget.onNavigateToReports ?? () {},
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWhite,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Column(
                      children: summary.expenseBreakdown.take(4).map((cat) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    cat.categoryName,
                                    style: AppTypography.titleSmall,
                                  ),
                                  Text(
                                    '${NprFormatter.format(cat.totalPaisa)} (${cat.percentage}%)',
                                    style: AppTypography.bodySmall.copyWith(
                                      color: AppColors.expenseRed,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value:
                                      (cat.percentage / 100).clamp(0.0, 1.0),
                                  minHeight: 6,
                                  backgroundColor: AppColors.expenseIconBg,
                                  valueColor: const AlwaysStoppedAnimation(
                                    AppColors.expenseRed,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                // Savings Goals Progress Preview
                if (summary.savingsGoals.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _SectionHeader(
                    title: 'Savings Goals',
                    onSeeAll: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SavingsGoalsScreen(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...summary.savingsGoals.take(2).map(
                        (g) => Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceWhite,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.divider),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(g.name, style: AppTypography.titleSmall),
                                  Text(
                                    '${g.progressPercent}%',
                                    style: AppTypography.labelSmall.copyWith(
                                      color: AppColors.forestGreen,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: g.progressPercent / 100,
                                  minHeight: 6,
                                  backgroundColor: AppColors.mintTint,
                                  valueColor: const AlwaysStoppedAnimation(
                                    AppColors.forestGreen,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ToolShortcutChip extends StatelessWidget {
  const _ToolShortcutChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        avatar: Icon(icon, size: 17, color: AppColors.forestGreen),
        label: Text(label),
        backgroundColor: AppColors.surfaceWhite,
        side: const BorderSide(color: AppColors.borderLight),
        labelStyle: AppTypography.labelSmall.copyWith(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        onPressed: onTap,
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.onSeeAll,
  });

  final String title;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: AppTypography.titleMedium),
        InkWell(
          onTap: onSeeAll,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'See All',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.forestGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: AppColors.forestGreen,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _NotificationPreviewItem extends StatelessWidget {
  const _NotificationPreviewItem({
    required this.icon,
    required this.color,
    required this.bgColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final Color bgColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.scaffoldBackground,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 19,
            backgroundColor: bgColor,
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTypography.titleSmall),
                const SizedBox(height: 2),
                Text(subtitle, style: AppTypography.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
