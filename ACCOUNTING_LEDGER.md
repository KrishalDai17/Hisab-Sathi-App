# Accounting Ledger & Double-Entry Rules

## 1. Chart of Accounts (Auto-Provisioned per Business Workspace)
Provisioned idempotently by `DriftBusinessSettingsRepository.ensureBusinessWorkspaceProvisioned`:

| Code | Account Name | Kind | System Account |
|---|---|---|---|
| `1101` | Shop Cash Drawer | `cash` | No (Selectable payment account) |
| `1102` | Business Bank Account | `bank` | No (Selectable payment account) |
| `1103` | Digital Wallet (eSewa/Khalti) | `wallet` | No (Selectable payment account) |
| `1200` | Accounts Receivable (Udhaar) | `asset` | Yes |
| `1300` | Inventory Asset | `asset` | Yes |
| `2100` | Accounts Payable | `liability` | Yes |
| `2200` | Tax Payable (VAT/Tax) | `liability` | Yes |
| `3100` | Owner Equity / Opening Capital | `equity` | Yes |
| `4001` | Sales Revenue | `revenue` | Yes |
| `4002` | Sales Returns | `revenue` | Yes |
| `5001` | Cost of Goods Sold | `expense` | Yes |
| `5100` | Purchases / Stock Expense | `expense` | Yes |
| `5200` | Business Operating Expenses | `expense` | Yes |

## 2. Double-Entry Posting Rules
Every posted business transaction creates a `JournalEntries` record + >=2 single-sided positive `JournalLines` (`CHECK` constraint ensures each line has either `debit > 0 && credit == 0` or `credit > 0 && debit == 0`, and application + DB validation enforces `SUM(debits) == SUM(credits)`):

- **Opening Cash Capital:** Dr `1101` Shop Cash | Cr `3100` Owner Equity
- **Sales Invoice (`sale`):**
  - Dr Cash/Bank/Wallet (paid portion) + Dr `1200` Accounts Receivable (unpaid portion)
  - Cr `4001` Sales Revenue (net pre-tax) + Cr `2200` Tax Payable (if tax > 0)
  - For tracked inventory items: Dr `5001` COGS (at WAC) | Cr `1300` Inventory Asset
- **Customer Payment Receipt:** Dr Cash/Bank/Wallet | Cr `1200` Accounts Receivable
- **Purchase Bill (`purchase`):**
  - Dr `1300` Inventory Asset (tracked SKUs) / Dr `5100` Purchases (non-SKU) + Dr `2200` Tax Payable (input tax if > 0)
  - Cr Cash/Bank/Wallet (paid portion) + Cr `2100` Accounts Payable (unpaid portion)
- **Supplier Payment Made:** Dr `2100` Accounts Payable | Cr Cash/Bank/Wallet
- **Sales Return (`sales_return`):**
  - Dr `4002` Sales Returns + Dr `2200` Tax Payable (if any) | Cr Cash/Bank or `1200` Accounts Receivable
  - If restocked: Dr `1300` Inventory Asset | Cr `5001` COGS
- **Purchase Return (`purchase_return`):**
  - Dr Cash/Bank or `2100` Accounts Payable | Cr `1300` Inventory Asset / `5100` Purchases + Cr `2200` Tax Payable
- **Business Expense:** Dr `5200` Operating Expenses | Cr Selected Cash/Bank/Wallet Account

## 3. Immutability & Audit Trail
- SQLite triggers (`trg_prevent_posted_journal_mutation`, `trg_prevent_posted_journal_delete`, etc.) block silent updates or deletes on posted journal records.
- Duplicate posting and duplicate payments are blocked by unique `{workspaceId, idempotencyKey}` constraints.
