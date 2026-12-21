import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../../accounting/domain/journal_models.dart';
import '../../domain/finance_models.dart';
import '../widgets/category_icon_helper.dart';

/// Savings goals management: tracking targets with contribution, withdrawal/adjustment,
/// active vs completed filtering, and audit trail without double-counting cash.
class SavingsGoalsScreen extends ConsumerStatefulWidget {
  const SavingsGoalsScreen({super.key});

  @override
  ConsumerState<SavingsGoalsScreen> createState() => _SavingsGoalsScreenState();
}

class _SavingsGoalsScreenState extends ConsumerState<SavingsGoalsScreen> {
  bool _showCompleted = false;

  Future<void> _showCreateGoalSheet(String workspaceId) async {
    final nameController = TextEditingController();
    final targetController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Create Savings Goal', style: AppTypography.headlineMedium),
              const SizedBox(height: 12),
              TextFormField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Goal Title',
                  hintText: 'e.g. Emergency Fund or Dashain Trip',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Goal title is required'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: targetController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Target Amount (NPR)',
                  prefixText: 'रू ',
                ),
                validator: (v) {
                  final p = CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                  if (p == null || p <= 0) return 'Enter a target > 0';
                  return null;
                },
              ),
              const SizedBox(height: 18),
              HisabPrimaryButton(
                label: 'Save Goal',
                onPressed: () async {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  final targetPaisa = CategoryVisualHelper.parseRupeesToPaisa(
                    targetController.text,
                  )!;
                  await ref.read(savingsGoalRepositoryProvider).createGoal(
                        workspaceId: workspaceId,
                        name: nameController.text.trim(),
                        targetAmountPaisa: targetPaisa,
                      );
                  ref.read(dashboardRefreshTickProvider.notifier).state++;
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showMutationSheet({
    required String workspaceId,
    required SavingsGoalEntity goal,
    required bool isWithdraw,
  }) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController(
      text: isWithdraw ? 'Goal adjustment' : 'Monthly savings contribution',
    );
    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          24 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isWithdraw
                    ? 'Withdraw / Adjust (${goal.name})'
                    : 'Contribute to ${goal.name}',
                style: AppTypography.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Updates tracking progress with audit history without double-counting cash account balances.',
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: amountController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount (NPR)',
                  prefixText: 'रू ',
                ),
                validator: (v) {
                  final p = CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                  if (p == null || p <= 0) return 'Enter a valid amount > 0';
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: reasonController,
                decoration: const InputDecoration(labelText: 'Note / Reason'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Note or reason is required'
                    : null,
              ),
              const SizedBox(height: 18),
              HisabPrimaryButton(
                label: isWithdraw ? 'Record Withdrawal' : 'Add Contribution',
                backgroundColor:
                    isWithdraw ? AppColors.expenseRed : AppColors.forestGreen,
                onPressed: () async {
                  if (!(formKey.currentState?.validate() ?? false)) return;
                  final paisa = CategoryVisualHelper.parseRupeesToPaisa(
                    amountController.text,
                  )!;
                  try {
                    final repo = ref.read(savingsGoalRepositoryProvider);
                    if (isWithdraw) {
                      await repo.recordWithdrawalOrAdjustment(
                        workspaceId: workspaceId,
                        goalId: goal.id,
                        deltaPaisa: -paisa,
                        reason: reasonController.text.trim(),
                      );
                    } else {
                      await repo.addContribution(
                        workspaceId: workspaceId,
                        goalId: goal.id,
                        amountPaisa: paisa,
                        note: reasonController.text.trim(),
                      );
                    }
                    ref.read(dashboardRefreshTickProvider.notifier).state++;
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  } catch (e) {
                    if (!ctx.mounted) return;
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(e.toString())),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAuditHistory(String workspaceId, SavingsGoalEntity goal) async {
    final logs = await ref
        .read(savingsGoalRepositoryProvider)
        .listGoalAuditHistory(workspaceId: workspaceId, goalId: goal.id);
    if (!mounted) return;

    await showModalBottomSheet<void>(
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
            Text('${goal.name} Audit History',
                style: AppTypography.headlineMedium),
            const SizedBox(height: 12),
            if (logs.isEmpty)
              Text('No entries recorded.', style: AppTypography.bodySmall)
            else
              ...logs.take(8).map(
                    (AuditLogEntity log) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '• ${log.action.toUpperCase()} (${log.createdAt.toLocal().toString().substring(0, 16)})\n  ${log.newSummary}',
                        style: AppTypography.bodySmall,
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceAsync = ref.watch(activeWorkspaceProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(title: const Text('Savings Goals')),
      floatingActionButton: workspaceAsync.valueOrNull == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.forestGreen,
              foregroundColor: AppColors.surfaceWhite,
              onPressed: () =>
                  _showCreateGoalSheet(workspaceAsync.valueOrNull!.id),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Goal'),
            ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final goalsStream =
              ref.watch(workspaceGoalsStreamProvider(workspace.id));
          return goalsStream.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (goals) {
              final filtered = goals
                  .where((g) => _showCompleted ? g.isCompleted : !g.isCompleted)
                  .toList();

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.pagePadding,
                      vertical: 8,
                    ),
                    child: HisabSegmentedToggle(
                      leftLabel: 'Active',
                      rightLabel: 'Completed',
                      isLeftSelected: !_showCompleted,
                      onChanged: (active) =>
                          setState(() => _showCompleted = !active),
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _showCompleted
                                    ? 'No completed savings goals yet.'
                                    : 'No active savings goals yet.\nTap "New Goal" to start tracking.',
                                textAlign: TextAlign.center,
                                style: AppTypography.bodyMedium,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.pagePadding,
                              8,
                              AppSpacing.pagePadding,
                              88,
                            ),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (_, idx) {
                              final g = filtered[idx];
                              return Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceWhite,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusMd,
                                  ),
                                  border: Border.all(color: AppColors.divider),
                                  boxShadow: AppSpacing.cardShadow,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            g.name,
                                            style: AppTypography.titleMedium,
                                          ),
                                        ),
                                        Text(
                                          '${g.progressPercent}%',
                                          style: AppTypography.titleSmall
                                              .copyWith(
                                            color: AppColors.forestGreen,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: LinearProgressIndicator(
                                        value: g.progressPercent / 100,
                                        minHeight: 8,
                                        backgroundColor: AppColors.mintTint,
                                        valueColor:
                                            const AlwaysStoppedAnimation(
                                          AppColors.forestGreen,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Saved ${NprFormatter.format(g.savedAmountPaisa)} of ${NprFormatter.format(g.targetAmountPaisa)}',
                                      style: AppTypography.bodySmall,
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        OutlinedButton(
                                          onPressed: () => _showMutationSheet(
                                            workspaceId: workspace.id,
                                            goal: g,
                                            isWithdraw: false,
                                          ),
                                          child: const Text('+ Contribute'),
                                        ),
                                        OutlinedButton(
                                          onPressed: () => _showMutationSheet(
                                            workspaceId: workspace.id,
                                            goal: g,
                                            isWithdraw: true,
                                          ),
                                          child: const Text('- Withdraw'),
                                        ),
                                        TextButton(
                                          onPressed: () => _showAuditHistory(
                                            workspace.id,
                                            g,
                                          ),
                                          child: const Text('History'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
