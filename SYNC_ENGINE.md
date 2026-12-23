# Hisab Sathi — Bidirectional Synchronisation Engine

Implemented in [CloudSyncEngine](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_sync_engine.dart).

## 1. Transactional Outbox (`sync_queue`)
- Financial services commit domain changes (`transactions`, `invoices`, `payments`, `journal_entries`, etc.) and enqueue a corresponding `sync_queue` event inside the **same SQLite database transaction**.
- Every queued item carries a stable `idempotency_key`, `revision`, and JSON snapshot.

## 2. Two-Phase Incremental Sync (`syncWorkspace`)
1. **Preflight:** Checks connectivity (`checkIsOnline()`), Supabase config presence, valid/refreshed JWT session, and confirms the current device in `device_registry` is not `revoked`.
2. **Phase A — Ordered Outbox Push:**
   - Fetches pending/due `sync_queue` rows up to `batchLimit`.
   - Reads full local relational row (`_loadFullLocalRowForCloud`).
   - Checks remote revision before upsert; flags divergence cleanly instead of overwriting.
   - Upserts row into Supabase PostgreSQL and writes idempotent audit trail row in `sync_events`.
   - On network/server error, calls `markRetryFailed` with linear/backoff delay (`nextAttemptAt`) and **retains** the queued item for safe retry.
3. **Phase B — Cursor-Based Incremental Pull:**
   - Reads latest `last_synced_at` cursor from `sync_metadata`.
   - Fetches changed rows in dependency order (`accounts -> categories -> customers -> suppliers -> products -> inventory -> invoices -> invoice_items -> payments -> transactions -> journal_entries -> journal_lines`).
   - Applies remote updates into SQLite (`applyRemoteRowLocally`) without triggering echo outbox writes.
   - Deduplicates any entity already flagged as conflicted during Phase A (`skipConflictEntityIds`).

## 3. Connectivity Recovery
`startAutoSyncListener` subscribes to `connectivity_plus` changes and automatically drains pending workspace queues when network connectivity returns.
