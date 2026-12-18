# Hisab Sathi — Hybrid Local-First Architecture

## 1. Architectural Decision

Hisab Sathi adopts a **Hybrid Local-First Architecture** where encrypted SQLite (via **Drift ORM** and **SQLCipher**) is the **primary database** and single source of truth for the Flutter UI.

* **Zero Network Dependency:** All supported personal finance, workspace switching, and accounting foundation operations execute locally on-device with zero internet dependency.
* **UI Isolation:** Flutter screens and Riverpod providers never execute raw SQL. All reads and writes go through typed domain repository contracts (`WorkspaceRepository`, `TransactionRepository`, `AccountRepository`, `CategoryRepository`, `AccountingRepository`, `SyncRepository`, `SyncQueueRepository`, `LocalAuthRepository`).
* **Local Identity Separation:** Local user profiles (`is_local_only = true`) let users start immediately offline and are explicitly distinguished from future verified Supabase Auth cloud identities (`auth_subject_id`).

---

## 2. Module Layout

```text
lib/
├── core/
│   ├── constants/          # AppConstants, WorkspaceType, SyncStatus, TransactionType
│   ├── database/           # AppDatabase, 28 Drift tables, MigrationStrategy, SQLCipher opener, seed data
│   ├── errors/             # Typed AppException hierarchy
│   ├── providers/          # Riverpod dependency injection wiring
│   ├── security/           # EncryptionKeyService, AppLockService, BackupRestoreService, SafeLogger
│   ├── theme/              # Phase 1 design system (preserved)
│   └── utils/              # NprFormatter (integer paisa), IdGenerator (UUID v4)
├── features/
│   ├── accounting/         # Double-entry JournalEntries, JournalLines, AuditLogs
│   ├── auth/ & authentication/  # Phase 1 Auth UI + LocalAuthRepository
│   ├── dashboard/          # Phase 1 Home Dashboard wired to Drift repositories
│   ├── onboarding/ & splash/    # Phase 1 entry flow (preserved)
│   ├── personal_finance/   # Accounts, Categories, Transactions, Budgets, Dashboard summaries
│   ├── synchronisation/    # Outbox SyncQueue, SyncMetadata, conflict preservation contracts
│   └── workspace/          # Personal & multi-Business workspace management
└── shared/widgets/         # Reusable brand & navigation widgets
```

---

## 3. Financial Integrity Guarantees

1. **Atomic Transactions:** Multi-step mutations (e.g., inserting a transaction + updating account balance + recording `audit_logs` + queuing a `sync_queue` outbox item + updating `sync_metadata`) execute inside a single `db.transaction(() async { ... })` boundary.
2. **Double-Entry Invariant:** `DriftAccountingRepository.postJournalEntry` validates `SUM(debit_amount_paisa) == SUM(credit_amount_paisa)`, rejects single-line/zero/negative lines, checks workspace ownership of every account, and prevents duplicate posting via `(workspace_id, idempotency_key)`.
3. **Immutable Posted Records:** Draft transactions may be edited; posted transactions and journal entries cannot be mutated or hard-deleted (enforced both in repository methods and by SQLite `BEFORE UPDATE` / `BEFORE DELETE` triggers). Corrections create explicit linked reversal entries.
4. **Workspace Isolation:** Personal and Business workspaces maintain separate accounts, categories, transactions, budgets, and journal entries. Cross-workspace references throw `WorkspaceIsolationException`.
