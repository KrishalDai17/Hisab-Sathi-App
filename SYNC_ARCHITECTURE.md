# Hisab Sathi — Future Cloud Synchronisation Readiness

> **Phase 2 Scope Note:** Actual cloud networking and Supabase sync are intentionally **not** implemented in Phase 2. This document defines the local outbox, conflict-preservation model, and future Supabase/PostgreSQL contract.

---

## 1. Transactional Outbox Pattern

Every local financial write commits atomically with an outbox entry in `sync_queue`:
* `id`: UUID v4 event identifier.
* `workspace_id`: Target workspace boundary.
* `entity_type` & `entity_id`: Synchronisable entity reference.
* `operation`: `insert`, `update`, `reverse`, or `soft_delete`.
* `payload_json`: Canonical snapshot payload in integer `paisa`.
* `idempotency_key`: Globally unique key (`UNIQUE` constraint) so network retries never create duplicate server entries.
* `retry_count`, `next_attempt_at`, `last_error`: Exponential backoff tracking for unreliable mobile networks.

---

## 2. Conflict Resolution Policy (No Blind Last-Write-Wins)

* **Financial Records Are Never Silently Overwritten:** When a remote revision conflicts with an unsynced local revision, `SyncRepository.recordConflict` transitions `sync_metadata.conflict_state` to `pending_resolution` and stores **both** `localPayloadJson` and `remotePayloadJson`.
* **Safe Resolution Strategies (`ConflictResolutionStrategy`):**
  1. `preserveBothVersions`: Keep both records or split into separate entries.
  2. `keepLocalCreateReversal`: Retain local truth and post an explicit accounting reversal if needed.
  3. `acceptRemoteCreateReversal`: Accept remote state while preserving local audit history.

---

## 3. Future Supabase & PostgreSQL Integration Contract

When Supabase sync is enabled in a future phase:
1. **Authentication Binding:** Verified Supabase `auth.uid()` links to `user_profiles.auth_subject_id` and `workspace_members`.
2. **PostgreSQL Mirror & RLS:** Server tables mirror local UUID primary keys, `BIGINT` paisa columns, `revision`, `idempotency_key`, and enforce Row Level Security scoped to `workspace_members`.
3. **Edge Function / RPC Sync Endpoint:** Accepts batches from `sync_queue`, deduplicates by `idempotency_key`, verifies double-entry invariants server-side, and returns accepted server revisions or conflict payloads.
4. **Local-First UI Continuity:** The Flutter UI continues reading exclusively from local SQLite/Drift; sync runs purely as a background worker updating `sync_queue` and `sync_metadata`.
