# Hisab Sathi — Phase 3: Personal Finance Module

## 1. Overview

The Personal Finance module runs **100% offline-first** on top of Drift ORM + SQLCipher SQLite (`schemaVersion = 2`) with strict workspace isolation and integer `paisa` (`1 NPR = 100 paisa`) arithmetic.

---

## 2. Implemented Features & Screens

1. **Personal Finance Dashboard** ([home_dashboard_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/dashboard/presentation/home_dashboard_screen.dart))
   * Displays live total balance, period income & expenses, conditional budget warning banner, date-period selector (`Today`, `This Week`, `This Month`, `This Year`, `Custom`), quick actions, personal module shortcuts, recent transactions, horizontal account balances, top expense category bars, and active savings goal progress.
   * Backed by reactive Drift `watch*` streams (`workspaceTxStreamProvider`, `workspaceAccountsStreamProvider`, `workspaceGoalsStreamProvider`, `workspaceRecurringStreamProvider`).
2. **Income & Expense Entry / Draft Editor** ([transaction_form_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/transaction_form_screen.dart))
   * Preserves the Phase 1 soft coral (`Add Expense`) and soft emerald (`Add Income`) hero card aesthetic.
   * Seeds **7 default income categories** and **14 default expense categories** in English and Nepali (`DriftCategoryRepository.defaultPersonalCategories`) plus custom category creation.
   * Supports `Save as Draft`, `Save Income/Expense`, `Edit Draft`, `Delete Draft`, notes, date selection, and private receipt attachments.
3. **Accounts & Inter-Account Transfers** ([accounts_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/accounts_screen.dart))
   * Supports `Cash`, `Bank Account`, `Digital Wallet`, and `Other` accounts in NPR, account editing, archiving, per-account history, and atomic transfers.
4. **Budgets** ([budgets_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/budgets_screen.dart))
   * Overall monthly and category-specific budgets with previous/next month navigation and Normal / Warning / Exceeded health indicators.
5. **Savings Goals** ([savings_goals_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/savings_goals_screen.dart))
   * Active and Completed goal views, contributions, withdrawals/adjustments with `audit_logs` history, and zero cash double-counting.
6. **Recurring Transactions** ([recurring_transactions_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/recurring_transactions_screen.dart))
   * Daily, Weekly, Monthly, and Yearly schedules with pause/resume/edit/cancel and explicit user-confirmed draft or posting (`Confirm & Post` / `Create Draft`).
7. **Transaction History & Details** ([transaction_history_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/transaction_history_screen.dart), [transaction_detail_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/transaction_detail_screen.dart))
   * Paginated filtering by type (`All`, `Income`, `Expense`, `Transfer`), date period, category, account, search query, sort order, receipt viewer, audit trail, and reversal action.
8. **Financial Reports** ([reports_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/reports_screen.dart))
   * Custom-painted Donut chart (`Income`, `Expense`, `Savings`), trend bar chart, category-wise expenses, income sources, account balances, and budget performance.
9. **Private Receipt Storage** ([drift_document_and_report_repositories.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/data/drift_document_and_report_repositories.dart))
   * Saves image and PDF receipts into app-private storage (`hisab_sathi_receipts/<workspace_id>/`) with SHA-256 checksums in `documents`, handling missing files gracefully.
