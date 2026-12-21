import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../domain/finance_models.dart';
import '../widgets/category_icon_helper.dart';

/// Recurring schedules (Daily, Weekly, Monthly, Yearly) with explicit user
/// confirmation before creating a draft or posting to an account.
class RecurringTransactionsScreen extends ConsumerStatefulWidget {
  const RecurringTransactionsScreen({super.key});

  @override
  ConsumerState<RecurringTransactionsScreen> createState() =>
      _RecurringTransactionsScreenState();
}

class _RecurringTransactionsScreenState
    extends ConsumerState<RecurringTransactionsScreen> {
  Future<void> _showCreateOrEditSheet({
    required String workspaceId,
    RecurringTransactionEntity? existing,
  }) async {
    final accounts =
        await ref.read(accountRepositoryProvider).listAccounts(workspaceId);
    final categories =
        await ref.read(categoryRepositoryProvider).listCategories(workspaceId);
    if (!mounted || accounts.isEmpty) return;

    var txType = existing?.transactionType ?? TransactionType.expense;
    var frequency = existing?.frequency ?? RecurringFrequency.monthly;
    var accountId = existing?.accountId ?? accounts.first.id;
    String? categoryId = existing?.categoryId;
    var nextDue = existing?.nextDueDate.toLocal() ?? DateTime.now();

    final descController =
        TextEditingController(text: existing?.description ?? '');
    final amountController = TextEditingController(
      text: existing != null
          ? CategoryVisualHelper.formatPaisaInput(existing.amountPaisa)
          : '',
    );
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
          final filteredCats = categories
              .where((c) => c.categoryType == txType.value)
              .toList();
          if (categoryId == null && filteredCats.isNotEmpty) {
            categoryId = filteredCats.first.id;
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              24 + MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing == null
                          ? 'New Recurring Schedule'
                          : 'Edit Recurring Schedule',
                      style: AppTypography.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    if (existing == null)
                      HisabSegmentedToggle(
                        leftLabel: 'Expense',
                        rightLabel: 'Income',
                        isLeftSelected: txType == TransactionType.expense,
                        onChanged: (isExp) => setSheetState(() {
                          txType = isExp
                              ? TransactionType.expense
                              : TransactionType.income;
                          categoryId = null;
                        }),
                      ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descController,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                        hintText: 'e.g. Monthly Rent or Internet Bill',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Description is required'
                          : null,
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
                        final p =
                            CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                        if (p == null || p <= 0) return 'Enter amount > 0';
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<RecurringFrequency>(
                      initialValue: frequency,
                      decoration: const InputDecoration(labelText: 'Frequency'),
                      items: RecurringFrequency.values
                          .map(
                            (f) => DropdownMenuItem(
                              value: f,
                              child: Text(f.label),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => frequency = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: accountId,
                      decoration: const InputDecoration(labelText: 'Account'),
                      items: accounts
                          .map(
                            (a) => DropdownMenuItem(
                              value: a.id,
                              child: Text(a.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setSheetState(() => accountId = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Next Due Date'),
                      subtitle: Text(nextDue.toString().substring(0, 10)),
                      trailing: const Icon(Icons.calendar_today_outlined),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: nextDue,
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setSheetState(() => nextDue = picked);
                        }
                      },
                    ),
                    const SizedBox(height: 14),
                    HisabPrimaryButton(
                      label: existing == null ? 'Create Schedule' : 'Save',
                      onPressed: () async {
                        if (!(formKey.currentState?.validate() ?? false)) return;
                        final amountPaisa =
                            CategoryVisualHelper.parseRupeesToPaisa(
                          amountController.text,
                        )!;
                        final repo =
                            ref.read(recurringTransactionRepositoryProvider);
                        if (existing == null) {
                          await repo.createRecurring(
                            workspaceId: workspaceId,
                            accountId: accountId,
                            categoryId: categoryId,
                            transactionType: txType,
                            amountPaisa: amountPaisa,
                            description: descController.text.trim(),
                            frequency: frequency,
                            nextDueDate: nextDue,
                          );
                        } else {
                          await repo.updateRecurring(
                            workspaceId: workspaceId,
                            recurringId: existing.id,
                            accountId: accountId,
                            categoryId: categoryId,
                            amountPaisa: amountPaisa,
                            description: descController.text.trim(),
                            frequency: frequency,
                            nextDueDate: nextDue,
                          );
                        }
                        ref.read(dashboardRefreshTickProvider.notifier).state++;
                        if (ctx.mounted) Navigator.of(ctx).pop();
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

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(title: const Text('Recurring Transactions')),
      floatingActionButton: workspaceAsync.valueOrNull == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AppColors.forestGreen,
              foregroundColor: AppColors.surfaceWhite,
              onPressed: () => _showCreateOrEditSheet(
                workspaceId: workspaceAsync.valueOrNull!.id,
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Schedule'),
            ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final stream =
              ref.watch(workspaceRecurringStreamProvider(workspace.id));
          return stream.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (items) {
              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No recurring schedules yet.\nAdd rent, internet, salary, or subscriptions.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMedium,
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pagePadding,
                  12,
                  AppSpacing.pagePadding,
                  88,
                ),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, idx) {
                  final r = items[idx];
                  final isExpense =
                      r.transactionType == TransactionType.expense;
                  return Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceWhite,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(
                        color: r.isDueNow
                            ? AppColors.warningAmber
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
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.description,
                                    style: AppTypography.titleSmall,
                                  ),
                                  Text(
                                    '${r.frequency.label} • Due ${r.nextDueDate.toLocal().toString().substring(0, 10)} • ${r.accountName ?? ''}',
                                    style: AppTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              NprFormatter.format(r.amountPaisa),
                              style: AppTypography.amountMedium.copyWith(
                                color: isExpense
                                    ? AppColors.expenseRed
                                    : AppColors.incomeGreen,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (r.isActive)
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                onPressed: () async {
                                  await ref
                                      .read(
                                        recurringTransactionRepositoryProvider,
                                      )
                                      .materializeDueOccurrence(
                                        workspaceId: workspace.id,
                                        recurringId: r.id,
                                        postImmediately: true,
                                      );
                                  ref
                                      .read(
                                        dashboardRefreshTickProvider.notifier,
                                      )
                                      .state++;
                                },
                                child: const Text('Confirm & Post'),
                              ),
                            if (r.isActive)
                              OutlinedButton(
                                onPressed: () async {
                                  await ref
                                      .read(
                                        recurringTransactionRepositoryProvider,
                                      )
                                      .materializeDueOccurrence(
                                        workspaceId: workspace.id,
                                        recurringId: r.id,
                                        postImmediately: false,
                                      );
                                  ref
                                      .read(
                                        dashboardRefreshTickProvider.notifier,
                                      )
                                      .state++;
                                },
                                child: const Text('Create Draft'),
                              ),
                            TextButton(
                              onPressed: () => ref
                                  .read(recurringTransactionRepositoryProvider)
                                  .setPaused(
                                    workspaceId: workspace.id,
                                    recurringId: r.id,
                                    paused: r.isActive,
                                  ),
                              child: Text(r.isActive ? 'Pause' : 'Resume'),
                            ),
                            TextButton(
                              onPressed: () => _showCreateOrEditSheet(
                                workspaceId: workspace.id,
                                existing: r,
                              ),
                              child: const Text('Edit'),
                            ),
                            TextButton(
                              onPressed: () => ref
                                  .read(recurringTransactionRepositoryProvider)
                                  .cancelRecurring(
                                    workspaceId: workspace.id,
                                    recurringId: r.id,
                                  ),
                              child: Text(
                                'Cancel',
                                style: TextStyle(color: AppColors.expenseRed),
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
          );
        },
      ),
    );
  }
}
