import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/himalayan_backdrop.dart';
import '../../../shared/widgets/hisab_logo.dart';

/// Phase 1 Splash screen faithfully matching the reference layout:
/// warm parchment top, Hisab Sathi logo & 3-line tagline, and misty
/// Himalayan mountain peaks + Nepali pagoda silhouettes at the bottom.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.autoNavigateDelay = const Duration(milliseconds: 2200),
  });

  /// Configurable delay so widget tests can pass [Duration.zero] or short timers.
  final Duration? autoNavigateDelay;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeIn;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeIn = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();

    final delay = widget.autoNavigateDelay;
    if (delay != null) {
      _navTimer = Timer(delay, _goToOnboarding);
    }
  }

  void _goToOnboarding() {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pushReplacementNamed(AppRoutes.onboarding);
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goToOnboarding,
        child: Stack(
          children: [
            // Himalayan silhouette & Nepali pagoda backdrop anchored at bottom
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 300,
              child: HimalayanBackdrop(showPagodas: true),
            ),
            // Centered brand identity & tagline in the upper 60%
            SafeArea(
              child: Column(
                children: [
                  const Spacer(flex: 3),
                  FadeTransition(
                    opacity: _fadeIn,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const HisabLogo(iconSize: 82, wordmarkFontSize: 32),
                          const SizedBox(height: 16),
                          Text(
                            'Speak naturally.\nRecord accurately.\nUnderstand your money.',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(
                              color: AppColors.textPrimary,
                              fontSize: 15,
                              height: 1.45,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Spacer(flex: 5),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
