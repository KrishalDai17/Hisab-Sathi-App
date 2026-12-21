import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../../business/presentation/screens/business_reports_and_settings_screen.dart';
import '../../domain/finance_models.dart';

/// Financial Reports screen matching the reference Reports screen:
/// Personal/Business toggle, period filter chips, Donut chart (Income/Expense/Savings),
/// Monthly/Period Summary bar chart, Category-wise expenses, Income sources,
/// Account balances, and Budget performance.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  bool _isPersonalTab = true;

  Future<void> _selectCustomRange() async {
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
      ref.read(reportDateRangeProvider.notifier).state =
          DateRangeFilter.fromPreset(
        DatePeriodPreset.custom,
        customStart: picked.start,
        customEnd: picked.end,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentRange = ref.watch(reportDateRangeProvider);
    final reportAsync = ref.watch(personalReportProvider);

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          14,
          AppSpacing.pagePadding,
          28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Reports', style: AppTypography.headlineLarge),
            const SizedBox(height: 14),
            HisabSegmentedToggle(
              leftLabel: 'Personal',
              rightLabel: 'Business',
              isLeftSelected: _isPersonalTab,
              onChanged: (personal) =>
                  setState(() => _isPersonalTab = personal),
            ),
            const SizedBox(height: 14),
            if (!_isPersonalTab)
              ref.watch(businessReportsProvider).when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (e, _) => Text('Error loading business reports: $e'),
                    data: (b) => Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                        border: Border.all(color: AppColors.divider),
                        boxShadow: AppSpacing.cardShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Business Financial Overview',
                            style: AppTypography.headlineMedium,
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Net Sales (Accrual)'),
                              Text(
                                NprFormatter.format(
                                  b.profitAndLoss.netSalesPaisa,
                                ),
                                style: AppTypography.amountMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Net Accounting Profit'),
                              Text(
                                NprFormatter.format(
                                  b.profitAndLoss.netProfitPaisa,
                                ),
                                style: AppTypography.amountMedium.copyWith(
                                  color: b.profitAndLoss.netProfitPaisa >= 0
                                      ? AppColors.incomeGreen
                                      : AppColors.expenseRed,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Cash Flow (In - Out)'),
                              Text(
                                NprFormatter.format(
                                  b.totalCashInPaisa - b.totalCashOutPaisa,
                                ),
                                style: AppTypography.amountMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const BusinessReportsScreen(),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.analytics_outlined),
                              label: const Text(
                                'Open All 12 Business Reports & Trial Balance',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
            else ...[
              // Date Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: DatePeriodPreset.values.map((preset) {
                    final selected = currentRange.preset == preset;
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
                            _selectCustomRange();
                          } else {
                            ref.read(reportDateRangeProvider.notifier).state =
                                DateRangeFilter.fromPreset(preset);
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 16),

              reportAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Text('Unable to load report: $e'),
                data: (report) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Donut Chart Card matching Reference
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusLg),
                        border: Border.all(color: AppColors.divider),
                        boxShadow: AppSpacing.cardShadow,
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 190,
                            width: 190,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  size: const Size(190, 190),
                                  painter: _DonutChartPainter(
                                    incomePaisa: report.totalIncomePaisa,
                                    expensePaisa: report.totalExpensePaisa,
                                    savingsPaisa: report.netSavingsPaisa > 0
                                        ? report.netSavingsPaisa
                                        : 0,
                                  ),
                                ),
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      NprFormatter.format(
                                        report.totalIncomePaisa,
                                      ),
                                      style: AppTypography.titleMedium.copyWith(
                                        fontSize: 18,
                                      ),
                                    ),
                                    Text(
                                      'Income',
                                      style: AppTypography.bodySmall,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: const [
                              _LegendDot(
                                color: AppColors.forestGreen,
                                label: 'Income',
                              ),
                              SizedBox(width: 16),
                              _LegendDot(
                                color: AppColors.expenseRed,
                                label: 'Expense',
                              ),
                              SizedBox(width: 16),
                              _LegendDot(
                                color: AppColors.warningAmber,
                                label: 'Savings',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Period Summary Card with Trend Bars
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceWhite,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(color: AppColors.divider),
                        boxShadow: AppSpacing.cardShadow,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${report.dateRange.preset.label} Summary',
                                  style: AppTypography.titleMedium,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  '↑ Income: ${NprFormatter.format(report.totalIncomePaisa)}',
                                  style: AppTypography.titleSmall.copyWith(
                                    color: AppColors.incomeGreen,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '↓ Expense: ${NprFormatter.format(report.totalExpensePaisa)}',
                                  style: AppTypography.titleSmall.copyWith(
                                    color: AppColors.expenseRed,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Net: ${NprFormatter.format(report.netSavingsPaisa)}',
                                  style: AppTypography.bodySmall.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 110,
                            height: 76,
                            child: CustomPaint(
                              painter: _TrendBarPainter(
                                points: report.trendPoints,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Category-wise Expenses
                    Text(
                      'Category-wise Expenses',
                      style: AppTypography.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    if (report.expenseByCategory.isEmpty)
                      Text(
                        'No expenses in this period.',
                        style: AppTypography.bodySmall,
                      )
                    else
                      ...report.expenseByCategory.map(
                        (c) => _BreakdownTile(
                          item: c,
                          amountColor: AppColors.expenseRed,
                        ),
                      ),
                    const SizedBox(height: 18),

                    // Income Sources
                    Text('Income Sources', style: AppTypography.titleMedium),
                    const SizedBox(height: 10),
                    if (report.incomeByCategory.isEmpty)
                      Text(
                        'No income recorded in this period.',
                        style: AppTypography.bodySmall,
                      )
                    else
                      ...report.incomeByCategory.map(
                        (c) => _BreakdownTile(
                          item: c,
                          amountColor: AppColors.incomeGreen,
                        ),
                      ),
                    const SizedBox(height: 18),

                    // Account Balances
                    Text('Account Balances', style: AppTypography.titleMedium),
                    const SizedBox(height: 10),
                    ...report.accounts.map(
                      (a) => Card(
                        color: AppColors.surfaceWhite,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: AppColors.divider),
                        ),
                        child: ListTile(
                          title: Text(a.name, style: AppTypography.titleSmall),
                          subtitle: Text(
                            a.accountKind.toUpperCase(),
                            style: AppTypography.labelSmall,
                          ),
                          trailing: Text(
                            NprFormatter.format(a.currentBalancePaisa),
                            style: AppTypography.amountMedium,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BreakdownTile extends StatelessWidget {
  const _BreakdownTile({
    required this.item,
    required this.amountColor,
  });

  final CategoryBreakdownItem item;
  final Color amountColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(item.categoryName, style: AppTypography.titleSmall),
              Text(
                '${NprFormatter.format(item.totalPaisa)} (${item.percentage}%)',
                style: AppTypography.amountMedium.copyWith(color: amountColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (item.percentage / 100).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation(amountColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: AppTypography.bodySmall),
      ],
    );
  }
}

class _DonutChartPainter extends CustomPainter {
  const _DonutChartPainter({
    required this.incomePaisa,
    required this.expensePaisa,
    required this.savingsPaisa,
  });

  final int incomePaisa;
  final int expensePaisa;
  final int savingsPaisa;

  @override
  void paint(Canvas canvas, Size size) {
    final total = incomePaisa + expensePaisa + savingsPaisa;
    final stroke = 28.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );

    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        math.pi * 2,
        false,
        Paint()
          ..color = AppColors.surfaceSubtle
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
      return;
    }

    var start = -math.pi / 2;
    void drawSlice(int value, Color color) {
      if (value <= 0) return;
      final sweep = (value / total) * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
      start += sweep;
    }

    drawSlice(incomePaisa, AppColors.forestGreen);
    drawSlice(expensePaisa, AppColors.expenseRed);
    drawSlice(savingsPaisa, AppColors.warningAmber);
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) =>
      oldDelegate.incomePaisa != incomePaisa ||
      oldDelegate.expensePaisa != expensePaisa ||
      oldDelegate.savingsPaisa != savingsPaisa;
}

class _TrendBarPainter extends CustomPainter {
  const _TrendBarPainter({required this.points});

  final List<PeriodTrendPoint> points;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = points.isEmpty
        ? [1, 2, 3, 2, 4, 5]
        : points
            .take(8)
            .map((p) => math.max(p.incomePaisa, p.expensePaisa))
            .toList();
    final maxVal = bars.fold<int>(1, (m, v) => v > m ? v : m);
    final barW = size.width / (bars.length * 1.6);
    final gap = barW * 0.6;

    for (var i = 0; i < bars.length; i++) {
      final h = math.max(8.0, (bars[i] / maxVal) * size.height);
      final left = i * (barW + gap);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, size.height - h, barW, h),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..color = points.isEmpty
              ? AppColors.mintBorder
              : AppColors.leafGreen.withValues(alpha: 0.85),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendBarPainter oldDelegate) =>
      oldDelegate.points != points;
}
