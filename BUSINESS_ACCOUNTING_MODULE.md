# Hisab Sathi — Business Accounting Module (Karobar AI)

## 1. Overview
Phase 4 delivers the offline-first **Business Accounting (Karobar AI)** module for **Hisab Sathi**, built on Flutter + Dart + SQLite + Drift ORM (`schemaVersion = 3`) with SQLCipher encryption and strict workspace-level isolation.

Every business workspace operates independently from Personal Finance workspaces and from other business workspaces owned by the same user.

## 2. Visual Identity & UI Screens
All screens follow the Hisab Sathi design system (`AppColors`, `AppSpacing`, `AppTypography`, `NprFormatter`):
- **Forest Green:** `#14593E` / `#174F3D` (`AppColors.forestGreen`)
- **Warm Ivory:** `#FAF8F4` (`AppColors.scaffoldBackground`)
- **Charcoal Text:** `#17201C` (`AppColors.textPrimary`)
- **Muted Red Expenses/Overdue:** `#CF3131` (`AppColors.expenseRed`)

### Implemented Screens (`lib/features/business/presentation/screens/`)
1. `BusinessDashboardScreen` (`business_dashboard_screen.dart`) — Real-time overview hero card, date filters (Today, This Week, This Month, This Year, Custom), KPI tiles (Customers, Suppliers, Udhaar Due, Stock Alert), cash/profit summary, quick actions, monthly sales/costs bar chart, low-stock alerts, and recent activity.
2. Business Workspace Selector & Creation Sheet (inside `business_dashboard_screen.dart`) — Switch between multiple business workspaces or create a new business with optional opening cash capital.
3. `CustomersScreen` & `_CustomerFormSheet` (`customers_screen.dart`) — Search, filter by Udhaar due, archive toggle, add/edit customer.
4. `CustomerProfileScreen` (`customers_screen.dart`) — Full customer ledger, totals, and direct payment receipt recording.
5. `SuppliersScreen` & `_SupplierFormSheet` (`suppliers_screen.dart`) — Search, filter payables, archive toggle, add/edit supplier.
6. `SupplierProfileScreen` (`suppliers_screen.dart`) — Supplier ledger, totals, and direct payment recording.
7. `InvoicesScreen` (`invoices_screen.dart`) — Sales, Purchases, Sales Returns, and Purchase Returns with search and status filters.
8. `CreateInvoiceScreen` (`invoices_screen.dart`) — Multi-line invoice/bill/return builder with cash, partial, credit, draft, discount, and configurable tax support.
9. `InvoiceDetailScreen` (`invoices_screen.dart`) — Full invoice preview, PDF print/share (`InvoicePdfService`), draft confirmation/cancellation, payment settlement, and return creation.
10. `UdhaarScreen` (`udhaar_screen.dart`) — Dedicated receivables/payables tracker, overdue filter, and quick partial/full settlements.
11. `InventoryScreen` & `StockMovementHistoryScreen` (`inventory_screen.dart`) — Inventory valuation banner (WAC), low/out-of-stock alerts, product CRUD, manual stock adjustment with reason & audit logs, and chronological movement history.
12. `BusinessExpensesScreen` (`business_expenses_and_payments_screen.dart`) — 10 default Nepali business expense categories, date/search filters, and private receipt attachments.
13. `PaymentsScreen` (`business_expenses_and_payments_screen.dart`) — Central inbound/outbound payment ledger.
14. `BusinessReportsScreen` (`business_reports_and_settings_screen.dart`) — 12 accounting and operational reports + PDF export/share.
15. `BusinessSettingsScreen` (`business_reports_and_settings_screen.dart`) — Business profile, PAN/VAT, configurable tax rates, tax-inclusive default toggle, and negative-stock safeguard toggle.

## 3. Repository & Provider Architecture
- Domain models: `lib/features/business/domain/business_models.dart`
- Repository interfaces: `lib/features/business/domain/business_repositories.dart`
- Drift implementations (`lib/features/business/data/`):
  - `DriftBusinessSettingsRepository`
  - `DriftCustomerRepository`, `DriftSupplierRepository`
  - `DriftInventoryRepository`
  - `DriftInvoiceAndPaymentRepository`
  - `DriftBusinessReportRepository`
- PDF Service: `lib/features/business/services/invoice_pdf_service.dart`
- Riverpod wiring: `lib/core/providers/app_providers.dart`
