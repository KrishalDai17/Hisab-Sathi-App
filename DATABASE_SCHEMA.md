# Hisab Sathi — Local Database Schema (`schemaVersion = 2`)

## 1. Currency & Financial Conventions

* **Primary Currency:** `NPR` (Nepalese Rupees).
* **Exact Storage Type:** All monetary amounts are stored as **signed 64-bit SQLite integers (`INTEGER`) representing integer `paisa`**, where `1 NPR = 100 paisa` (e.g., `रू 1,25,450` is stored as `12545000` paisa).
* **No Floating-Point Arithmetic:** IEEE-754 `double`/`REAL` types are strictly prohibited for balances, amounts, debits, credits, budgets, and invoice totals.
* **Stable Identifiers:** Every primary key and foreign key is a client-generated UUID v4 (`TEXT`).
* **Immutability:** Posted financial records (`transactions`, `journal_entries`, `journal_lines`) are protected by both repository guards and SQLite `BEFORE DELETE` / `BEFORE UPDATE` triggers. Corrections require explicit reversal records (`reversed_transaction_id` / `reversed_entry_id`) and corresponding `audit_logs`.

---

## 2. Tables by Domain (28 Tables)

### A. Identity & Workspaces
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `user_profiles` | Local user identity & language preference (`en`/`ne`) | `id` (PK), `is_local_only`, `auth_subject_id`, `revision`, `sync_status`, `deleted_at` |
| `workspaces` | Isolated `personal` and `business` workspaces | `id` (PK), `owner_user_id` -> `user_profiles.id`, `workspace_type`, `currency_code` |
| `workspace_members` | Collaboration & role model (`owner`, `admin`, `accountant`, `viewer`) | `UNIQUE(workspace_id, user_id)` |
| `workspace_settings` | Fiscal year start (Shrawan = 4), AD/BS calendar, budget threshold, app lock | `workspace_id` (`UNIQUE` FK -> `workspaces.id`) |

### B. Personal Finance
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `accounts` | Workspace-scoped cash, bank, wallet, or chart accounts | `opening_balance_paisa`, `current_balance_paisa`, `workspace_id` FK |
| `categories` | Workspace-scoped income/expense categories (EN + NE labels) | `category_type` (`income`/`expense`/`both`), `workspace_id` FK |
| `transactions` | Income, expense, transfer, draft, posted, and reversal records | `CHECK (amount_paisa > 0)`, `notes`, `destination_account_id`, `transfer_group_id`, `UNIQUE(workspace_id, idempotency_key)`, immutability triggers |
| `budgets` | Monthly/yearly spending limits & threshold alert percentages | `CHECK (limit_paisa >= 0)`, `year`, `month`, `alert_threshold_percent` (default 80), `danger_threshold_percent` (default 100) |
| `savings_goals` | Savings targets and saved paisa progress | `target_amount_paisa`, `saved_amount_paisa` |
| `recurring_transactions` | Scheduled bills and recurring income/expenses | `frequency`, `next_due_date`, `last_generated_due_date`, `is_active` |

### C. Business Accounting
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `customers` | Customer directory & Udhaar receivable balances | `opening_balance_paisa`, `receivable_balance_paisa` |
| `suppliers` | Supplier directory & payable balances | `opening_balance_paisa`, `payable_balance_paisa` |
| `products` | SKU, unit, cost/selling prices in paisa, reorder levels | `cost_price_paisa`, `selling_price_paisa` |
| `inventory` | Current stock quantity per product per workspace | `UNIQUE(workspace_id, product_id)` |
| `stock_movements` | Append-only stock in/out/adjustment ledger | `movement_type`, `quantity_delta`, `reference_id` |
| `invoices` | Sales and purchase headers with paid & outstanding paisa | `UNIQUE(workspace_id, invoice_number)`, `UNIQUE(workspace_id, idempotency_key)` |
| `invoice_items` | Line items linked to `invoices` and optional `products` | `quantity`, `unit_price_paisa`, `line_total_paisa` |
| `payments` | Inbound/outbound cash & partial Udhaar settlements | `CHECK (amount_paisa > 0)`, `UNIQUE(workspace_id, idempotency_key)` |

### D. Double-Entry Accounting & Audit
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `journal_entries` | Atomic double-entry headers (`draft`, `posted`, `reversed`) | `UNIQUE(workspace_id, idempotency_key)`, immutability trigger |
| `journal_lines` | Balanced debit/credit lines referencing `accounts` | `CHECK` enforcing single-sided positive debit OR credit, append-only triggers |
| `audit_logs` | Immutable action log (`create`, `update`, `post`, `reverse`) | `entity_type`, `entity_id`, `previous_summary`, `new_summary` |

### E. AI Assistant
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `voice_sessions` | Ephemeral Nepali/English conversational session metadata | `language_code`, `started_at`, `ended_at` |
| `ai_requests` | Transcript & detected intent | `session_id` -> `voice_sessions.id` |
| `ai_action_drafts` | Structured action previews awaiting explicit user confirmation | `confirmation_status` (`pending_confirmation` \| `confirmed` \| `rejected`) |

### F. Synchronisation & Documents
| Table | Purpose | Key Constraints & Columns |
| :--- | :--- | :--- |
| `sync_queue` | Transactional outbox populated atomically with financial writes | `idempotency_key` (`UNIQUE`), `retry_count`, `next_attempt_at` |
| `sync_metadata` | Per-record revision & conflict state tracking | `UNIQUE(workspace_id, entity_type, entity_id)`, `conflict_state` |
| `device_registry` | Registered local device metadata for sync attribution | `user_id` -> `user_profiles.id` |
| `documents` | App-private receipt/bill metadata + SHA-256 verification hash | `local_private_path`, `sha256_checksum`, `size_bytes` |

---

## 3. Core Relationships & Sync Columns

Every synchronisable domain table includes:
* `id` (`TEXT` UUID v4 PK)
* `workspace_id` (strict tenant/workspace boundary)
* `created_at`, `updated_at` (`INTEGER` UTC epoch seconds via Drift)
* `revision` (`INTEGER` monotonically incremented on valid edits/reversals)
* `sync_status` (`pending` | `synced` | `conflict` | `failed`)
* `deleted_at` (`INTEGER` nullable UTC timestamp for soft deletes where permitted)
