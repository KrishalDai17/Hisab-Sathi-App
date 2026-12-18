import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../workspace/domain/workspace_models.dart';
import 'widgets/balance_hero_card.dart';
import 'widgets/expense_alert_banner.dart';
import 'widgets/quick_actions_row.dart';
import 'widgets/transaction_tile.dart';

/// Main Dashboard wired to local-first Drift repositories via Riverpod.
/// Preserves the Phase 1 visual design while reading/writing real SQLite data.
class HomeDashboardScreen extends ConsumerStatefulWidget {
  const HomeDashboardScreen({
    super.key,
    required this.onPhaseFeatureTap,
  });

  final void Function(String title, String description) onPhaseFeatureTap;

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen> {
  bool _isBalanceVisible = true;

  Future<void> _showWorkspaceSwitcher(
    WorkspaceEntity active,
    List<WorkspaceEntity> workspaces,
  ) async {
    await showModalBottomSheet<void>(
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
            Text('Switch Workspace', style: AppTypography.headlineMedium),
            const SizedBox(height: 6),
            Text(
              'Personal and Business records remain strictly isolated.',
              style: AppTypography.bodySmall,
            ),
            const SizedBox(height: 14),
            ...workspaces.map(
              (ws) => ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: CircleAvatar(
                  backgroundColor: AppColors.mintTint,
                  child: Icon(
                    ws.isBusiness
                        ? Icons.storefront_rounded
                        : Icons.person_outline_rounded,
                    color: AppColors.forestGreen,
                  ),
                ),
                title: Text(ws.name, style: AppTypography.titleSmall),
                subtitle: Text(
                  ws.isBusiness ? 'Business Workspace' : 'Personal Workspace',
                  style: AppTypography.bodySmall,
                ),
                trailing: ws.id == active.id
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.forestGreen,
                      )
                    : null,
                onTap: () async {
                  await ref
                      .read(activeWorkspaceProvider.notifier)
                      .switchWorkspace(ws.id);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showQuickTransactionModal({
    required WorkspaceEntity workspace,
    required TransactionType type,
  }) async {
    final accountsFuture =
        ref.read(accountRepositoryProvider).listAccounts(workspace.id);
    final categoriesFuture =
        ref.read(categoryRepositoryProvider).listCategories(workspace.id);

    final amountController = TextEditingController();
    final descController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? selectedAccountId;
    String? selectedCategoryId;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => FutureBuilder<
          ({List<AccountEntity> accounts, List<CategoryEntity> categories})>(
        future: Future.wait<Object>([accountsFuture, categoriesFuture]).then(
          (results) => (
            accounts: results[0] as List<AccountEntity>,
            categories: results[1] as List<CategoryEntity>,
          ),
        ),
        builder: (ctx, snapshot) {
          final isIncome = type == TransactionType.income;
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          if (!snapshot.hasData) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 32 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isIncome
                        ? 'Record Income (${workspace.name})'
                        : 'Record Expense (${workspace.name})',
                    style: AppTypography.headlineMedium,
                  ),
                  const SizedBox(height: 20),
                  const CircularProgressIndicator(color: AppColors.forestGreen),
                ],
              ),
            );
          }

          final accounts = snapshot.data!.accounts;
          final categories = snapshot.data!.categories;
          if (accounts.isEmpty) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: Text(
                'No active accounts in this workspace.',
                style: AppTypography.bodyMedium,
              ),
            );
          }

          final matchingCategories = categories
              .where(
                (c) =>
                    c.categoryType == type.value || c.categoryType == 'both',
              )
              .toList();

          selectedAccountId ??= accounts.first.id;
          selectedCategoryId ??=
              matchingCategories.isNotEmpty ? matchingCategories.first.id : null;

