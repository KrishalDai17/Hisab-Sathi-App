# Udhaar & Credit Management (Nepali Market)

## 1. Purpose
`UdhaarScreen` (`lib/features/business/presentation/screens/udhaar_screen.dart`) and `DriftInvoiceAndPaymentRepository.getUdhaarSummary` provide dedicated receivables (**Lena / To Receive**) and payables (**Dena / To Pay**) tracking for Nepali shopkeepers and small businesses.

## 2. Features Implemented
- **Summary KPIs:** Total Customer Receivables, Overdue Receivables, Total Supplier Payables, Overdue Payables.
- **Segmented Views:**
  - **Customers:** Lists every active customer with `receivableBalancePaisa > 0`, sorted highest-first, with profile link and one-tap **Receive** settlement.
  - **Suppliers:** Lists every active supplier with `payableBalancePaisa > 0`, sorted highest-first, with one-tap **Pay** settlement.
  - **Credit Bills:** Lists unpaid and partially paid invoices with **Overdue Only** filter (`dueAt < now && outstandingAmountPaisa > 0`).
- **Partial & Full Payment Integrity:**
  - Settling against an invoice validates `0 < amount <= invoice.outstandingAmountPaisa`.
  - Updates `Invoices.paidAmountPaisa`, `Invoices.outstandingAmountPaisa`, and transitions `status` (`unpaid` -> `partially_paid` -> `paid`).
  - Updates `Customers.receivableBalancePaisa` or `Suppliers.payableBalancePaisa`, cash/bank/wallet `Accounts.currentBalancePaisa`, inserts a `Payments` record, posts a balanced `JournalEntry`, and writes `AuditLogs` + `SyncQueue` inside one SQLite transaction.
  - Outstanding balances are never reduced without a corresponding payment or posted return/credit adjustment.
