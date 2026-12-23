# Hisab Sathi — Verified Cloud Backup & New-Device Restore

Implemented in [BackupAndDocumentSyncService](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/backup_and_document_sync_service.dart).

## 1. Verified Cloud Backup (`performVerifiedBackup`)
Backup never reports `"completed"` merely because records sit in the local queue:
1. Inserts a local `backup_records` entry with `status = 'pending'`.
2. Syncs the workspace row, drains pending outbox items (`syncWorkspace`), pushes any baseline non-outboxed `accounts` / `categories` (`pushWorkspaceBaselineRecords`), and uploads pending private documents (`hisab-private-documents`).
3. Queries Supabase directly (`selectRows` for `accounts`, `transactions`, `invoices`) to verify server persisted counts match or exceed local counts. If verification fails or any conflict/failure remains, throws `BackupRestoreException` and marks local backup `status = 'failed'`.
4. Computes a deterministic SHA-256 verification digest across verified server counts, writes `backup_snapshots` to PostgreSQL, and updates local `backup_records.status = 'completed'`.

## 2. New-Device Restore & Integrity Checks (`restoreCloudWorkspace`)
1. `discoverCloudWorkspaces()` queries authorized remote `workspaces`.
2. **Unsynchronised Data Guard:** Checks `countUnsyncedLocalChanges(workspaceId)`. If pending local changes exist, UI requires explicit user confirmation (`Merge & Restore`) before proceeding.
3. Downloads relational tables in strict FK order (`accounts -> categories -> customers -> suppliers -> products -> inventory -> invoices -> invoice_items -> payments -> transactions -> journal_entries -> journal_lines -> stock_movements -> documents`) and downloads private document binaries from `hisab-private-documents`.
4. **Integrity Validation (`RestoreValidationReport`):**
   - Verifies local row counts after restore.
   - Verifies every restored `journal_entry` satisfies `SUM(debit_amount_paisa) == SUM(credit_amount_paisa)`.
   - Reports exact warnings if any document or ledger integrity check fails.
