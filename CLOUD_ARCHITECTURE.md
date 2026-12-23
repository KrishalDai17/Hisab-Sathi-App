# Hisab Sathi — Cloud Architecture (`Phase 6`)

## Overview
Hisab Sathi follows a **Hybrid Local-First Architecture**:
- **Primary Operational Database:** Encrypted SQLite (`SQLCipher` via Drift, schema `v4`) on the user's device. All Personal Finance (`Mero Hisab`), Business Accounting (`Karobar AI`), and Voice AI (`Hisab AI`) operations read and write SQLite directly and continue functioning 100% offline.
- **Cloud Backup & Synchronisation Layer:** Supabase (`Auth`, `PostgreSQL`, `PostgREST` + `RPC`, and private `Storage`) integrated cleanly through `SupabaseGateway` (`HttpSupabaseGateway`) without replacing SQLite.

## Key Design Principles
1. **Local Source of Truth:** No financial operation is blocked by offline status. Outbox mutations commit atomically alongside business tables inside `sync_queue`.
2. **UUID Consistency:** Every record uses client-generated v4 UUIDs (`IdGenerator.nextUuid()`) so offline inserts on multiple devices merge without PK collisions.
3. **Incremental Revision Sync:** Sync runs cursor-based incremental pulls (`updated_at` / `sync_metadata`) and batched outbox pushes with exponential backoff (`retryCount`, `nextAttemptAt`).
4. **Verified Backups Only:** `BackupAndDocumentSyncService.performVerifiedBackup` queries server persisted row counts, builds a deterministic SHA-256 verification digest, writes `backup_snapshots`, and only then marks local `backup_records.status = 'completed'`.
5. **Explicit Transport Boundary:** `SupabaseConfig.fromEnvironment()` accepts `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_OAUTH_ENABLED` via `--dart-define`. Service-role secrets are **never** compiled into the Flutter client.

## Implemented Cloud Sync Components
- [cloud_sync_models.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/domain/cloud_sync_models.dart) — Domain models for sessions, devices, backups, restore reports, workspace candidates, and invitations.
- [supabase_gateway.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/supabase_gateway.dart) — Network gateway interface and REST/Auth/Storage HTTP implementation.
- [cloud_auth_repository.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_auth_repository.dart) — Session persistence (`FlutterSecureStorage`), token refresh, device registry, account deletion workflow, and JSON export.
- [cloud_sync_engine.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_sync_engine.dart) — Bidirectional incremental sync, conflict detection/resolution, and connectivity listener.
- [backup_and_document_sync_service.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/backup_and_document_sync_service.dart) — Verified backups, new-device restore integrity checks, private document sync, and collaborator invitations.
- [sync_and_cloud_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/presentation/sync_and_cloud_screen.dart) — Sync status dashboard, conflict reviewer, backup/restore controls, device revocation, collaborator invites, export, and account deletion request UI.
