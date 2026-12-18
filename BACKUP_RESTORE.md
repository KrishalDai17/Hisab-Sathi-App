# Hisab Sathi — Encrypted Backup & Restore Guide

## 1. Backup Format

[BackupRestoreService](file:///d:/HIsab%20Sathi%20App/lib/core/security/backup_restore_service.dart) creates portable, passphrase-encrypted backups independent of the source device's Keystore/Keychain key:

1. **Database Export (`sqlcipher_export`):** Opens the live encrypted database with the device's `PRAGMA key` and exports all tables, triggers, and schema version atomically into a new SQLCipher-encrypted file keyed with the user's backup passphrase (minimum 8 characters).
2. **Integrity Manifest (`.manifest.json`):** Records `schema_version`, UTC `created_at`, `encrypted: true`, and the `sha256` checksum of the exported backup file.

---

## 2. Restore Procedure

1. Verify backup file existence and compare its computed SHA-256 hash against the `.manifest.json` checksum (rejecting tampered or corrupted files).
2. Unlock the backup file using the user-provided passphrase (`PRAGMA key` + `PRAGMA cipher_compatibility = 4`).
3. Re-encrypt and export into a temporary file keyed with the **destination device's** secure-storage 256-bit key (`sqlcipher_export`).
4. Atomically replace the active local database file only after decryption and export succeed.

---

## 3. Private Receipt Storage

Receipt images and bill attachments saved via `savePrivateReceipt` are stored under `<AppDocuments>/hisab_sathi_receipts/<workspace_id>/` with SHA-256 checksums recorded in the `documents` table for future sync/backup bundling.
