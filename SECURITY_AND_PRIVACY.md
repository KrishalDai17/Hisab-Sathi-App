# Hisab Sathi — Security, Privacy & Data Handling (`Phase 6`)

## 1. Local vs. Cloud Data Boundary
- **Stays On-Device Only:** Raw SQLCipher encryption key (device keychain / `FlutterSecureStorage`), local app-lock PIN hash/salt, unconfirmed voice recordings (not retained by default), and local SQLite `.db` file.
- **Synchronised to Cloud (When Signed In):** Authorized workspace metadata, ledger accounts/categories, transactions, invoices, parties, inventory, journal entries/lines, device registry metadata (`id`, name, platform, app version — no raw IMEI/hardware MAC), and private receipt/invoice files inside `hisab-private-documents`.

## 2. Encryption Posture (Honest Disclosure)
- **Local At-Rest:** SQLite encrypted with **SQLCipher** (`cipher_version=4.18.0 community`), keys managed by `FlutterSecureStorage`.
- **In Transit:** All Supabase Auth, PostgREST, RPC, and Storage calls use **HTTPS/TLS**.
- **Cloud At-Rest:** Managed by Supabase PostgreSQL and S3-compatible private Storage encryption at rest. **Client-side end-to-end encryption (E2EE) is NOT implemented for cloud backups** and is never claimed as E2EE.

## 3. Private Storage & Audit Logging
- Receipt images and invoice PDFs upload to private bucket `hisab-private-documents` (`10 MB` cap, `image/jpeg`, `image/png`, `application/pdf` only), protected by workspace-scoped Storage RLS policies.
- Device revocation (`revokeDevice`) marks `device_registry.status = 'revoked'` locally and on Supabase, blocking subsequent `syncWorkspace` runs until re-authenticated.
- `SafeLogger` masks `key=`, `token=`, `secret=`, `password=`, and `pin=` values from debug logs.
