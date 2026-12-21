# Customer & Supplier Ledger Logic

## 1. Data Model
- **Customers (`customers` table):** `id`, `workspaceId`, `name`, `phone`, `address`, `email`, `openingBalancePaisa`, `receivableBalancePaisa`, `creditLimitPaisa`, `isArchived`, `notes`, sync & audit columns.
- **Suppliers (`suppliers` table):** `id`, `workspaceId`, `name`, `phone`, `address`, `email`, `openingBalancePaisa`, `payableBalancePaisa`, `isArchived`, `notes`, sync & audit columns.
- All monetary values are stored as exact integer `paisa` (`1 NPR = 100 paisa`).

## 2. Opening Balance Integrity
When a customer or supplier is created with a non-zero `openingBalancePaisa`:
- Customer opening receivable initializes `receivableBalancePaisa = openingBalancePaisa`.
- Supplier opening payable initializes `payableBalancePaisa = openingBalancePaisa`.
- Opening balance edits on existing records do not silently overwrite posted transaction balances; balance adjustments occur only through posted invoices, returns, or payments.

## 3. Ledger Construction (`DriftCustomerRepository.getCustomerLedger` / `DriftSupplierRepository.getSupplierLedger`)
Each party profile aggregates chronologically ordered `PartyLedgerItem` entries:
1. **Opening Balance** (if `openingBalancePaisa > 0`).
2. **Sales Invoices / Purchase Bills** (non-draft, non-cancelled): increases customer receivable or supplier payable by `totalAmountPaisa`.
3. **Sales Returns / Purchase Returns** (non-draft, non-cancelled): reduces receivable or payable for credit-note portion (`outstandingAmountPaisa`).
4. **Payments Received / Payments Made**: reduces outstanding balance by `amountPaisa`.

Running balances are computed step-by-step in exact integer paisa (`runningBalancePaisa`).

## 4. Workspace Isolation & Archiving
- Every query filters strictly by `workspaceId` and `deletedAt IS NULL`.
- Invoice and payment mutations verify party ownership inside the database transaction, throwing `WorkspaceIsolationException` on cross-workspace IDs.
- Archiving sets `isArchived = true` without erasing ledger history.
