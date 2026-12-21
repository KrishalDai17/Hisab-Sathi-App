import 'package:flutter/material.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../personal_finance/domain/finance_models.dart';
import '../../../personal_finance/presentation/widgets/category_icon_helper.dart';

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
    final isTransfer = transaction.transactionType == TransactionType.transfer;
    final isDraft = transaction.status == FinancialRecordStatus.draft;
    final isReversed = transaction.status == FinancialRecordStatus.reversed;

    final signedPaisa =
        isExpense ? -transaction.amountPaisa : transaction.amountPaisa;
    final amountColor = isTransfer
        ? AppColors.infoBlue
        : (isExpense ? AppColors.expenseRed : AppColors.incomeGreen);

    final iconColor = isTransfer
        ? AppColors.infoBlue
        : CategoryVisualHelper.colorFromHex(
            transaction.categoryColorHex,
            fallback: isExpense ? AppColors.expenseRed : AppColors.incomeGreen,
          );
    final iconData = isTransfer
        ? Icons.swap_horiz_rounded
        : CategoryVisualHelper.iconFor(transaction.categoryIconName);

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
                    color: CategoryVisualHelper.softBackgroundFor(iconColor),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    iconData,
                    color: iconColor,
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
                        _formatSubtitle(
                          transaction,
                          isDraft: isDraft,
                          isReversed: isReversed,
                          isTransfer: isTransfer,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodySmall.copyWith(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  isTransfer
                      ? NprFormatter.format(transaction.amountPaisa)
                      : NprFormatter.format(signedPaisa, showSign: true),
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

  static String _formatSubtitle(
    TransactionEntity tx, {
    required bool isDraft,
    required bool isReversed,
    required bool isTransfer,
  }) {
    final local = tx.transactionDate.toLocal();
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

    if (isTransfer &&
        tx.accountName != null &&
        tx.destinationAccountName != null) {
      return '$base • ${tx.accountName} → ${tx.destinationAccountName}';
    }
    if (isReversed) return '$base • Reversed';
    if (isDraft) return '$base • Draft';
    return base;
  }
}
