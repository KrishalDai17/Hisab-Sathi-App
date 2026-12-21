import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';

/// Shared icon & color mapper for personal finance and business categories.
abstract final class CategoryVisualHelper {
  static IconData iconFor(String? iconName) {
    return switch (iconName) {
      'restaurant' => Icons.restaurant_rounded,
      'shopping_cart' => Icons.shopping_cart_outlined,
      'directions_bus' => Icons.directions_bus_outlined,
      'shopping_bag' => Icons.shopping_bag_outlined,
      'home' => Icons.home_outlined,
      'school' => Icons.school_outlined,
      'local_hospital' => Icons.local_hospital_outlined,
      'movie' => Icons.movie_outlined,
      'bolt' => Icons.bolt_rounded,
      'wifi' => Icons.wifi_rounded,
      'smartphone' => Icons.smartphone_rounded,
      'flight' => Icons.flight_takeoff_rounded,
      'spa' => Icons.spa_outlined,
      'wallet' => Icons.account_balance_wallet_outlined,
      'storefront' => Icons.storefront_rounded,
      'laptop' => Icons.laptop_mac_rounded,
      'trending_up' => Icons.trending_up_rounded,
      'card_giftcard' => Icons.card_giftcard_outlined,
      'payments' => Icons.payments_outlined,
      'inventory' => Icons.inventory_2_outlined,
      'swap_horiz' => Icons.swap_horiz_rounded,
      _ => Icons.category_outlined,
    };
  }

  static Color colorFromHex(String? hex, {Color fallback = AppColors.forestGreen}) {
    if (hex == null || hex.isEmpty) return fallback;
    final normalized = hex.replaceFirst('#', '');
    if (normalized.length != 6) return fallback;
    final value = int.tryParse('FF$normalized', radix: 16);
    if (value == null) return fallback;
    return Color(value);
  }

  static Color softBackgroundFor(Color color) => color.withValues(alpha: 0.12);

  /// Exact integer-rupee parser preventing floating-point rounding drift.
  static int? parseRupeesToPaisa(String raw) {
    final cleaned = raw.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return null;
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(cleaned);
    if (match == null) return null;
    final rupees = int.parse(match.group(1)!);
    final paisaStr = (match.group(2) ?? '').padRight(2, '0');
    final paisa = int.parse(paisaStr);
    return rupees * 100 + paisa;
  }

  static String formatPaisaInput(int paisa) {
    final rupees = paisa ~/ 100;
    final rem = paisa % 100;
    if (rem == 0) return '$rupees';
    return '$rupees.${rem.toString().padLeft(2, '0')}';
  }
}
