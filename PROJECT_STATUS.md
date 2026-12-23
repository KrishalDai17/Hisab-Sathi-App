# Hisab Sathi — Project Status

**Last Updated:** 2026-12-22
**Current Phase:** Phase 6 (Cloud Backup, Authentication & Multi-Device Synchronisation) — **Completed, Pending User Approval for Phase 7**

---

## Phase Progress Tracker

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 1** | Visual design analysis, design system tokens, Flutter project structure, Splash, Onboarding, Auth UI, Main Dashboard shell | **Done** |
| **Phase 2** | Hybrid local-first Drift + SQLCipher database (28 tables), integer-paisa accounting foundation, workspace isolation, transactional outbox, secure key management, encrypted backup/restore | **Done** |
| **Phase 3** | Complete offline Personal Finance module: reactive Dashboard with date filters, Income/Expense + Drafts + Receipts, Accounts & Atomic Transfers, Budgets (80%/100% thresholds & history), Savings Goals with audit trail, Recurring Schedules, Paginated History & Details, Financial Reports & Charts | **Done** |
| **Phase 4** | Complete offline Business Accounting (Karobar AI): Business Dashboard & Multi-Business Selector, Customers & Suppliers with Ledgers, Sales/Purchases/Returns, Udhaar Credit & Partial Payments, WAC Inventory & Alerts, Business Expenses (10 categories + receipts), Central Payments, Double-Entry Chart of Accounts, Nepali Invoice PDF & Export, Nepal Tax Config, 12 Business Reports | **Done** |
| **Phase 5** | Nepali + English Voice AI Assistant (Hisab AI): Conversational UI, Speech-to-Text (`speech_to_text`), Native Android/iOS Text-to-Speech platform bridge, Nepali numerals/words & Bikram Sambat conversion, Intent/Entity extraction, Multi-turn Context, Confirmation Preview Workflow, Database-grounded Personal & Business Q&A | **Done** |
| **Phase 6** | Cloud Backup, Supabase Authentication & Multi-Device Synchronisation: PostgreSQL + RLS + Storage migrations, Drift v4 upgrade (`backup_records`, `workspace_invitations`), `HttpSupabaseGateway` + `CloudAuthRepository`, bidirectional incremental `CloudSyncEngine`, non-LWW financial conflict resolution, SHA-256 verified cloud backup, integrity-checked new-device restore, private receipt sync, 5-role collaborator invitations, JSON export & co-member-safe account deletion, `SyncAndCloudScreen` UI | **Done** |

---

## Implemented in Phase 6

1. **Dependencies & Local Schema v4 (`lib/core/database/`):**
   - Added `connectivity_plus: ^5.0.2`.
   - Upgraded `AppDatabase` (`schemaVersion = 4`) with non-destructive `from < 4` migrations (`user_profiles` cloud columns, `device_registry` version/status/sync tracking, `documents` cloud path/upload timestamps, plus `backup_records` and `workspace_invitations` tables).
2. **Supabase PostgreSQL, RLS & Storage (`supabase/migrations/`):**
   - [0001_phase6_cloud_schema.sql](file:///d:/HIsab%20Sathi%20App/supabase/migrations/0001_phase6_cloud_schema.sql): 27 PostgreSQL tables, `BIGINT` paisa, `TIMESTAMPTZ`, idempotency unique constraints, and posted financial immutability triggers.
   - [0002_phase6_rls_and_storage.sql](file:///d:/HIsab%20Sathi%20App/supabase/migrations/0002_phase6_rls_and_storage.sql): Strict RLS on all 27 tables across 5 roles (`owner`, `admin`, `accountant`, `staff`, `viewer`), single-use `accept_workspace_invitation` RPC, and private `hisab-private-documents` Storage bucket policies.
3. **Cloud Auth, Bidirectional Sync, Verified Backup & Restore (`lib/features/cloud_sync/`):**
   - `SupabaseGateway` (`HttpSupabaseGateway`) configured strictly via `--dart-define` (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_OAUTH_ENABLED`).
   - `CloudAuthRepository`: registration, login, verification resend, password recovery/update, JWT auto-refresh, `FlutterSecureStorage` token storage, device registry/revocation, JSON data export, and multi-member-safe account deletion.
   - `CloudSyncEngine`: connectivity monitoring, ordered outbox push (`sync_queue`), idempotent `sync_events`, cursor-based incremental pull, and explicit non-LWW financial conflict preservation.
   - `BackupAndDocumentSyncService`: server-verified backups (`performVerifiedBackup`), journal/FK-validated new-device restore (`restoreCloudWorkspace`), private document upload/download, and single-use collaborator invitations.
4. **UI Integration:**
   - [sync_and_cloud_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/presentation/sync_and_cloud_screen.dart) linked from [profile_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/personal_finance/presentation/screens/profile_screen.dart) and [business_dashboard_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/business/presentation/screens/business_dashboard_screen.dart); [auth_screen.dart](file:///d:/HIsab%20Sathi%20App/lib/features/auth/presentation/auth_screen.dart) wired to `CloudAuthRepository` with offline fallback.
5. **Documentation:** Added `CLOUD_ARCHITECTURE.md`, `SUPABASE_SETUP.md`, `AUTHENTICATION.md`, `DATABASE_MAPPING.md`, `SYNC_ENGINE.md`, `CONFLICT_RESOLUTION.md`, `BACKUP_AND_RESTORE.md`, `WORKSPACE_PERMISSIONS.md`, `SECURITY_AND_PRIVACY.md`, `ACCOUNT_DELETION_AND_EXPORT.md`, and updated `PROJECT_STATUS.md`.

---

## Verification Summary (After Final Code Edit)

- `flutter analyze`: **Passed** (`No issues found!`).
- `flutter test -r expanded` (`widget_test.dart`, `phase2_local_first_test.dart`, `phase3_personal_finance_test.dart`, `phase4_business_accounting_test.dart`, `phase5_ai_assistant_test.dart`, `phase6_cloud_sync_test.dart`): **46/46 tests passed**.
- **Scope Note:** Remote Supabase REST/Auth/RLS/Storage calls in automated tests ran offline against `_FakeRlsSupabaseGateway` (`test/phase6_cloud_sync_test.dart`), as no live hosted Supabase instance was connected during local verification.
