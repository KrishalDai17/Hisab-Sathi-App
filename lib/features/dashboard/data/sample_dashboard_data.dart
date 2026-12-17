import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../domain/sample_transaction.dart';

/// Realistic Nepal-focused sample data for Phase 1 visual verification.
abstract final class SampleDashboardData {
  static const SampleDashboardSummary personalSummary = SampleDashboardSummary(
    userName: 'Ram Kumar',
    greeting: 'Good morning!',
    totalBalancePaisa: 12545000, // रू 1,25,450
    monthlyIncomePaisa: 8500000, // रू 85,000
    monthlyExpensePaisa: 3250000, // रू 32,500
    budgetUsedPercent: 72,
    unreadNotifications: 2,
    recentTransactions: [
      SampleTransaction(
        id: 'tx-1',
        title: 'Grocery Shopping',
        timestampLabel: 'Today • 10:30 AM',
        amountPaisa: 120000, // रू 1,200
        type: SampleTransactionType.expense,
        category: 'Groceries',
        icon: Icons.shopping_cart_outlined,
        iconBackground: AppColors.incomeIconBg,
        iconColor: AppColors.forestGreen,
      ),
      SampleTransaction(
        id: 'tx-2',
        title: 'Salary',
        timestampLabel: 'Yesterday',
        amountPaisa: 3500000, // रू 35,000
        type: SampleTransactionType.income,
        category: 'Salary',
        icon: Icons.account_balance_wallet_outlined,
        iconBackground: AppColors.incomeIconBg,
        iconColor: AppColors.incomeGreen,
      ),
      SampleTransaction(
        id: 'tx-3',
        title: 'Electricity Bill (NEA)',
        timestampLabel: 'Mon, Apr 28',
        amountPaisa: 230000, // रू 2,300
        type: SampleTransactionType.expense,
        category: 'Utilities',
        icon: Icons.bolt_rounded,
        iconBackground: AppColors.expenseIconBg,
        iconColor: AppColors.expenseRed,
      ),
      SampleTransaction(
        id: 'tx-4',
        title: 'Online Purchase',
        timestampLabel: 'Sat, Apr 26',
        amountPaisa: 450000, // रू 4,500
        type: SampleTransactionType.expense,
        category: 'Shopping',
        icon: Icons.shopping_bag_outlined,
        iconBackground: AppColors.infoBg,
        iconColor: AppColors.infoBlue,
      ),
      SampleTransaction(
        id: 'tx-5',
        title: 'Freelance Work',
        timestampLabel: 'Fri, Apr 25',
        amountPaisa: 800000, // रू 8,000
        type: SampleTransactionType.income,
        category: 'Freelance',
        icon: Icons.laptop_mac_rounded,
        iconBackground: AppColors.warningBg,
        iconColor: AppColors.warningAmber,
      ),
    ],
  );
}
