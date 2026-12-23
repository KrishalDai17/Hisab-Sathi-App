# Hisab Sathi — Account Deletion & Data Export Policy

Implemented in [CloudAuthRepository](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/data/cloud_auth_repository.dart) (`exportWorkspaceBundleJson`, `requestAccountDeletion`) and surfaced in [SyncAndCloudScreen](file:///d:/HIsab%20Sathi%20App/lib/features/cloud_sync/presentation/sync_and_cloud_screen.dart).

## 1. JSON Data Export
- Authorised users can export Personal or Business workspace records (`accounts`, `transactions`, `invoices`, `customers`, `suppliers`) into a portable UTF-8 `.json` file saved to local app documents (`hisab_sathi_export_<timestamp>.json`).
- Offline-ready: exports directly from the local encrypted SQLite database.

## 2. Account Deletion Safety Rules
1. **Multi-Member Business Protection:** If the authenticated user owns an active Business workspace that still has other active collaborators in `workspace_members`, `requestAccountDeletion` **blocks deletion** (`ValidationException`) until ownership is transferred or collaborator access is resolved — preventing accidental destruction of shared accounting history.
2. **Audit & Ledger Retention:** Marks `user_profiles.account_status = 'deletion_requested'` on Supabase and locally rather than blindly breaking foreign-key financial ledgers.
3. **Explicit User Choice on Local Records:** Deletion dialog prompts cleanly whether to wipe local sync metadata/queue/device entries (`wipeLocalDatabaseRecords`) alongside revoking the active remote auth session (`logout(revokeRemoteSession: true)`).
