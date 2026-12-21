import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/hisab_bottom_nav.dart';
import '../../../shared/widgets/hisab_buttons.dart';
import '../../ai_assistant/presentation/hisab_ai_screen.dart';
import '../../business/presentation/screens/business_dashboard_screen.dart';
import '../../personal_finance/presentation/screens/profile_screen.dart';
import '../../personal_finance/presentation/screens/reports_screen.dart';
import 'home_dashboard_screen.dart';

/// Root navigation shell hosting the persistent 5-slot bottom navigation bar.
///
/// Home (Personal Finance), Business (Karobar AI), Hisab AI Voice Assistant,
/// Reports, and Profile are all connected to live local-first SQLite services.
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
                'Upcoming Phase',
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
          HomeDashboardScreen(
            onPhaseFeatureTap: _showPhaseSheet,
            onNavigateToReports: () => setState(() => _selectedIndex = 2),
          ),
          const BusinessDashboardScreen(),
          const ReportsScreen(),
          const ProfileScreen(),
        ],
      ),
      bottomNavigationBar: HisabBottomNav(
        currentIndex: _selectedIndex,
        onTabSelected: (index) => setState(() => _selectedIndex = index),
        onVoicePressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const HisabAiScreen(),
          ),
        ),
      ),
    );
  }
}