          return StatefulBuilder(
            builder: (ctx, setSheetState) {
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
                          isIncome
                              ? 'Record Income (${workspace.name})'
                              : 'Record Expense (${workspace.name})',
                          style: AppTypography.headlineMedium,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          key: const ValueKey('quick_tx_amount'),
                          controller: amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Amount (NPR)',
                            hintText: 'e.g. 1500',
                            prefixText: 'रू ',
                          ),
                          validator: (v) {
                            final parsed = _parseRupeesToPaisa(v ?? '');
                            if (parsed == null || parsed <= 0) {
                              return 'Enter a valid NPR amount above 0';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          key: const ValueKey('quick_tx_description'),
                          controller: descController,
                          decoration: const InputDecoration(
                            labelText: 'Description',
                            hintText: 'e.g. Grocery Shopping',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Description is required'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: selectedAccountId,
                          decoration:
                              const InputDecoration(labelText: 'Account'),
                          items: accounts
                              .map(
                                (a) => DropdownMenuItem(
                                  value: a.id,
                                  child: Text(a.name),
                                ),
                              )
                              .toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setSheetState(() => selectedAccountId = val);
                            }
                          },
                        ),
                        if (matchingCategories.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: selectedCategoryId,
                            decoration:
                                const InputDecoration(labelText: 'Category'),
                            items: matchingCategories
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c.id,
                                    child: Text(c.name),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) =>
                                setSheetState(() => selectedCategoryId = val),
                          ),
                        ],
                        const SizedBox(height: 18),
                        HisabPrimaryButton(
                          label: isIncome ? 'Save Income' : 'Save Expense',
                          backgroundColor: isIncome
                              ? AppColors.forestGreen
                              : AppColors.expenseRed,
                          onPressed: () async {
                            if (!(formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            final amountPaisa =
                                _parseRupeesToPaisa(amountController.text)!;
                            await ref
                                .read(transactionRepositoryProvider)
                                .createTransaction(
                                  CreateTransactionInput(
                                    workspaceId: workspace.id,
                                    accountId: selectedAccountId!,
                                    categoryId: selectedCategoryId,
                                    transactionType: type,
                                    amountPaisa: amountPaisa,
                                    description: descController.text.trim(),
                                    transactionDate: DateTime.now(),
                                  ),
                                );
                            ref
                                .read(dashboardRefreshTickProvider.notifier)
                                .state++;
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// Parses decimal rupee input cleanly into integer paisa without float drift.
  static int? _parseRupeesToPaisa(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final rupees = int.parse(match.group(1)!);
    final paisaStr = (match.group(2) ?? '').padRight(2, '0');
    final paisa = int.parse(paisaStr);
    return rupees * AppConstants.paisaPerRupee + paisa;
  }

  void _showNotificationsSheet(WorkspaceDashboardSummary summary) {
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
            Text('Local Alerts', style: AppTypography.headlineMedium),
            const SizedBox(height: 14),
            _NotificationPreviewItem(
              icon: Icons.warning_amber_rounded,
              color: AppColors.expenseRed,
              bgColor: AppColors.expenseIconBg,
              title: 'Monthly Budget at ${summary.budgetUsedPercent}%',
              subtitle:
                  'Expenses reached ${NprFormatter.format(summary.monthlyExpensePaisa)} this month.',
            ),
            const SizedBox(height: 10),
            const _NotificationPreviewItem(
              icon: Icons.storage_rounded,
              color: AppColors.forestGreen,
              bgColor: AppColors.incomeIconBg,
              title: 'Local-First SQLite Active',
              subtitle:
                  'All entries are stored locally in encrypted storage with outbox tracking.',
            ),
          ],
        ),
      ),
    );
  }

  void _showBudgetDetailsSheet(WorkspaceDashboardSummary summary) {
    final remainingPaisa =
        summary.monthlyBudgetLimitPaisa - summary.monthlyExpensePaisa;
    final progress = summary.monthlyBudgetLimitPaisa > 0
        ? (summary.budgetUsedPercent / 100).clamp(0.0, 1.0)
        : 0.0;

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
              "You've used ${summary.budgetUsedPercent}% of your ${NprFormatter.format(summary.monthlyBudgetLimitPaisa)} monthly budget.",
              style: AppTypography.bodyMedium,
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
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
                  'Spent: ${NprFormatter.format(summary.monthlyExpensePaisa)}',
                  style: AppTypography.titleSmall,
                ),
                Text(
                  'Remaining: ${NprFormatter.format(remainingPaisa)}',
                  style: AppTypography.titleSmall.copyWith(
                    color: remainingPaisa >= 0
                        ? AppColors.incomeGreen
                        : AppColors.expenseRed,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showTransactionDetails(
    TransactionEntity tx,
    WorkspaceEntity workspace,
  ) {
    final isExpense = tx.transactionType == TransactionType.expense;
    final signed = isExpense ? -tx.amountPaisa : tx.amountPaisa;
    final canReverse = tx.status == FinancialRecordStatus.posted &&
        tx.reversedTransactionId == null;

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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tx.description, style: AppTypography.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${tx.categoryName ?? 'Uncategorized'} • ${tx.status.value.toUpperCase()}',
                        style: AppTypography.bodySmall,
                      ),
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
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.scaffoldBackground,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Workspace: ${workspace.name}',
                      style: AppTypography.bodySmall),
                  const SizedBox(height: 4),
                  Text(
                    'Revision: ${tx.revision} • Sync: ${tx.syncStatus.value}',
                    style: AppTypography.bodySmall,
                  ),
                ],
              ),
            ),
            if (canReverse) ...[
              const SizedBox(height: 16),
              HisabPrimaryButton(
                label: 'Record Reversal (Preserve Audit Trail)',
                backgroundColor: AppColors.expenseRed,
                onPressed: () async {
                  await ref
                      .read(transactionRepositoryProvider)
                      .reversePostedTransaction(
                        workspaceId: workspace.id,
                        transactionId: tx.id,
                        reason: 'User reversal from dashboard',
                      );
                  ref.read(dashboardRefreshTickProvider.notifier).state++;
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(localUserProfileProvider);
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    final workspacesAsync = ref.watch(workspacesListProvider);
    final summaryAsync = ref.watch(dashboardSummaryProvider);

    final userName = profileAsync.valueOrNull?.fullName ?? 'Ram Kumar';
    final activeWorkspace = workspaceAsync.valueOrNull;
    final allWorkspaces = workspacesAsync.valueOrNull ?? const [];

    return SafeArea(
      bottom: false,
      child: summaryAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.forestGreen),
        ),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load local workspace: $err',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium,
            ),
          ),
        ),
        data: (summary) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pagePadding,
            12,
            AppSpacing.pagePadding,
            28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Greeting Header + Workspace Selector Pill
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hi, $userName 👋',
                          style: AppTypography.headlineMedium.copyWith(
                            fontSize: 21,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              'Good morning!',
                              style: AppTypography.bodySmall.copyWith(
                                fontSize: 13.5,
                              ),
                            ),
                            if (activeWorkspace != null &&
                                allWorkspaces.length > 1) ...[
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => _showWorkspaceSwitcher(
                                  activeWorkspace,
                                  allWorkspaces,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.mintTint,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.mintBorder,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        activeWorkspace.name,
                                        style: AppTypography.labelSmall.copyWith(
                                          color: AppColors.forestGreen,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      const Icon(
                                        Icons.keyboard_arrow_down_rounded,
                                        size: 14,
                                        color: AppColors.forestGreen,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        onPressed: () => _showNotificationsSheet(summary),
                        tooltip: 'Notifications',
                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          size: 27,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (summary.budgetUsedPercent >= 70)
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

              // Hero Total Balance Card (Backed by SQLite Account Balances)
              BalanceHeroCard(
                totalBalancePaisa: summary.totalBalancePaisa,
                incomePaisa: summary.monthlyIncomePaisa,
                expensePaisa: summary.monthlyExpensePaisa,
                isBalanceVisible: _isBalanceVisible,
                onToggleVisibility: () =>
                    setState(() => _isBalanceVisible = !_isBalanceVisible),
              ),
              const SizedBox(height: 16),

              // Expense Alert Banner (Preserved consistent visual warning)
              if (summary.monthlyBudgetLimitPaisa > 0 &&
                  summary.budgetUsedPercent >= 70) ...[
                ExpenseAlertBanner(
                  budgetUsedPercent: summary.budgetUsedPercent,
                  onViewDetails: () => _showBudgetDetailsSheet(summary),
                ),
                const SizedBox(height: 20),
              ],

              // Quick Actions Section
              _SectionHeader(
                title: 'Quick Actions',
                onSeeAll: () => widget.onPhaseFeatureTap(
                  'Quick Actions',
                  'Additional Personal & Business shortcuts arrive in Phase 3 & Phase 4.',
                ),
              ),
              const SizedBox(height: 14),
              QuickActionsRow(
                onAddIncome: activeWorkspace == null
                    ? () {}
                    : () => _showQuickTransactionModal(
                          workspace: activeWorkspace,
                          type: TransactionType.income,
                        ),
                onAddExpense: activeWorkspace == null
                    ? () {}
                    : () => _showQuickTransactionModal(
                          workspace: activeWorkspace,
                          type: TransactionType.expense,
                        ),
                onVoiceAi: () => widget.onPhaseFeatureTap(
                  'Hisab Sathi AI',
                  'Nepali & English voice capture with confirmation preview arrives in Phase 5.',
                ),
                onReports: () => widget.onPhaseFeatureTap(
                  'Reports & Analytics',
                  'Full Personal & Business charts arrive in Phase 3 & Phase 4.',
                ),
              ),
              const SizedBox(height: 22),

              // Recent Transactions Section (Backed by SQLite Transactions)
              _SectionHeader(
                title: 'Recent Transactions',
                onSeeAll: () => widget.onPhaseFeatureTap(
                  'Transaction History',
                  'Full searchable transaction history screen arrives in Phase 3.',
                ),
              ),
              const SizedBox(height: 12),
              if (summary.recentTransactions.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Text(
                    'No transactions recorded in this workspace yet.',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium,
                  ),
                )
              else
                ...summary.recentTransactions.map(
                  (tx) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TransactionTile(
                      transaction: tx,
                      onTap: activeWorkspace == null
                          ? () {}
                          : () => _showTransactionDetails(tx, activeWorkspace),
                    ),
                  ),
                ),
            ],
          ),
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
