# Sales, Purchase & Return Logic

## 1. Document Types & Numbering
Implemented in `DriftInvoiceAndPaymentRepository` (`lib/features/business/data/drift_invoice_and_payment_repository.dart`):
- **Sales Invoice (`sale`)**: Prefix `INV-0001`, `INV-0002`, ...
- **Purchase Bill (`purchase`)**: Prefix `PUR-0001`, `PUR-0002`, ...
- **Sales Return (`sales_return`)**: Prefix `SRN-0001`, `SRN-0002`, ...
- **Purchase Return (`purchase_return`)**: Prefix `PRN-0001`, `PRN-0002`, ...

Sequential uniqueness is enforced by `{workspaceId, invoiceNumber}` and duplicate submissions are rejected via `{workspaceId, idempotencyKey}` (`DuplicateOperationException`).

## 2. Exact Integer Paisa Tax & Total Calculation
- Line net base: `quantity * unitPricePaisa - discountPaisa`
- Invoice discount is proportionally allocated across taxable and non-taxable items before tax calculation.
- Basis-point tax calculation (`taxRateBasisPoints`, e.g. `1300 = 13.00%`):
  - **Tax-exclusive:** `tax = (taxableBase * bps + 5000) ~/ 10000`, `grandTotal = afterDiscountBase + tax`.
  - **Tax-inclusive:** `tax = (taxableBase * bps + ((10000 + bps) ~/ 2)) ~/ (10000 + bps)`, `grandTotal = afterDiscountBase`.

## 3. Payment Modes & Status Transitions
- `saveAsDraft: true` creates status `draft` with zero inventory or journal impact until confirmed via `confirmDraftInvoice` or cancelled via `cancelDraftInvoice`.
- Posted invoices require a linked Customer (for sales/sales returns) or Supplier (for purchases/purchase returns) whenever `outstandingAmountPaisa > 0`.
- Statuses: `draft`, `unpaid`, `partially_paid`, `paid`, `overdue` (computed when `dueAt < now` and `outstandingAmountPaisa > 0`), `cancelled`, `reversed`.

## 4. Atomic Multi-Record Posting
When confirming or posting an invoice, a single SQLite `transaction` atomically performs:
1. Inserts `Invoices` and `InvoiceItems` rows (preserving `costPriceAtSalePaisa`).
2. Updates `Inventory` quantities & Weighted Average Cost (`weightedAvgCostPaisa`) and writes `StockMovements`.
3. Updates `Customers.receivableBalancePaisa` or `Suppliers.payableBalancePaisa`.
4. Inserts any initial `Payments` record and updates the chosen payment `Accounts.currentBalancePaisa`.
5. Posts balanced double-entry `JournalEntries` + `JournalLines` (`totalDebits == totalCredits`).
6. Writes `AuditLogs` and `SyncQueue` outbox entries.
