# Hisab Sathi — Technical Architecture

## 1. Overview

Hisab Sathi is a Nepal-focused financial companion combining **Personal Finance**, **Small-Business Double-Entry Accounting**, and a **Nepali/English Voice AI Assistant** under a unified visual system.

- **Tagline:** "Speak naturally. Record accurately. Understand your money."
- **Primary Currency:** NPR (Nepalese Rupees), stored internally as integer `paisa` (`1 NPR = 100 paisa`).
- **Architecture Style:** Feature-first Clean Architecture (`presentation` / `domain` / `data`) backed by Riverpod state management.

---

## 2. Proposed Complete Screen Map (23 Screens)

### Entry & Onboarding Flow
1. **Splash Screen** — Brand emblem, 3-line tagline, Himalayan pagoda backdrop *(Phase 1)*
2. **Onboarding** — 4-slide companion walkthrough *(Phase 1)*
3. **Login & Registration** — Segmented Login/Register pill, email/phone auth, social auth *(Phase 1)*
4. **Language Selection** — Nepali (`नेपाली`) / English preference selector *(Phase 2/3)*

### Core Shell & Dashboards
5. **Main Dashboard (Home)** — Hero balance card, budget alert, quick actions, recent transactions *(Phase 1)*
6. **Personal Finance Dashboard** — Dedicated household cashflow & category overview *(Phase 3)*
7. **Business Dashboard** — Business overview card, Sales/Purchases split, Customers/Suppliers/Udhaar/Stock KPIs *(Phase 4)*
8. **AI Voice Assistant** — Dark emerald conversational UI, Nepali/English toggle, structured confirmation preview *(Phase 5)*

### Personal Finance Modules
9. **Add Income** — Soft green hero amount card, category chips, date, description *(Phase 3)*
10. **Add Expense** — Soft coral hero amount card, category chips, date, description, receipt upload *(Phase 3)*
11. **Transaction History** — Search bar, `All | Income | Expense` filters, grouped ledger list *(Phase 3)*
12. **Transaction Details** — Metadata, receipt viewer, reversal/void audit action *(Phase 3)*
13. **Budgets** — Monthly category limits & threshold alerts *(Phase 3)*
14. **Savings Goals** — Target progress tracking *(Phase 3)*

### Business Accounting Modules
15. **Customers** — Directory & receivable summary *(Phase 4)*
16. **Suppliers** — Directory & payable summary *(Phase 4)*
17. **Udhaar Management** — Credit balances, partial payments, reminders *(Phase 4)*
18. **Sales & Purchases** — Daily cash/credit sales and supplier purchases *(Phase 4)*
19. **Inventory** — Stock quantities & low-stock alerts *(Phase 4)*
20. **Invoices** — GST/VAT-ready or standard Nepali business invoice generation & PDF export *(Phase 4)*

### Analytics, Alerts & Account
21. **Reports & Analytics** — `Personal | Business` toggle, donut chart, monthly/yearly trends, export *(Phase 3/4)*
22. **Notifications** — Budget alerts, utility reminders, stock warnings *(Phase 3/5)*
23. **Profile & Settings** — Workspace switcher, language, security, privacy, logout *(Phase 2/3)*

---

## 3. Folder Structure

```text
lib/
├── main.dart
├── app/
│   ├── hisab_sathi_app.dart
│   └── router.dart
├── core/
│   ├── theme/
│   │   ├── app_colors.dart
│   │   ├── app_spacing.dart
│   │   ├── app_theme.dart
│   │   └── app_typography.dart
│   └── utils/
│       └── npr_formatter.dart
├── shared/
│   └── widgets/
│       ├── himalayan_backdrop.dart
│       ├── hisab_bottom_nav.dart
│       ├── hisab_buttons.dart
│       └── hisab_logo.dart
└── features/
    ├── splash/presentation/
    ├── onboarding/presentation/
    ├── auth/presentation/
    └── dashboard/
        ├── data/
        ├── domain/
        └── presentation/
```

---

## 4. Mandatory Accounting & Security Guardrails (For Phases 2–5)

1. **Integer Money Representation:** All amounts stored in `BIGINT` paisa (`100 paisa = 1 NPR`); no `double`/`float` arithmetic.
2. **Double-Entry Business Ledger:** Every posted journal entry enforces `SUM(debits) == SUM(credits)` atomically at the PostgreSQL transaction/constraint layer.
3. **Immutable Audit Trail:** Posted records are never silently mutated or deleted; corrections create explicit reversal entries.
4. **Workspace Isolation:** Personal (`household`) and Business (`business`) workspaces are strictly separated via `workspace_id` and PostgreSQL Row Level Security (RLS).
5. **Idempotency:** Offline-queued mutations carry client-generated UUID idempotency keys to prevent duplicate posting during sync retries.
6. **Human-in-the-Loop AI:** Voice/chat AI outputs structured previews only; financial records are posted solely after explicit user confirmation.
7. **Privacy:** Voice audio is processed ephemerally and not retained by default; banking PINs/passwords are never collected or stored.
