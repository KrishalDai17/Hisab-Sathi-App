# Hisab Sathi — Transaction & Balance Integrity Logic

## 1. Authoritative Balance & Accounting Method

Hisab Sathi maintains personal account balances through a **transactional ledger with atomic balance updates** inside `DriftTransactionRepository` and `DriftAccountRepository`:

* Every posted financial mutation updates `accounts.current_balance_paisa`, writes the immutable `transactions` row, inserts an `audit_logs` entry, updates `sync_metadata`, and appends a `sync_queue` outbox record within **one SQLite transaction**.
* The UI never edits `current_balance_paisa` directly.
* All values are stored and calculated in **signed 64-bit integer `paisa`** (`1 NPR = 100 paisa`).

---

## 2. Transaction State Rules

| Status | Allowed Operations | Effect on Account Balance |
| :--- | :--- | :--- |
| `draft` | Edit fields, delete (`deleteDraftTransaction`), or post (`postImmediately: true`) | **None** until posted |
| `posted` | View details, attach receipts, or record reversal (`reversePostedTransaction`) | Applied atomically (`+` income, `-` expense, `source -> dest` transfer) |
| `reversed` | Read-only audit history (hard delete & mutation blocked by repo + SQLite triggers) | Cancelled out by linked reversal record |

---

## 3. Inter-Account Transfer Rules

Implemented in `DriftAccountRepository.transferBetweenAccounts`:
1. `amountPaisa` must be `> 0`.
2. `sourceAccountId != destinationAccountId`.
3. Both accounts must exist, be unarchived, and share the **same `workspace_id`** (cross-workspace transfers throw `WorkspaceIsolationException`).
4. Source account must have `currentBalancePaisa >= amountPaisa` (insufficient funds throw `ValidationException`).
5. Atomically deducts `amountPaisa` from source, adds `amountPaisa` to destination, records a `transfer` row (`destination_account_id`, `transfer_group_id`), writes `audit_logs`, and queues an outbox event.
6. **Total workspace funds remain invariant**, and transfers are **excluded** from income and expense totals.

---

## 4. Recurring Transaction Safety

* Schedules never silently auto-post behind the user's back.
* `DriftRecurringTransactionRepository.materializeDueOccurrence` requires explicit user action (`Create Draft` or `Confirm & Post`), uses deterministic cycle idempotency keys (`rec-<recurringId>-<YYYY-MM-DD>`) to prevent duplicate entries for the same due cycle, and clamps month-end dates safely (e.g., Jan 31 → Feb 28/29).

---

## 5. Savings Goal Accounting Rule

* Savings goals are **tracking targets** (`savings_goals.saved_amount_paisa`), not separate cash accounts.
* Contributions and withdrawals update goal progress and record `audit_logs` without altering cash/bank account balances unless the user executes a separate real account transfer—preventing double-counting.
