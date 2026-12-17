# Hisab Sathi — Project Status

**Last Updated:** 2026-12-16
**Current Phase:** Phase 1 (Visual Design System, Project Foundation & Core Entry/Dashboard UI) — **Completed, Pending User Approval for Phase 2**

---

## Phase Progress Tracker

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 1** | UI reference analysis, design system tokens, Flutter project structure, Splash, Onboarding, Auth (Login/Register), Main Dashboard UI with sample NPR data | **Done** |
| **Phase 2** | Supabase project schema, PostgreSQL migrations, Row Level Security (RLS), Workspace isolation, Auth integration, SQLite/Drift offline sync foundation | Pending |
| **Phase 3** | Personal Finance module (Add Income/Expense, History, Details, Categories, Budgets, Savings Goals, Recurring Bills, Personal Reports) | Pending |
| **Phase 4** | Business Accounting module (Double-entry ledger, Sales/Purchases, Customers, Suppliers, Udhaar & partial payments, Inventory, Invoices, Business Reports) | Pending |
| **Phase 5** | Hisab Sathi AI (Nepali/English speech-to-text, structured LLM extraction, mandatory confirmation preview, DB-grounded Q&A, OCR receipts, FCM notifications) | Pending |

---

## Implemented in Phase 1

- **Design System (`lib/core/theme/`):**
  - `app_colors.dart`: Forest green (`#14593E` / `#0D422C`), warm parchment (`#FAF8F4`), semantic income emerald (`#187A4E`), expense coral (`#CF3131`), alert blush (`#FCE9E9`), and Himalayan silhouette tokens.
  - `app_typography.dart`: Tabular-figure numeric styles and clean text hierarchy.
  - `app_spacing.dart` & `app_theme.dart`: Consistent 16/20/22/30px radii, shadows, input decoration, and pill button styling.
- **Exact Money Utility (`lib/core/utils/npr_formatter.dart`):**
  - Integer `paisa` (`1 NPR = 100 paisa`) formatting with South Asian/Nepali lakh-crore comma grouping (`रू 1,25,450`) and zero floating-point arithmetic.
- **Reusable Brand & Shell Components (`lib/shared/widgets/`):**
  - `HisabLogo`: Custom-painted 4-bar ascending chart + curved arrow + dual leaves.
  - `HimalayanBackdrop`: Custom-painted Himalayan peaks and Nepali pagoda silhouettes.
  - `HisabPrimaryButton`, `HisabSegmentedToggle`, `HisabSocialButton`, `GoogleGMark`.
  - `HisabBottomNav`: Persistent 5-slot navigation bar (`Home`, `Business`, center elevated Voice AI mic FAB, `Reports`, `Profile`).
- **Phase 1 Screens:**
  - `SplashScreen` (`lib/features/splash/presentation/splash_screen.dart`)
  - `OnboardingScreen` (`lib/features/onboarding/presentation/onboarding_screen.dart`)
  - `AuthScreen` (`lib/features/auth/presentation/auth_screen.dart`)
  - `MainShellScreen` & `HomeDashboardScreen` (`lib/features/dashboard/presentation/`) with realistic Nepal sample data (`SampleDashboardData`).
- **Verification:**
  - `flutter analyze` and `flutter test` executed against unit & widget tests in `test/widget_test.dart`.

---

## Remaining Work (Phases 2–5)

- **19 remaining UI screens** (Language Selection, Personal Finance Dashboard, Business Dashboard, AI Voice Assistant, Add Income, Add Expense, Transaction History, Transaction Details, Budgets, Savings Goals, Customers, Suppliers, Udhaar Management, Sales & Purchases, Inventory, Invoices, Reports & Analytics, Notifications, Profile & Settings).
- **Backend & Database:** Supabase Auth, PostgreSQL migrations, RLS policies, Edge Functions, idempotency keys, double-entry ledger engine, and SQLite/Drift offline sync.
- **AI & Voice:** Nepali/English STT/TTS, structured transaction extraction with mandatory user confirmation, grounded financial Q&A, and receipt OCR.
