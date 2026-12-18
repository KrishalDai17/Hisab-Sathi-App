# Hisab Sathi — Local Security & Encryption Architecture

## 1. Database Encryption at Rest (SQLCipher)

* **Engine Configuration:** [pubspec.yaml](file:///d:/HIsab%20Sathi%20App/pubspec.yaml) configures `sqlite3` (`^3.5.2`) via Dart native hooks with `source: sqlcipher`.
* **Key Generation & Management:** [EncryptionKeyService](file:///d:/HIsab%20Sathi%20App/lib/core/security/encryption_key_service.dart) generates a cryptographically random 256-bit (32-byte, 64-hex-character) key via `Random.secure()` on first launch and persists it in `FlutterSecureStorage` (Android Keystore / iOS Keychain).
* **Open-Time Verification:** [DatabaseOpener](file:///d:/HIsab%20Sathi%20App/lib/core/database/database_opener.dart) executes `PRAGMA cipher_version;`, applies `PRAGMA key = "x'...'"`, sets `PRAGMA cipher_compatibility = 4;`, enables `PRAGMA foreign_keys = ON;`, and reads `sqlite_master` immediately so an invalid key fails fast.
* **No Hardcoded Keys:** Encryption keys are never hardcoded in source code or logged.

---

## 2. App Lock & Credential Safety

* [AppLockService](file:///d:/HIsab%20Sathi%20App/lib/core/security/app_lock_service.dart) stores only a per-user random 16-byte salt and `SHA-256(salt:pin)` digest in `FlutterSecureStorage`, verified with constant-time comparison.
* Plaintext PINs, passwords, banking credentials, and payment PINs are never stored.

---

## 3. Private Storage & Safe Logging

* **Private Database & Receipts:** Database files (`hisab_sathi_local.db`) and receipt attachments (`hisab_sathi_receipts/<workspace_id>/`) reside inside the OS application-private documents directory (`path_provider`).
* **Log Redaction:** [SafeLogger](file:///d:/HIsab%20Sathi%20App/lib/core/security/safe_logger.dart) sanitizes `key=`, `password=`, `pin=`, `token=`, `secret=`, and `PRAGMA key` patterns before debug output.

---

## 4. Key Loss & Device Loss Recovery Implications

> [!WARNING]
> **Critical User Recovery Notice:** Because the local database encryption key is hardware-bound inside the device's Android Keystore / iOS Keychain (`first_unlock_this_device`), **uninstalling the app, clearing app storage, or losing the device permanently destroys access to the unbacked-up local database file.**
>
> * Local data **cannot** be decrypted without either the device keystore key or an explicit **passphrase-protected encrypted backup** created via [BackupRestoreService](file:///d:/HIsab%20Sathi%20App/lib/core/security/backup_restore_service.dart) (until future cloud sync is enabled).
> * Users should regularly export an encrypted backup file and store their backup passphrase safely.
