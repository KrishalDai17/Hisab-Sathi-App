import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/security/encryption_key_service.dart';
import '../../../core/utils/id_generator.dart';
import '../../business/data/drift_business_settings_repository.dart';
import '../../personal_finance/data/drift_category_repository.dart';
import '../domain/workspace_models.dart';
import '../domain/workspace_repository.dart';

class DriftWorkspaceRepository implements WorkspaceRepository {
  DriftWorkspaceRepository({
    required AppDatabase database,
    required KeyValueSecretStore secretStore,
  })  : _db = database,
        _secretStore = secretStore;

  final AppDatabase _db;
  final KeyValueSecretStore _secretStore;

  @override
  Future<UserProfileEntity?> getLocalUserProfile() async {
    final row = await (_db.select(_db.userProfiles)
          ..where((t) => t.deletedAt.isNull())
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    return _mapUser(row);
  }

  @override
  Future<UserProfileEntity> upsertLocalProfile({
    required String fullName,
    String? email,
    String? phone,
    String preferredLanguage = 'en',
  }) async {
    final trimmedName = fullName.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Profile name cannot be empty.');
    }
    final now = DateTime.now().toUtc();
    final existing = await getLocalUserProfile();
    if (existing == null) {
      final id = IdGenerator.nextUuid();
      await _db.into(_db.userProfiles).insert(
            UserProfilesCompanion.insert(
              id: id,
              fullName: trimmedName,
              email: Value(email),
              phone: Value(phone),
              preferredLanguage: Value(preferredLanguage),
              isLocalOnly: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return (await getLocalUserProfile())!;
    }

    await (_db.update(_db.userProfiles)
          ..where((t) => t.id.equals(existing.id)))
        .write(
      UserProfilesCompanion(
        fullName: Value(trimmedName),
        email: Value(email ?? existing.email),
        phone: Value(phone ?? existing.phone),
        preferredLanguage: Value(preferredLanguage),
        updatedAt: Value(now),
        revision: Value(existing.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
    return (await getLocalUserProfile())!;
  }

  @override
  Future<List<WorkspaceEntity>> listWorkspaces() async {
    final rows = await (_db.select(_db.workspaces)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isDefault),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .get();
    return rows.map(_mapWorkspace).toList();
  }

  @override
  Stream<List<WorkspaceEntity>> watchWorkspaces() {
    return (_db.select(_db.workspaces)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isDefault),
            (t) => OrderingTerm.asc(t.createdAt),
          ]))
        .watch()
        .map((rows) => rows.map(_mapWorkspace).toList());
  }

  @override
  Future<WorkspaceEntity?> getWorkspaceById(String workspaceId) async {
    final row = await (_db.select(_db.workspaces)
          ..where(
            (t) => t.id.equals(workspaceId) & t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    return row == null ? null : _mapWorkspace(row);
  }

  @override
  Future<WorkspaceEntity> getDefaultOrFirstWorkspace() async {
    final savedId = await getPersistedActiveWorkspaceId();
    if (savedId != null) {
      final saved = await getWorkspaceById(savedId);
      if (saved != null) return saved;
    }

    final workspaces = await listWorkspaces();
    if (workspaces.isEmpty) {
      throw const NotFoundException('No local workspaces found.');
    }
    return workspaces.first;
  }

  @override
  Future<WorkspaceEntity> createWorkspace({
    required String ownerUserId,
    required String name,
    required WorkspaceType type,
    String? businessCategory,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Workspace name cannot be empty.');
    }

    final now = DateTime.now().toUtc();
    final workspaceId = IdGenerator.nextUuid();

    await _db.transaction(() async {
      await _db.into(_db.workspaces).insert(
            WorkspacesCompanion.insert(
              id: workspaceId,
              ownerUserId: ownerUserId,
              name: trimmed,
              workspaceType: type.value,
              businessCategory: Value(businessCategory),
              currencyCode: const Value(AppConstants.defaultCurrency),
              isDefault: const Value(false),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.workspaceMembers).insert(
            WorkspaceMembersCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              userId: ownerUserId,
              role: const Value('owner'),
              membershipStatus: const Value('active'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.workspaceSettings).insert(
            WorkspaceSettingsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              createdAt: now,
              updatedAt: now,
            ),
          );

      // Default cash account isolated to personal workspace; business workspaces
      // provision the full Chart of Accounts via ensureBusinessWorkspaceProvisioned.
      if (type == WorkspaceType.personal) {
        await _db.into(_db.accounts).insert(
              AccountsCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: workspaceId,
                name: 'Cash Wallet',
                accountKind: 'cash',
                code: const Value('1001'),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'workspace',
              entityId: workspaceId,
              operation: 'insert',
              payloadJson: '{"id":"$workspaceId","name":"$trimmed","type":"${type.value}"}',
              idempotencyKey: 'ws-create-$workspaceId',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    if (type == WorkspaceType.personal) {
      await DriftCategoryRepository(_db)
          .ensureDefaultPersonalCategories(workspaceId);
    } else {
      await DriftBusinessSettingsRepository(_db)
          .ensureBusinessWorkspaceProvisioned(workspaceId);
    }

    return (await getWorkspaceById(workspaceId))!;
  }

  @override
  Future<List<WorkspaceMemberEntity>> listMembers(String workspaceId) async {
    final rows = await (_db.select(_db.workspaceMembers)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          ))
        .get();
    return rows
        .map(
          (r) => WorkspaceMemberEntity(
            id: r.id,
            workspaceId: r.workspaceId,
            userId: r.userId,
            role: r.role,
            membershipStatus: r.membershipStatus,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
            revision: r.revision,
          ),
        )
        .toList();
  }

  @override
  Future<WorkspaceSettingsEntity?> getSettings(String workspaceId) async {
    final row = await (_db.select(_db.workspaceSettings)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (row == null) return null;
    return WorkspaceSettingsEntity(
      id: row.id,
      workspaceId: row.workspaceId,
      fiscalYearStartMonth: row.fiscalYearStartMonth,
      dateCalendar: row.dateCalendar,
      budgetAlertThresholdPercent: row.budgetAlertThresholdPercent,
      appLockEnabled: row.appLockEnabled,
      updatedAt: row.updatedAt,
      revision: row.revision,
    );
  }

  @override
  Future<String?> getPersistedActiveWorkspaceId() =>
      _secretStore.read(AppConstants.activeWorkspaceKey);

  @override
  Future<void> setPersistedActiveWorkspaceId(String workspaceId) async {
    final ws = await getWorkspaceById(workspaceId);
    if (ws == null) {
      throw NotFoundException('Workspace $workspaceId not found.');
    }
    await _secretStore.write(AppConstants.activeWorkspaceKey, workspaceId);
  }

  UserProfileEntity _mapUser(UserProfileRow row) => UserProfileEntity(
        id: row.id,
        fullName: row.fullName,
        email: row.email,
        phone: row.phone,
        preferredLanguage: row.preferredLanguage,
        isLocalOnly: row.isLocalOnly,
        authSubjectId: row.authSubjectId,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        revision: row.revision,
        syncStatus: SyncStatus.fromValue(row.syncStatus),
      );

  WorkspaceEntity _mapWorkspace(WorkspaceRow row) => WorkspaceEntity(
        id: row.id,
        ownerUserId: row.ownerUserId,
        name: row.name,
        workspaceType: WorkspaceType.fromValue(row.workspaceType),
        businessCategory: row.businessCategory,
        currencyCode: row.currencyCode,
        isDefault: row.isDefault,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        revision: row.revision,
        syncStatus: SyncStatus.fromValue(row.syncStatus),
        deletedAt: row.deletedAt,
      );
}
