import 'package:flutter/material.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../personal_finance/domain/finance_models.dart';

/// White rounded transaction card matching the reference list item styling.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.transaction,
    required this.onTap,
  });

  final TransactionEntity transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.transactionType == TransactionType.expense;
    final isReversed = transaction.status == FinancialRecordStatus.reversed;
    final signedPaisa =
        isExpense ? -transaction.amountPaisa : transaction.amountPaisa;
    final amountColor =
        isExpense ? AppColors.expenseRed : AppColors.incomeGreen;

    final visual = _resolveCategoryVisual(
      iconName: transaction.categoryIconName,
      isExpense: isExpense,
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.divider),
        boxShadow: AppSpacing.cardShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: visual.bg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    visual.icon,
                    color: visual.color,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        transaction.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.titleSmall.copyWith(
                          fontSize: 14.5,
                          decoration: isReversed
                              ? TextDecoration.lineThrough
                              : TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatTimestamp(transaction.transactionDate, isReversed),
                        style: AppTypography.bodySmall.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  NprFormatter.format(signedPaisa, showSign: true),
                  style: AppTypography.amountMedium.copyWith(
                    color: isReversed ? AppColors.textMuted : amountColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatTimestamp(DateTime utcDate, bool isReversed) {
    final local = utcDate.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateOnly = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(dateOnly).inDays;

    final String base;
    if (diffDays == 0) {
      final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final minute = local.minute.toString().padLeft(2, '0');
      final amPm = local.hour >= 12 ? 'PM' : 'AM';
      base = 'Today • $hour12:$minute $amPm';
    } else if (diffDays == 1) {
      base = 'Yesterday';
    } else {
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
      base = '${months[local.month - 1]} ${local.day}, ${local.year}';
    }
    return isReversed ? '$base • Reversed' : base;
  }

  static ({IconData icon, Color color, Color bg}) _resolveCategoryVisual({
    String? iconName,
    required bool isExpense,
  }) {
    return switch (iconName) {
      'shopping_cart' => (
          icon: Icons.shopping_cart_outlined,
          color: AppColors.forestGreen,
          bg: AppColors.incomeIconBg,
        ),
      'wallet' => (
          icon: Icons.account_balance_wallet_outlined,
          color: AppColors.incomeGreen,
          bg: AppColors.incomeIconBg,
        ),
      'bolt' => (
          icon: Icons.bolt_rounded,
          color: AppColors.expenseRed,
          bg: AppColors.expenseIconBg,
        ),
      'shopping_bag' => (
          icon: Icons.shopping_bag_outlined,
          color: AppColors.infoBlue,
          bg: AppColors.infoBg,
        ),
      'laptop' => (
          icon: Icons.laptop_mac_rounded,
          color: AppColors.warningAmber,
          bg: AppColors.warningBg,
        ),
      'storefront' => (
          icon: Icons.storefront_rounded,
          color: AppColors.incomeGreen,
          bg: AppColors.incomeIconBg,
        ),
      'home' => (
          icon: Icons.home_outlined,
          color: AppColors.expenseRed,
          bg: AppColors.expenseIconBg,
        ),
      _ => isExpense
          ? (
              icon: Icons.receipt_long_outlined,
              color: AppColors.expenseRed,
              bg: AppColors.expenseIconBg,
            )
          : (
              icon: Icons.trending_up_rounded,
              color: AppColors.incomeGreen,
              bg: AppColors.incomeIconBg,
            ),
    };
  }
}
