import 'package:flutter/material.dart';

enum SampleTransactionType { income, expense }

/// Immutable Phase 1 UI model storing amounts in exact integer paisa.
class SampleTransaction {
  const SampleTransaction({
    required this.id,
    required this.title,
    required this.timestampLabel,
    required this.amountPaisa,
    required this.type,
    required this.category,
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
  });

  final String id;
  final String title;
  final String timestampLabel;
  final int amountPaisa;
  final SampleTransactionType type;
  final String category;
  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
}

class SampleDashboardSummary {
  const SampleDashboardSummary({
    required this.userName,
    required this.greeting,
    required this.totalBalancePaisa,
    required this.monthlyIncomePaisa,
    required this.monthlyExpensePaisa,
    required this.budgetUsedPercent,
    required this.unreadNotifications,
    required this.recentTransactions,
  });

  final String userName;
  final String greeting;
  final int totalBalancePaisa;
  final int monthlyIncomePaisa;
  final int monthlyExpensePaisa;
  final int budgetUsedPercent;
  final int unreadNotifications;
  final List<SampleTransaction> recentTransactions;
}
