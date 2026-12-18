import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_typography.dart';

/// Four circular Quick Action shortcuts matching the reference dashboard:
/// Add Income (+), Add Expense (-), Voice AI (mic), and Reports (bar chart).
class QuickActionsRow extends StatelessWidget {
  const QuickActionsRow({
    super.key,
    required this.onAddIncome,
    required this.onAddExpense,
    required this.onVoiceAi,
    required this.onReports,
  });

  final VoidCallback onAddIncome;
  final VoidCallback onAddExpense;
  final VoidCallback onVoiceAi;
  final VoidCallback onReports;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _QuickActionCircle(
          label: 'Add\nIncome',
          icon: Icons.add_rounded,
          backgroundColor: AppColors.forestGreen,
          iconColor: AppColors.surfaceWhite,
          onTap: onAddIncome,
        ),
        _QuickActionCircle(
          label: 'Add\nExpense',
          icon: Icons.remove_rounded,
          backgroundColor: AppColors.expenseRed,
          iconColor: AppColors.surfaceWhite,
          onTap: onAddExpense,
        ),
        _QuickActionCircle(
          label: 'Voice AI',
          icon: Icons.mic_rounded,
          backgroundColor: AppColors.surfaceWhite,
          iconColor: AppColors.forestGreen,
          hasBorder: true,
          onTap: onVoiceAi,
        ),
        _QuickActionCircle(
          label: 'Reports',
          icon: Icons.bar_chart_rounded,
          backgroundColor: AppColors.surfaceWhite,
          iconColor: AppColors.forestGreen,
          hasBorder: true,
          onTap: onReports,
        ),
      ],
    );
  }
}

class _QuickActionCircle extends StatelessWidget {
  const _QuickActionCircle({
    required this.label,
    required this.icon,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
    this.hasBorder = false,
  });

  final String label;
  final IconData icon;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback onTap;
  final bool hasBorder;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: backgroundColor,
                shape: BoxShape.circle,
                border: hasBorder
                    ? Border.all(color: AppColors.borderLight)
                    : null,
              ),
              child: Icon(icon, color: iconColor, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.labelSmall.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
