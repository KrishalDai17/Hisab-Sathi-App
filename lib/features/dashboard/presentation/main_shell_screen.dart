import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/hisab_bottom_nav.dart';
import '../../../shared/widgets/hisab_buttons.dart';
import 'home_dashboard_screen.dart';

/// Root navigation shell hosting the persistent 5-slot bottom navigation bar.
///
/// In Phase 1, the Home tab renders the complete Main Dashboard matching the
/// reference design, while Business, Reports, Profile, and Voice AI display
/// structured Phase 1 module previews until Phases 2–5 are implemented.
class MainShellScreen extends StatefulWidget {
  const MainShellScreen({super.key});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  int _selectedIndex = 0;

  void _showPhaseSheet(String title, String description) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfaceWhite,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.mintTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Phase 1 UI Preview',
                style: AppTypography.labelSmall.copyWith(
                  color: AppColors.forestGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(title, style: AppTypography.headlineMedium),
            const SizedBox(height: 8),
            Text(description, style: AppTypography.bodyMedium),
            const SizedBox(height: 20),
            HisabPrimaryButton(
              label: 'Back to Dashboard',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          HomeDashboardScreen(onPhaseFeatureTap: _showPhaseSheet),
          _UpcomingModuleView(
            icon: Icons.storefront_rounded,
            title: 'Business Accounting',
            phaseTag: 'Scheduled for Phase 4',
            description:
                'Separate business workspace with daily sales, purchases, double-entry ledger, Udhaar credit tracking, customers, suppliers, inventory, and invoices.',
            onBackHome: () => setState(() => _selectedIndex = 0),
          ),
          _UpcomingModuleView(
            icon: Icons.bar_chart_rounded,
            title: 'Reports & Analytics',
            phaseTag: 'Scheduled for Phase 3 & 4',
            description:
                'Personal & Business donut charts, monthly/yearly income vs. expense comparisons, and audited accounting exports.',
            onBackHome: () => setState(() => _selectedIndex = 0),
          ),
          _UpcomingModuleView(
            icon: Icons.person_rounded,
            title: 'Profile & Workspaces',
            phaseTag: 'Scheduled for Phase 2 & 3',
            description:
                'Workspace switching (Personal & Business), Nepali/English language settings, notification preferences, privacy controls, and Supabase session management.',
            onBackHome: () => setState(() => _selectedIndex = 0),
          ),
        ],
      ),
      bottomNavigationBar: HisabBottomNav(
        currentIndex: _selectedIndex,
        onTabSelected: (index) => setState(() => _selectedIndex = index),
        onVoicePressed: () => _showPhaseSheet(
          'Hisab Sathi AI (Voice Assistant)',
          'Nepali and English speech-to-text, structured transaction extraction, and mandatory confirmation preview will be built in Phase 5.',
        ),
      ),
    );
  }
}

class _UpcomingModuleView extends StatelessWidget {
  const _UpcomingModuleView({
    required this.icon,
    required this.title,
    required this.phaseTag,
    required this.description,
    required this.onBackHome,
  });

  final IconData icon;
  final String title;
  final String phaseTag;
  final String description;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.pagePadding),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surfaceWhite,
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              border: Border.all(color: AppColors.divider),
              boxShadow: AppSpacing.cardShadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: AppColors.mintTint,
                  child: Icon(icon, size: 32, color: AppColors.forestGreen),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.mintTint,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    phaseTag,
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.forestGreen,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTypography.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodyMedium,
                ),
                const SizedBox(height: 20),
                HisabPrimaryButton(
                  label: 'Back to Home Dashboard',
                  onPressed: onBackHome,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
