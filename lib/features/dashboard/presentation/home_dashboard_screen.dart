import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../data/sample_dashboard_data.dart';
import '../domain/sample_transaction.dart';
import 'widgets/balance_hero_card.dart';
import 'widgets/expense_alert_banner.dart';
import 'widgets/quick_actions_row.dart';
import 'widgets/transaction_tile.dart';

/// Main Personal Finance Dashboard faithfully matching the supplied UI reference.
class HomeDashboardScreen extends StatefulWidget {
  const HomeDashboardScreen({
    super.key,
    required this.onPhaseFeatureTap,
  });

  final void Function(String title, String description) onPhaseFeatureTap;

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  bool _isBalanceVisible = true;
  final _summary = SampleDashboardData.personalSummary;

  void _showNotificationsSheet() {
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
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Notifications', style: AppTypography.headlineMedium),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.expenseIconBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_summary.unreadNotifications} New',
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.expenseRed,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _NotificationPreviewItem(
              icon: Icons.warning_amber_rounded,
              color: AppColors.expenseRed,
              bgColor: AppColors.expenseIconBg,
              title: 'Monthly Budget at ${_summary.budgetUsedPercent}%',
              subtitle:
                  'Expenses reached ${NprFormatter.format(_summary.monthlyExpensePaisa)} this month.',
            ),
            const SizedBox(height: 10),
            const _NotificationPreviewItem(
              icon: Icons.bolt_rounded,
              color: AppColors.forestGreen,
              bgColor: AppColors.incomeIconBg,
              title: 'NEA Electricity Bill Paid',
              subtitle: 'Recorded रू 2,300 under Utilities (Sample Data).',
            ),
          ],
        ),
      ),
    );
  }

  void _showBudgetDetailsSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Monthly Budget Overview', style: AppTypography.headlineMedium),
            const SizedBox(height: 6),
            Text(
              "You've used ${_summary.budgetUsedPercent}% of your NPR 45,000 personal budget.",
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: _summary.budgetUsedPercent / 100,
                minHeight: 10,
                backgroundColor: AppColors.alertBackground,
                valueColor: const AlwaysStoppedAnimation(AppColors.expenseRed),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Spent: ${NprFormatter.format(_summary.monthlyExpensePaisa)}',
                  style: AppTypography.titleSmall,
                ),
                Text(
                  'Remaining: ${NprFormatter.format(4500000 - _summary.monthlyExpensePaisa)}',
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.incomeGreen,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showTransactionPreview(SampleTransaction tx) {
    final isExpense = tx.type == SampleTransactionType.expense;
    final signed = isExpense ? -tx.amountPaisa : tx.amountPaisa;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: tx.iconBackground,
                  child: Icon(tx.icon, color: tx.iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tx.title, style: AppTypography.titleMedium),
                      Text(tx.timestampLabel, style: AppTypography.bodySmall),
                    ],
                  ),
                ),
                Text(
                  NprFormatter.format(signed, showSign: true),
                  style: AppTypography.titleMedium.copyWith(
                    color: isExpense
                        ? AppColors.expenseRed
                        : AppColors.incomeGreen,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.scaffoldBackground,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Category: ${tx.category}', style: AppTypography.bodySmall),
                  Text('Workspace: Personal', style: AppTypography.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          12,
          AppSpacing.pagePadding,
          28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Greeting Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hi, ${_summary.userName} 👋',
                      style: AppTypography.headlineMedium.copyWith(
                        fontSize: 21,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _summary.greeting,
                      style: AppTypography.bodySmall.copyWith(fontSize: 13.5),
                    ),
                  ],
                ),
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IconButton(
                      onPressed: _showNotificationsSheet,
                      tooltip: 'Notifications',
                      icon: const Icon(
                        Icons.notifications_none_rounded,
                        size: 27,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (_summary.unreadNotifications > 0)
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
            const SizedBox(height: 16),

            // Hero Total Balance Card
            BalanceHeroCard(
              totalBalancePaisa: _summary.totalBalancePaisa,
              incomePaisa: _summary.monthlyIncomePaisa,
              expensePaisa: _summary.monthlyExpensePaisa,
              isBalanceVisible: _isBalanceVisible,
              onToggleVisibility: () =>
                  setState(() => _isBalanceVisible = !_isBalanceVisible),
            ),
            const SizedBox(height: 16),

            // Expense Alert Banner
            ExpenseAlertBanner(
              budgetUsedPercent: _summary.budgetUsedPercent,
              onViewDetails: _showBudgetDetailsSheet,
            ),
            const SizedBox(height: 20),

            // Quick Actions Section
            _SectionHeader(
              title: 'Quick Actions',
              onSeeAll: () => widget.onPhaseFeatureTap(
                'Quick Actions',
                'Full Personal & Business quick action shortcuts arrive in Phase 3 & Phase 4.',
              ),
            ),
            const SizedBox(height: 14),
            QuickActionsRow(
              onAddIncome: () => widget.onPhaseFeatureTap(
                'Add Income',
                'Personal income entry and offline SQLite persistence will be wired in Phase 3.',
              ),
              onAddExpense: () => widget.onPhaseFeatureTap(
                'Add Expense',
                'Expense entry with categories, receipts, and budget alerts arrives in Phase 3.',
              ),
              onVoiceAi: () => widget.onPhaseFeatureTap(
                'Hisab Sathi AI',
                'Nepali & English voice capture with confirmation preview arrives in Phase 5.',
              ),
              onReports: () => widget.onPhaseFeatureTap(
                'Reports & Analytics',
                'Personal & Business charts and CSV/PDF export arrive in Phase 3 & Phase 4.',
              ),
            ),
            const SizedBox(height: 22),

            // Recent Transactions Section
            _SectionHeader(
              title: 'Recent Transactions',
              onSeeAll: () => widget.onPhaseFeatureTap(
                'Transaction History',
                'Full searchable transaction history with filters and reversals arrives in Phase 3.',
              ),
            ),
            const SizedBox(height: 12),
            ..._summary.recentTransactions.map(
              (tx) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TransactionTile(
                  transaction: tx,
                  onTap: () => _showTransactionPreview(tx),
                ),
              ),
            ),
          ],
        ),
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
