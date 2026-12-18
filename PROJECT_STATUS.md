# Hisab Sathi — Project Status

**Last Updated:** 2026-12-18
**Current Phase:** Phase 2 (Hybrid Local-First Database Architecture) — **Completed, Pending User Approval for Phase 3**

---

## Phase Progress Tracker

| Phase | Scope | Status |
| :--- | :--- | :--- |
| **Phase 1** | Visual design analysis, design system tokens, Flutter project structure, Splash, Onboarding, Auth UI, Main Dashboard shell | **Done** |
| **Phase 2** | Hybrid local-first Drift + SQLCipher database (28 tables), integer-paisa accounting foundation, workspace isolation, transactional outbox, secure key management, encrypted backup/restore, Phase 1 UI wired to local repositories | **Done** |
| **Phase 3** | Personal Finance module (full Add Income/Expense screens, Transaction History & Details, Categories, Budgets, Savings Goals, Recurring Bills, Personal Reports, Language Selection, Settings) | Pending |
| **Phase 4** | Business Accounting module (Business Dashboard, Sales/Purchases, Customers, Suppliers, Udhaar & partial payments, Inventory, Invoices, Business Reports) | Pending |
| **Phase 5** | Hisab Sathi AI (Nepali/English STT/TTS, structured extraction with confirmation preview, DB-grounded Q&A, OCR receipts, FCM notifications, Supabase sync integration) | Pending |

---

## Implemented in Phase 2

1. **Encrypted Local-First Database (`lib/core/database/`):**
   - `AppDatabase` (`schemaVersion = 1`) with 28 Drift tables across Identity, Personal Finance, Business Accounting, Double-Entry Accounting/Audit, AI Sessions/Drafts, Synchronisation, and Documents, plus SQLite triggers preventing hard-deletion or silent amount mutation of posted/reversed records.
   - `DatabaseOpener` configured with SQLCipher (`sqlite3` 3.5.2 hook `source: sqlcipher`, verified runtime `cipher_version = 4.18.0 community`), `PRAGMA cipher_compatibility = 4`, and `PRAGMA foreign_keys = ON`.
   - `LocalSeedData` providing idempotent first-launch seeding for `Personal` and `Small Shop` Business workspaces in integer paisa (`NPR`).
2. **Local Security & Backup (`lib/core/security/`):**
   - `EncryptionKeyService`: 256-bit key generation via `Random.secure()` stored in `FlutterSecureStorage` (Android Keystore / iOS Keychain).
   - `AppLockService`: Salted SHA-256 PIN storage with constant-time verification.
   - `BackupRestoreService`: Passphrase-encrypted SQLCipher backup (`sqlcipher_export`), `PRAGMA user_version` preservation, SHA-256 manifest verification, restore verification, and app-private receipt storage.
   - `SafeLogger`: Redacts sensitive key/PIN/password values from debug logs.
3. **Repositories & Accounting Foundation (`lib/features/`):**
   - `DriftWorkspaceRepository`: Local profile management (`is_local_only`), multi-workspace creation & switching (`Personal` + multiple `Business`).
   - `DriftAccountRepository`, `DriftCategoryRepository`, `DriftTransactionRepository`: Draft updates, posted immutability, reversals with audit trail, workspace isolation checks, exact integer-paisa balances, and transactional outbox writes.
   - `DriftAccountingRepository`: Atomic double-entry journal posting (`SUM(debits) == SUM(credits)`), duplicate idempotency prevention, and balanced reversals.
   - `DriftSyncQueueRepository` & `DriftSyncRepository`: Transactional outbox queue and conflict preservation (`pending_resolution` retaining both local & remote payloads — no blind last-write-wins).
4. **UI Integration & Documentation:**
   - Wired `AuthScreen`, `HomeDashboardScreen`, and `TransactionTile` to Riverpod providers backed by Drift repositories, adding live workspace switching, offline income/expense entry, and transaction reversal while preserving all Phase 1 design decisions.
   - Added `DATABASE_SCHEMA.md`, `LOCAL_FIRST_ARCHITECTURE.md`, `SYNC_ARCHITECTURE.md`, `SECURITY.md`, and `BACKUP_RESTORE.md`.

---

## Verification Summary (After Final Edit)

- `flutter analyze`: **Passed** (`No issues found!`).
- `flutter test` (`test/phase2_local_first_test.dart` + `test/widget_test.dart`): **15/15 tests passed**.
