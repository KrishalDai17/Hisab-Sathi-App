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
import 'transaction_history_screen.dart';

/// Personal Accounts & Inter-Account Transfer screen.
class AccountsScreen extends ConsumerStatefulWidget {
  const AccountsScreen({super.key});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  bool _showArchived = false;

  Future<void> _showAccountForm({
    required String workspaceId,
    AccountEntity? existing,
  }) async {
    final nameController = TextEditingController(text: existing?.name ?? '');
    final openingController = TextEditingController(
      text: existing != null
          ? CategoryVisualHelper.formatPaisaInput(existing.openingBalancePaisa)
          : '0',
    );
    var kind = existing?.accountKind ?? 'cash';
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    existing == null ? 'Add Account' : 'Edit Account',
                    style: AppTypography.headlineMedium,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: nameController,
                    decoration: const InputDecoration(
                      labelText: 'Account Name',
                      hintText: 'e.g. eSewa Wallet or NIC Asia Bank',
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Account name is required'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: const {'cash', 'bank', 'wallet', 'other'}
                            .contains(kind)
                        ? kind
                        : 'other',
                    decoration: const InputDecoration(labelText: 'Account Type'),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(
                        value: 'bank',
                        child: Text('Bank Account'),
                      ),
                      DropdownMenuItem(
                        value: 'wallet',
                        child: Text('Digital Wallet'),
                      ),
                      DropdownMenuItem(value: 'other', child: Text('Other')),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => kind = v);
                    },
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: openingController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Opening Balance (NPR)',
                        prefixText: 'रू ',
                      ),
                      validator: (v) {
                        final paisa =
                            CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                        if (paisa == null || paisa < 0) {
                          return 'Enter 0 or a positive amount';
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 18),
                  HisabPrimaryButton(
                    label: existing == null ? 'Create Account' : 'Save Changes',
                    onPressed: () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      final repo = ref.read(accountRepositoryProvider);
                      if (existing == null) {
                        final openingPaisa =
                            CategoryVisualHelper.parseRupeesToPaisa(
                          openingController.text,
                        )!;
                        await repo.createAccount(
                          workspaceId: workspaceId,
                          name: nameController.text.trim(),
                          accountKind: kind,
                          openingBalancePaisa: openingPaisa,
                        );
                      } else {
                        await repo.updateAccount(
                          workspaceId: workspaceId,
                          accountId: existing.id,
                          name: nameController.text.trim(),
                          accountKind: kind,
                        );
                      }
                      ref.read(dashboardRefreshTickProvider.notifier).state++;
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showTransferModal({
    required String workspaceId,
    required List<AccountEntity> activeAccounts,
  }) async {
    if (activeAccounts.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Create at least two active accounts to transfer.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    var fromId = activeAccounts.first.id;
    var toId = activeAccounts[1].id;
    final amountController = TextEditingController();
    final descController = TextEditingController(text: 'Account Transfer');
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Transfer Funds', style: AppTypography.headlineMedium),
                  const SizedBox(height: 4),
                  Text(
                    'Moves money within this workspace without counting as income or expense.',
                    style: AppTypography.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: fromId,
                    decoration: const InputDecoration(labelText: 'From Account'),
                    items: activeAccounts
                        .map(
                          (a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              '${a.name} (${NprFormatter.format(a.currentBalancePaisa)})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setSheetState(() => fromId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: toId,
                    decoration: const InputDecoration(labelText: 'To Account'),
                    items: activeAccounts
                        .map(
                          (a) => DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              '${a.name} (${NprFormatter.format(a.currentBalancePaisa)})',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setSheetState(() => toId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Transfer Amount (NPR)',
                      prefixText: 'रू ',
                    ),
                    validator: (v) {
                      final paisa =
                          CategoryVisualHelper.parseRupeesToPaisa(v ?? '');
                      if (paisa == null || paisa <= 0) {
                        return 'Enter a valid amount > 0';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descController,
                    decoration: const InputDecoration(labelText: 'Description'),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Description is required'
                        : null,
                  ),
                  const SizedBox(height: 18),
                  HisabPrimaryButton(
                    label: 'Confirm Transfer',
                    onPressed: () async {
                      if (!(formKey.currentState?.validate() ?? false)) return;
                      final amountPaisa =
                          CategoryVisualHelper.parseRupeesToPaisa(
                        amountController.text,
                      )!;
                      try {
                        await ref
                            .read(accountRepositoryProvider)
                            .transferBetweenAccounts(
                              TransferInput(
                                workspaceId: workspaceId,
                                sourceAccountId: fromId,
                                destinationAccountId: toId,
                                amountPaisa: amountPaisa,
                                description: descController.text.trim(),
                                transactionDate: DateTime.now(),
                              ),
                            );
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
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceAsync = ref.watch(activeWorkspaceProvider);
    ref.watch(dashboardRefreshTickProvider);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(
        title: const Text('Accounts & Transfers'),
        actions: [
          IconButton(
            tooltip: _showArchived ? 'Hide Archived' : 'Show Archived',
            icon: Icon(
              _showArchived
                  ? Icons.visibility_off_outlined
                  : Icons.archive_outlined,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
          ),
        ],
      ),
      body: workspaceAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (workspace) {
          final future = ref.watch(accountRepositoryProvider).listAccounts(
                workspace.id,
                includeArchived: _showArchived,
              );
          return FutureBuilder<List<AccountEntity>>(
            future: future,
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final accounts = snap.data!;
              final active = accounts.where((a) => !a.isArchived).toList();
              final totalPaisa = active.fold<int>(
                0,
                (s, a) => s + a.currentBalancePaisa,
              );

              return ListView(
                padding: const EdgeInsets.all(AppSpacing.pagePadding),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                      gradient: const LinearGradient(
                        colors: [
                          AppColors.forestGreenLight,
                          AppColors.forestGreenDark,
                        ],
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total Across Active Accounts',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppColors.mintText,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          NprFormatter.format(totalPaisa),
                          style: AppTypography.displayLarge.copyWith(
                            color: AppColors.surfaceWhite,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () => _showAccountForm(
                                  workspaceId: workspace.id,
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.surfaceWhite,
                                  foregroundColor: AppColors.forestGreen,
                                  minimumSize: const Size(0, 42),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: const Text('Add Account'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => _showTransferModal(
                                  workspaceId: workspace.id,
                                  activeAccounts: active,
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.surfaceWhite,
                                  side: const BorderSide(
                                    color: AppColors.mintText,
                                  ),
                                  minimumSize: const Size(0, 42),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusPill,
                                    ),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 18,
                                ),
                                label: const Text('Transfer'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  ...accounts.map(
                    (acct) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceWhite,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.divider),
                          boxShadow: AppSpacing.cardShadow,
                        ),
                        child: ListTile(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => TransactionHistoryScreen(
                                initialAccountId: acct.id,
                                initialAccountName: acct.name,
                              ),
                            ),
                          ),
                          leading: CircleAvatar(
                            backgroundColor: AppColors.mintTint,
                            child: Icon(
                              acct.accountKind == 'bank'
                                  ? Icons.account_balance_outlined
                                  : acct.accountKind == 'wallet'
                                      ? Icons.phone_android_rounded
                                      : Icons.account_balance_wallet_outlined,
                              color: AppColors.forestGreen,
                            ),
                          ),
                          title: Text(
                            acct.isArchived
                                ? '${acct.name} (Archived)'
                                : acct.name,
                            style: AppTypography.titleSmall,
                          ),
                          subtitle: Text(
                            '${acct.accountKind.toUpperCase()} • Opening ${NprFormatter.format(acct.openingBalancePaisa)}',
                            style: AppTypography.bodySmall,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                NprFormatter.format(acct.currentBalancePaisa),
                                style: AppTypography.amountMedium.copyWith(
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              PopupMenuButton<String>(
                                onSelected: (action) async {
                                  if (action == 'edit') {
                                    await _showAccountForm(
                                      workspaceId: workspace.id,
                                      existing: acct,
                                    );
                                  } else if (action == 'archive') {
                                    await ref
                                        .read(accountRepositoryProvider)
                                        .setAccountArchived(
                                          workspaceId: workspace.id,
                                          accountId: acct.id,
                                          archived: !acct.isArchived,
                                        );
                                    ref
                                        .read(
                                          dashboardRefreshTickProvider.notifier,
                                        )
                                        .state++;
                                    if (mounted) setState(() {});
                                  }
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit Details'),
                                  ),
                                  PopupMenuItem(
                                    value: 'archive',
                                    child: Text(
                                      acct.isArchived ? 'Unarchive' : 'Archive',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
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
