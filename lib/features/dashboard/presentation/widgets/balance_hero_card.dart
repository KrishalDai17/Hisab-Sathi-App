import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';

/// Deep emerald hero card displaying Total Balance, visibility toggle,
/// decorative rising trend graphic, and Income / Expenses summary columns.
class BalanceHeroCard extends StatelessWidget {
  const BalanceHeroCard({
    super.key,
    required this.totalBalancePaisa,
    required this.incomePaisa,
    required this.expensePaisa,
    required this.isBalanceVisible,
    required this.onToggleVisibility,
  });

  final int totalBalancePaisa;
  final int incomePaisa;
  final int expensePaisa;
  final bool isBalanceVisible;
  final VoidCallback onToggleVisibility;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.forestGreenLight,
            AppColors.forestGreen,
            AppColors.forestGreenDark,
          ],
        ),
        boxShadow: AppSpacing.heroShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Decorative rising line-chart watermark matching the reference
          Positioned(
            right: 0,
            top: 12,
            bottom: 44,
            width: 170,
            child: CustomPaint(painter: _HeroWatermarkPainter()),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.heroPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total Balance',
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.mintText,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    InkWell(
                      onTap: onToggleVisibility,
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          isBalanceVisible
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: AppColors.mintText,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isBalanceVisible
                      ? NprFormatter.format(totalBalancePaisa)
                      : 'रू ••••••',
                  style: AppTypography.displayLarge.copyWith(
                    color: AppColors.surfaceWhite,
                    fontSize: 31,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryStat(
                        icon: Icons.arrow_upward_rounded,
                        iconColor: AppColors.incomeArrowBright,
                        label: 'Income',
                        amountText: isBalanceVisible
                            ? NprFormatter.format(incomePaisa)
                            : 'रू •••••',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _SummaryStat(
                        icon: Icons.arrow_downward_rounded,
                        iconColor: AppColors.expenseArrowBright,
                        label: 'Expenses',
                        amountText: isBalanceVisible
                            ? NprFormatter.format(expensePaisa)
                            : 'रू •••••',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.amountText,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String amountText;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.surfaceWhite.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 17),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppTypography.labelSmall.copyWith(
                color: AppColors.mintText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              amountText,
              style: AppTypography.titleMedium.copyWith(
                color: AppColors.surfaceWhite,
                fontSize: 15.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HeroWatermarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final linePath = Path()
      ..moveTo(0, h * 0.78)
      ..lineTo(w * 0.25, h * 0.62)
      ..lineTo(w * 0.48, h * 0.68)
      ..lineTo(w * 0.72, h * 0.35)
      ..lineTo(w * 0.94, h * 0.18);

    final areaPath = Path.from(linePath)
      ..lineTo(w * 0.94, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.surfaceWhite.withValues(alpha: 0.14),
            AppColors.surfaceWhite.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = AppColors.surfaceWhite.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      Offset(w * 0.94, h * 0.18),
      3.5,
      Paint()..color = AppColors.surfaceWhite.withValues(alpha: 0.45),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
