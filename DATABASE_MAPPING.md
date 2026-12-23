# Hisab Sathi — Local SQLite to Cloud PostgreSQL Database Mapping

## Schema Parity (`SQLite v4` <-> `PostgreSQL`)
All primary keys remain client-generated UUID `TEXT` (SQLite) / `UUID` (PostgreSQL). Monetary amounts remain integer paisa (`INTEGER` in SQLite -> `BIGINT` in PostgreSQL).

| Domain | SQLite Table (Drift v4) | PostgreSQL Table | Key Cloud Mapping Adjustments |
| :--- | :--- | :--- | :--- |
| **Identity** | `user_profiles` | `user_profiles` | Maps `auth_user_id` (`UUID`, unique to `auth.users`), adds `avatar_url`, `account_status`, `last_login_at`. |
| **Identity** | `workspaces` | `workspaces` | `owner_user_id -> user_profiles(id)`, `revision INTEGER`, `sync_status TEXT`, `deleted_at TIMESTAMPTZ`. |
| **Identity** | `workspace_members` | `workspace_members` | `role CHECK (owner, admin, accountant, staff, viewer)`, unique `(workspace_id, user_id)`. |
| **Identity** | `workspace_settings` | `workspace_settings` | Maps workspace tax/PAN/VAT & currency config per workspace. |
| **Identity** | `workspace_invitations` (v4) | `workspace_invitations` | Stores SHA-256 `token_hash`, `role`, `status`, `expires_at` for single-use invites. |
| **Personal** | `accounts`, `categories`, `transactions`, `budgets`, `savings_goals`, `recurring_transactions` | Identical names | Boolean flags stored as native `BOOLEAN`; timestamps as `TIMESTAMPTZ`; money as `BIGINT`. |
| **Business** | `customers`, `suppliers`, `products`, `inventory`, `stock_movements`, `invoices`, `invoice_items`, `payments` | Identical names | Unique indexes on `(workspace_id, idempotency_key)` prevent duplicate invoices/payments across sync retries. |
| **Accounting** | `journal_entries`, `journal_lines`, `audit_logs` | Identical names | Trigger `prevent_posted_financial_delete` blocks hard deletion of posted ledger rows in cloud DB. |
| **Sync & Docs** | `device_registry`, `sync_metadata`, `documents`, `backup_records` (v4) | `device_registry`, `sync_metadata`, `sync_events`, `documents`, `backup_snapshots` | `documents` adds `cloud_storage_path` and `cloud_uploaded_at`; `sync_events` enforces unique `idempotency_key`. |

## Non-Destructive Local Migration (`v3 -> v4`)
Implemented in [app_database.dart](file:///d:/HIsab%20Sathi%20App/lib/core/database/app_database.dart) (`from < 4`):
1. Adds `avatar_url`, `account_status`, `last_login_at` to `user_profiles`.
2. Adds `app_version`, `status`, `last_sync_at` to `device_registry`.
3. Adds `cloud_storage_path`, `cloud_uploaded_at` to `documents`.
4. Creates `backup_records` and `workspace_invitations` tables.
