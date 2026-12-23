import 'package:drift/drift.dart';

@DataClassName('UserProfileRow')
class UserProfiles extends Table {
  TextColumn get id => text()();
  TextColumn get fullName => text()();
  TextColumn get email => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get preferredLanguage =>
      text().withDefault(const Constant('en'))();
  BoolColumn get isLocalOnly =>
      boolean().withDefault(const Constant(true))();
  TextColumn get authSubjectId => text().nullable()();
  TextColumn get avatarUrl => text().nullable()();
  TextColumn get accountStatus =>
      text().withDefault(const Constant('active'))();
  DateTimeColumn get lastLoginAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_workspaces_owner', columns: {#ownerUserId})
@TableIndex(name: 'idx_workspaces_sync', columns: {#syncStatus})
@DataClassName('WorkspaceRow')
class Workspaces extends Table {
  TextColumn get id => text()();
  TextColumn get ownerUserId =>
      text().references(UserProfiles, #id)();
  TextColumn get name => text()();
  TextColumn get workspaceType => text()(); // personal | business
  TextColumn get businessCategory => text().nullable()();
  TextColumn get currencyCode =>
      text().withDefault(const Constant('NPR'))();
  BoolColumn get isDefault =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_workspace_members_ws', columns: {#workspaceId})
@DataClassName('WorkspaceMemberRow')
class WorkspaceMembers extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId =>
      text().references(Workspaces, #id)();
  TextColumn get userId => text().references(UserProfiles, #id)();
  TextColumn get role => text().withDefault(const Constant('owner'))();
  TextColumn get membershipStatus =>
      text().withDefault(const Constant('active'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<Set<Column>> get uniqueKeys => [
        {workspaceId, userId},
      ];
}

@DataClassName('WorkspaceSettingRow')
class WorkspaceSettings extends Table {
  TextColumn get id => text()();
  TextColumn get workspaceId =>
      text().unique().references(Workspaces, #id)();
  IntColumn get fiscalYearStartMonth =>
      integer().withDefault(const Constant(4))(); // Shrawan (Nepal FY)
  TextColumn get dateCalendar => text().withDefault(const Constant('AD'))();
  IntColumn get budgetAlertThresholdPercent =>
      integer().withDefault(const Constant(70))();
  BoolColumn get appLockEnabled =>
      boolean().withDefault(const Constant(false))();
  TextColumn get businessAddress => text().nullable()();
  TextColumn get businessPhone => text().nullable()();
  TextColumn get businessEmail => text().nullable()();
  TextColumn get panNumber => text().nullable()();
  TextColumn get vatNumber => text().nullable()();
  IntColumn get defaultTaxRateBps =>
      integer().withDefault(const Constant(0))();
  BoolColumn get isTaxInclusive =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get allowNegativeStock =>
      boolean().withDefault(const Constant(false))();
  TextColumn get businessLogoPath => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}
