import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../domain/finance_models.dart';
import '../widgets/category_icon_helper.dart';

/// Budget management with period switcher (current + previous months),
/// overall & category-specific budgets, and Normal / Warning / Danger states.
class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  late int _year;
  late int _month;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_year, _month + delta, 1);
    setState(() {
      _year = next.year;
      _month = next.month;
    });
  }

  Future<void> _showBudgetForm({
    required String workspaceId,
    BudgetEntity? existing,
  }) async {
    final categories =
        await ref.read(categoryRepositoryProvider).listCategories(workspaceId);
    if (!mounted) return;
    final expenseCats =
        categories.where((c) => c.categoryType == 'expense').toList();

    final nameController = TextEditingController(
      text: existing?.name ?? 'Monthly Budget',
    );
    final limitController = TextEditingController(
      text: existing != null
          ? CategoryVisualHelper.formatPaisaInput(existing.limitPaisa)
          : '',
    );
    final warnController = TextEditingController(
      text: '${existing?.warningThresholdPercent ?? 80}',
    );
    final dangerController = TextEditingController(
      text: '${existing?.dangerThresholdPercent ?? 100}',
    );
    String? selectedCategoryId = existing?.categoryId;
    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + bottomInset),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing == null ? 'Create Budget' : 'Edit Budget',
                      style: AppTypography.headlineMedium,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: nameController,
                      decoration: const InputDecoration(labelText: 'Budget Name'),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Budget name is required'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    if (existing == null) ...[
                      DropdownButtonFormField<String?>(
                        initialValue: selectedCategoryId,
                        decoration: const InputDecoration(
                          labelText: 'Scope (Overall or Category)',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: null,
                            child: Text('Overall Monthly Spending'),
                          ),
                          ...expenseCats.map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text('Category: ${c.name}'),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            setSheetState(() => selectedCategoryId = v),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: limitController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Limit Amount (NPR)',
                        prefixText: 'रू ',
                      ),
                      validator: (v) {
                        final p =
                            CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                        if (p == null || p <= 0) {
                          return 'Enter a valid limit > 0';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: warnController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Warning (%)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: dangerController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Danger (%)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    HisabPrimaryButton(
                      label: existing == null ? 'Save Budget' : 'Update Budget',
                      onPressed: () async {
                        if (!(formKey.currentState?.validate() ?? false)) return;
                        final limitPaisa =
                            CategoryVisualHelper.parseRupeesToPaisa(
                          limitController.text,
                        )!;
                        final warnPct =
                            int.tryParse(warnController.text.trim()) ?? 80;
                        final dangerPct =
                            int.tryParse(dangerController.text.trim()) ?? 100;
                        final repo = ref.read(budgetRepositoryProvider);

                        if (existing == null) {
                          await repo.createBudget(
                            workspaceId: workspaceId,
                            categoryId: selectedCategoryId,
                            name: nameController.text.trim(),
                            limitPaisa: limitPaisa,
                            year: _year,
                            month: _month,
                            warningThresholdPercent: warnPct,
                            dangerThresholdPercent: dangerPct,
                          );
                        } else {
                          await repo.updateBudget(
                            workspaceId: workspaceId,
                            budgetId: existing.id,
                            name: nameController.text.trim(),
                            limitPaisa: limitPaisa,
                            warningThresholdPercent: warnPct,
                            dangerThresholdPercent: dangerPct,
                          );
                        }
                        ref.read(dashboardRefreshTickProvider.notifier).state++;
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    ref.watch(dashboardRefreshTickProvider);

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

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: workspaceAsync.valueOrNull == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.forestGreen,
              foregroundColor: AppColors.surfaceWhite,
              onPressed: () => _showBudgetForm(
                workspaceId: workspaceAsync.valueOrNull!.id,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Budget'),
            ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final budgetsFuture =
              ref.watch(budgetRepositoryProvider).listBudgetsForPeriod(
                    workspaceId: workspace.id,
                    year: _year,
                    month: _month,
                  );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pagePadding,
                  vertical: 8,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () => _shiftMonth(-1),
                      ),
                      Text(
                        '${months[_month - 1]} $_year',
                        style: AppTypography.titleMedium,
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: () => _shiftMonth(1),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<BudgetEntity>>(
                  future: budgetsFuture,
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final budgets = snap.data!;
                    if (budgets.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No budgets set for ${months[_month - 1]} $_year.\nTap "New Budget" to create a spending limit.',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium,
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.pagePadding,
                        8,
                        AppSpacing.pagePadding,
                        88,
                      ),
                      itemCount: budgets.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, i) {
                        final b = budgets[i];
                        final statusColor = switch (b.healthStatus) {
                          BudgetHealthStatus.normal => AppColors.incomeGreen,
                          BudgetHealthStatus.warning => AppColors.warningAmber,
                          BudgetHealthStatus.danger => AppColors.expenseRed,
                        };
                        final statusLabel = switch (b.healthStatus) {
                          BudgetHealthStatus.normal => 'Normal',
                          BudgetHealthStatus.warning => 'Warning',
                          BudgetHealthStatus.danger => 'Exceeded',
                        };

                        return Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceWhite,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusMd),
                            border: Border.all(
                              color: b.healthStatus == BudgetHealthStatus.danger
                                  ? AppColors.alertBorder
                                  : AppColors.divider,
                            ),
                            boxShadow: AppSpacing.cardShadow,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          b.name,
                                          style: AppTypography.titleSmall,
                                        ),
                                        Text(
                                          b.categoryName ?? 'Overall Monthly',
                                          style: AppTypography.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          statusColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Text(
                                      '$statusLabel (${b.utilizationPercent}%)',
                                      style: AppTypography.labelSmall.copyWith(
                                        color: statusColor,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    onSelected: (val) async {
                                      if (val == 'edit') {
                                        await _showBudgetForm(
                                          workspaceId: workspace.id,
                                          existing: b,
                                        );
                                      } else if (val == 'delete') {
                                        await ref
                                            .read(budgetRepositoryProvider)
                                            .deleteBudget(
                                              workspaceId: workspace.id,
                                              budgetId: b.id,
                                            );
                                        ref
                                            .read(
                                              dashboardRefreshTickProvider
                                                  .notifier,
                                            )
                                            .state++;
                                        if (mounted) setState(() {});
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Edit'),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Delete'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(
                                  value: (b.utilizationPercent / 100)
                                      .clamp(0.0, 1.0),
                                  minHeight: 8,
                                  backgroundColor: AppColors.surfaceSubtle,
                                  valueColor:
                                      AlwaysStoppedAnimation(statusColor),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Spent: ${NprFormatter.format(b.spentPaisa)}',
                                    style: AppTypography.bodySmall,
                                  ),
                                  Text(
                                    'Remaining: ${NprFormatter.format(b.remainingPaisa)} / ${NprFormatter.format(b.limitPaisa)}',
                                    style: AppTypography.bodySmall.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
