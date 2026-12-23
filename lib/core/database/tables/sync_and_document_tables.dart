import 'package:drift/drift.dart';
import 'identity_tables.dart';

@TableIndex(name: 'idx_sync_queue_status', columns: {#status, #nextAttemptAt})
@TableIndex(name: 'idx_sync_queue_ws', columns: {#workspaceId})
@DataClassName('SyncQueueRow')
class SyncQueue extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // insert | update | reverse | soft_delete
  TextColumn get payloadJson => text()();
  TextColumn get idempotencyKey => text().unique()();
  TextColumn get status =>
      text().withDefault(const Constant('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_sync_metadata_ws', columns: {#workspaceId})
@DataClassName('SyncMetadataRow')
class SyncMetadata extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get entityType => text()();
  TextColumn get entityId => text()();
  IntColumn get localRevision => integer().withDefault(const Constant(1))();
  IntColumn get remoteRevision => integer().nullable()();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  TextColumn get conflictState =>
      text().withDefault(const Constant('none'))(); // none | pending_resolution | resolved
  TextColumn get conflictPayloadJson => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, entityType, entityId},
      ];
}

@DataClassName('DeviceRegistryRow')
class DeviceRegistry extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().references(UserProfiles, #id)();
  TextColumn get deviceName => text()();
  TextColumn get platform => text()();
  TextColumn get appVersion =>
      text().withDefault(const Constant('1.0.0'))();
  TextColumn get status =>
      text().withDefault(const Constant('active'))(); // active | revoked
  DateTimeColumn get lastSyncAt => dateTime().nullable()();
  DateTimeColumn get lastSeenAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_documents_ws', columns: {#workspaceId})
@DataClassName('DocumentRow')
class Documents extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get linkedEntityType => text()();
  TextColumn get linkedEntityId => text()();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  TextColumn get localPrivatePath => text()();
  TextColumn get cloudStoragePath => text().nullable()();
  DateTimeColumn get cloudUploadedAt => dateTime().nullable()();
  TextColumn get sha256Checksum => text()();
  IntColumn get sizeBytes => integer()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_backup_records_ws', columns: {#workspaceId, #createdAt})
@DataClassName('BackupRecordRow')
class BackupRecords extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().references(UserProfiles, #id)();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get status => text()(); // pending | completed | failed | interrupted
  IntColumn get recordCount => integer().withDefault(const Constant(0))();
  TextColumn get checksumSha256 => text()();
  TextColumn get errorMessage => text().nullable()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_ws_invitations_ws', columns: {#workspaceId})
@DataClassName('WorkspaceInvitationRow')
class WorkspaceInvitations extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get invitedEmail => text()();
  TextColumn get role => text()(); // admin | accountant | staff | viewer
  TextColumn get tokenHash => text().unique()();
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending | accepted | revoked | expired
  DateTimeColumn get expiresAt => dateTime()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
