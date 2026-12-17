import 'package:flutter/material.dart';
import '../../../app/router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../shared/widgets/hisab_buttons.dart';
import 'widgets/onboarding_illustration.dart';

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;
}

const _slides = [
  _OnboardingSlide(
    title: 'Your Personal\nFinance Companion',
    subtitle: 'Track income, expenses, and reach your savings goals.',
  ),
  _OnboardingSlide(
    title: 'Manage Your Shop\n& Udhaar Easily',
    subtitle:
        'Keep daily sales, purchases, and customer credit cleanly separated from household money.',
  ),
  _OnboardingSlide(
    title: 'Speak in Nepali\nor English Naturally',
    subtitle:
        'Record sales or check expenses hands-free with Hisab Sathi AI voice confirmation.',
  ),
  _OnboardingSlide(
    title: 'Accurate, Secure\n& Offline Ready',
    subtitle:
        'Record transactions anywhere in Nepal and sync reliably whenever you are online.',
  ),
];

/// Four-step onboarding carousel matching the reference design system.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _nextOrFinish() {
    if (_currentPage < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      _goToAuth();
    }
  }

  void _goToAuth() {
    Navigator.of(context).pushReplacementNamed(AppRoutes.auth);
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _currentPage == _slides.length - 1;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.pagePadding,
            vertical: AppSpacing.md,
          ),
          child: Column(
            children: [
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (index) =>
                      setState(() => _currentPage = index),
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: OnboardingIllustration(slideIndex: index),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          slide.title,
                          textAlign: TextAlign.center,
                          style: AppTypography.headlineLarge.copyWith(
                            fontSize: 25,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            slide.subtitle,
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(
                              fontSize: 14.5,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              // Four pagination dots matching reference
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(_slides.length, (index) {
                  final active = index == _currentPage;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 20 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: active
                          ? AppColors.forestGreen
                          : AppColors.borderLight,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 24),
              HisabPrimaryButton(
                label: isLast ? 'Get Started' : 'Next',
                trailingIcon: Icons.arrow_forward_rounded,
                onPressed: _nextOrFinish,
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: _goToAuth,
                child: Text(
                  'Skip',
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.textPrimary,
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
