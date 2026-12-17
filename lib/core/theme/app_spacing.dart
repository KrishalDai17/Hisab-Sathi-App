import 'package:flutter/material.dart';
import 'app_colors.dart';

/// Spacing, radius, and elevation constants for consistent layout geometry.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;

  static const double pagePadding = 20;
  static const double sectionGap = 20;
  static const double cardPadding = 16;
  static const double heroPadding = 20;

  static const double radiusSm = 12;
  static const double radiusMd = 16;
  static const double radiusLg = 22;
  static const double radiusPill = 30;

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: AppColors.textPrimary.withValues(alpha: 0.04),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get heroShadow => [
        BoxShadow(
          color: AppColors.forestGreenDark.withValues(alpha: 0.22),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ];
}
