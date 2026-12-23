import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../app/router.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../cloud_sync/presentation/sync_and_cloud_screen.dart';
import 'accounts_screen.dart';
import 'budgets_screen.dart';
import 'recurring_transactions_screen.dart';
import 'savings_goals_screen.dart';
import 'transaction_history_screen.dart';

/// Profile & Personal Finance Hub matching the reference Profile screen.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _showAppLockDialog(BuildContext context, WidgetRef ref) async {
    final lockService = ref.read(appLockServiceProvider);
    final isEnabled = await lockService.isAppLockEnabled();
    if (!context.mounted) return;
    final pinController = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceWhite,
        title: Text(isEnabled ? 'App Lock Enabled' : 'Set Local App Lock PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isEnabled
                  ? 'Your local database PIN is stored as a salted SHA-256 hash in secure storage.'
                  : 'Protect offline access with a 4–8 digit PIN.',
              style: AppTypography.bodySmall,
            ),
            if (!isEnabled) ...[
              const SizedBox(height: 12),
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                obscureText: true,
                decoration: const InputDecoration(labelText: '4-8 Digit PIN'),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          if (isEnabled)
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.expenseRed,
              ),
              onPressed: () async {
                await lockService.disablePin();
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Disable PIN'),
            )
          else
            ElevatedButton(
              onPressed: () async {
                try {
                  await lockService.setPin(pinController.text);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                } catch (e) {
                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(e.toString())),
                  );
                }
              },
              child: const Text('Save PIN'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(localUserProfileProvider);
    final activeWorkspace = ref.watch(activeWorkspaceProvider).valueOrNull;
    final cloudSession = ref.watch(cloudSessionProvider).valueOrNull;
    final syncStatus = activeWorkspace != null
        ? ref.watch(workspaceCloudSyncStatusProvider(activeWorkspace.id)).valueOrNull
        : null;
    final profile = profileAsync.valueOrNull;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pagePadding,
          16,
          AppSpacing.pagePadding,
          28,
        ),
        child: Column(
          children: [
            // User Header Card
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: AppColors.mintTint,
                  child: Text(
                    (profile?.fullName ?? 'R').substring(0, 1).toUpperCase(),
                    style: AppTypography.headlineLarge.copyWith(
                      color: AppColors.forestGreen,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile?.fullName ?? 'Ram Kumar',
                        style: AppTypography.headlineMedium,
                      ),
                      Text(
                        profile?.email ?? 'ram@gmail.com',
                        style: AppTypography.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warningBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          cloudSession != null
                              ? '☁ Cloud Verified • ${cloudSession.emailVerified ? "Email Verified" : "Verify Email"}'
                              : '★ Local-First Workspace',
                          style: AppTypography.labelSmall.copyWith(
                            color: cloudSession != null
                                ? AppColors.forestGreen
                                : AppColors.warningAmber,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Settings & Personal Finance Menu Card
            Container(
              decoration: BoxDecoration(
                color: AppColors.surfaceWhite,
                borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                border: Border.all(color: AppColors.divider),
                boxShadow: AppSpacing.cardShadow,
              ),
              child: Column(
                children: [
                  _MenuTile(
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'Accounts & Transfers',
                    subtitle: 'Cash, bank, wallet & transfers',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AccountsScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.pie_chart_outline_rounded,
                    title: 'Budgets',
                    subtitle: 'Monthly & category spending limits',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const BudgetsScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.savings_outlined,
                    title: 'Savings Goals',
                    subtitle: 'Targets & contributions',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SavingsGoalsScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.repeat_rounded,
                    title: 'Recurring Transactions',
                    subtitle: 'Rent, internet, salary schedules',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RecurringTransactionsScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.receipt_long_outlined,
                    title: 'Transaction History',
                    subtitle: activeWorkspace?.name ?? 'Personal',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TransactionHistoryScreen(),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.cloud_sync_outlined,
                    title: 'Cloud Backup & Multi-Device Sync',
                    subtitle: syncStatus?.userStatusBanner ??
                        'Manage Supabase sync, restore, devices & export',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SyncAndCloudScreen(
                          workspaceId: activeWorkspace?.id,
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  _MenuTile(
                    icon: Icons.lock_outline_rounded,
                    title: 'App Lock & Security',
                    subtitle: 'SQLCipher encrypted storage active',
                    onTap: () => _showAppLockDialog(context, ref),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.alertBackground,
                  foregroundColor: AppColors.expenseRed,
                  elevation: 0,
                ),
                onPressed: () async {
                  await ref.read(cloudAuthRepositoryProvider).logout();
                  if (!context.mounted) return;
                  Navigator.of(context)
                      .pushNamedAndRemoveUntil(AppRoutes.auth, (_) => false);
                },
                child: const Text('Switch User / Logout'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: AppColors.textPrimary),
      title: Text(title, style: AppTypography.titleSmall),
      subtitle: Text(subtitle, style: AppTypography.bodySmall),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textSecondary,
      ),
    );
  }
}
