import 'package:drift/drift.dart';
import 'identity_tables.dart';

@TableIndex(name: 'idx_voice_sessions_ws', columns: {#workspaceId})
@DataClassName('VoiceSessionRow')
class VoiceSessions extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get languageCode => text().withDefault(const Constant('ne'))();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_ai_requests_session', columns: {#sessionId})
@DataClassName('AiRequestRow')
class AiRequests extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get sessionId => text().references(VoiceSessions, #id)();
  TextColumn get transcriptText => text()();
  TextColumn get intentType => text()();
  TextColumn get responseSummary => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_ai_drafts_request', columns: {#requestId})
@DataClassName('AiActionDraftRow')
class AiActionDrafts extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId => text().references(Workspaces, #id)();
  TextColumn get requestId => text().references(AiRequests, #id)();
  TextColumn get actionType => text()();
  TextColumn get structuredPayloadJson => text()();
  TextColumn get confirmationStatus =>
      text().withDefault(const Constant('pending_confirmation'))();
  DateTimeColumn get confirmedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
