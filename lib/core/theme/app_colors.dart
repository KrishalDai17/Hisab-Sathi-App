import 'package:flutter/material.dart';

/// Color tokens extracted from the Hisab Sathi visual reference.
///
/// The palette pairs warm parchment neutrals with deep Himalayan forest greens
/// and semantic coral/emerald accents for income, expense, and budget alerts.
abstract final class AppColors {
  // Brand Greens
  static const Color forestGreen = Color(0xFF14593E);
  static const Color forestGreenDark = Color(0xFF0D422C);
  static const Color forestGreenLight = Color(0xFF1D7350);
  static const Color leafGreen = Color(0xFF339652);
  static const Color mintTint = Color(0xFFEAF3EE);
  static const Color mintBorder = Color(0xFFD2E4DA);
  static const Color mintText = Color(0xFFD4E6DC);

  // Surfaces & Neutrals
  static const Color scaffoldBackground = Color(0xFFFAF8F4);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color surfaceSubtle = Color(0xFFF2F3F0);
  static const Color segmentTrack = Color(0xFFECEEEB);
  static const Color borderLight = Color(0xFFE3E7E3);
  static const Color divider = Color(0xFFECEFEA);

  // Typography Neutrals
  static const Color textPrimary = Color(0xFF17201C);
  static const Color textSecondary = Color(0xFF636E69);
  static const Color textMuted = Color(0xFF8C9691);

  // Semantic Finance Colors
  static const Color incomeGreen = Color(0xFF187A4E);
  static const Color incomeIconBg = Color(0xFFE3F4EC);
  static const Color incomeArrowBright = Color(0xFF4ADE80);

  static const Color expenseRed = Color(0xFFCF3131);
  static const Color expenseIconBg = Color(0xFFFDEAEA);
  static const Color expenseArrowBright = Color(0xFFF87171);

  static const Color alertBackground = Color(0xFFFCE9E9);
  static const Color alertBorder = Color(0xFFF6CACA);
  static const Color alertText = Color(0xFF3B1A1A);
  static const Color alertBodyText = Color(0xFF633A3A);

  static const Color warningAmber = Color(0xFFE09112);
  static const Color warningBg = Color(0xFFFEF4E2);

  static const Color infoBlue = Color(0xFF2563EB);
  static const Color infoBg = Color(0xFFEAF1FD);

  // Dark AI Surface (used in Voice AI preview / future screen)
  static const Color aiBackgroundTop = Color(0xFF0E3B2B);
  static const Color aiBackgroundBottom = Color(0xFF061B13);

  // Mountain & Pagoda Silhouette Tones
  static const Color mountainFar = Color(0xFFD5E4DC);
  static const Color mountainMid = Color(0xFFA7C6B7);
  static const Color mountainNear = Color(0xFF5D8F7B);
  static const Color pagodaSilhouette = Color(0xFF1B4F3B);
}
