/// Application-wide constants for Hisab Sathi's hybrid local-first engine.
abstract final class AppConstants {
  static const String databaseFileName = 'hisab_sathi_local.db';
  static const String receiptsDirectoryName = 'hisab_sathi_receipts';
  static const String backupsDirectoryName = 'hisab_sathi_backups';

  /// Current Drift schema version. Increment with explicit MigrationStrategy
  /// steps whenever columns, constraints, or tables change.
  static const int databaseSchemaVersion = 3;

  /// Primary currency across Nepal workspaces.
  /// All financial figures are stored as integer paisa (1 NPR = 100 paisa).
  static const String defaultCurrency = 'NPR';
  static const int paisaPerRupee = 100;

  static const String defaultDeviceIdKey = 'hisab_sathi_device_id';
  static const String dbKeyStorageKey = 'hisab_sathi_db_encryption_key_v1';
  static const String appLockPinHashKey = 'hisab_sathi_app_lock_pin_hash_v1';
  static const String appLockSaltKey = 'hisab_sathi_app_lock_salt_v1';
  static const String activeWorkspaceKey = 'hisab_sathi_active_workspace_id';
}

enum WorkspaceType {
  personal('personal'),
  business('business');

  const WorkspaceType(this.value);
  final String value;

  static WorkspaceType fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => WorkspaceType.personal,
      );
}

enum SyncStatus {
  pending('pending'),
  synced('synced'),
  conflict('conflict'),
  failed('failed');

  const SyncStatus(this.value);
  final String value;

  static SyncStatus fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => SyncStatus.pending,
      );
}

enum TransactionType {
  income('income'),
  expense('expense'),
  transfer('transfer');

  const TransactionType(this.value);
  final String value;

  static TransactionType fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => TransactionType.expense,
      );
}

enum FinancialRecordStatus {
  draft('draft'),
  posted('posted'),
  reversed('reversed');

  const FinancialRecordStatus(this.value);
  final String value;

  static FinancialRecordStatus fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => FinancialRecordStatus.posted,
      );
}
