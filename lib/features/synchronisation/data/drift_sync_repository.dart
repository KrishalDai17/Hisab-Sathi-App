import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/sync_models.dart';
import '../domain/sync_repository.dart';

class DriftSyncQueueRepository implements SyncQueueRepository {
  DriftSyncQueueRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<SyncQueueItemModel>> listPendingItems({
    String? workspaceId,
    int limit = 50,
  }) async {
    final query = _db.select(_db.syncQueue)
      ..where((t) {
        final statusFilter = t.status.equals(SyncStatus.pending.value) |
            t.status.equals(SyncStatus.failed.value);
        if (workspaceId != null) {
          return statusFilter & t.workspaceId.equals(workspaceId);
        }
        return statusFilter;
      })
      ..orderBy([(t) => OrderingTerm.asc(t.createdAt)])
      ..limit(limit);

    final rows = await query.get();
    return rows.map(_mapItem).toList();
  }

  @override
  Future<void> markRetryFailed({
    required String queueItemId,
    required String errorMessage,
    required DateTime nextAttemptAt,
  }) async {
    final existing = await (_db.select(_db.syncQueue)
          ..where((t) => t.id.equals(queueItemId)))
        .getSingleOrNull();
    if (existing == null) return;

    await (_db.update(_db.syncQueue)..where((t) => t.id.equals(queueItemId)))
        .write(
      SyncQueueCompanion(
        status: Value(SyncStatus.failed.value),
        retryCount: Value(existing.retryCount + 1),
        nextAttemptAt: Value(nextAttemptAt.toUtc()),
        lastError: Value(errorMessage),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<int> countPendingItems({String? workspaceId}) async {
    final rows = await listPendingItems(workspaceId: workspaceId, limit: 1000);
    return rows.length;
  }

  SyncQueueItemModel _mapItem(SyncQueueRow r) => SyncQueueItemModel(
        id: r.id,
        workspaceId: r.workspaceId,
        entityType: r.entityType,
        entityId: r.entityId,
        operation: SyncOperation.fromValue(r.operation),
        payloadJson: r.payloadJson,
        idempotencyKey: r.idempotencyKey,
        status: SyncStatus.fromValue(r.status),
        retryCount: r.retryCount,
        nextAttemptAt: r.nextAttemptAt,
        lastError: r.lastError,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}

class DriftSyncRepository implements SyncRepository {
  DriftSyncRepository(this._db);

  final AppDatabase _db;

  @override
  Future<SyncStateOverview> getOverview(String workspaceId) async {
    final queueRows = await (_db.select(_db.syncQueue)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final metaRows = await (_db.select(_db.syncMetadata)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();

    final pendingCount =
        queueRows.where((q) => q.status == SyncStatus.pending.value).length;
    final failedCount =
        queueRows.where((q) => q.status == SyncStatus.failed.value).length;
    final conflictCount =
        metaRows.where((m) => m.conflictState == 'pending_resolution').length;

    DateTime? latestSync;
    for (final meta in metaRows) {
      final syncedAt = meta.lastSyncedAt;
      if (syncedAt != null &&
          (latestSync == null || syncedAt.isAfter(latestSync))) {
        latestSync = syncedAt;
      }
    }

    return SyncStateOverview(
      workspaceId: workspaceId,
      pendingCount: pendingCount,
      failedCount: failedCount,
      conflictCount: conflictCount,
      lastSyncedAt: latestSync,
    );
  }

  @override
  Future<List<SyncMetadataModel>> listMetadata(String workspaceId) async {
    final rows = await (_db.select(_db.syncMetadata)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    return rows
        .map(
          (r) => SyncMetadataModel(
            id: r.id,
            workspaceId: r.workspaceId,
            entityType: r.entityType,
            entityId: r.entityId,
            localRevision: r.localRevision,
            remoteRevision: r.remoteRevision,
            lastSyncedAt: r.lastSyncedAt,
            conflictState: r.conflictState,
            conflictPayloadJson: r.conflictPayloadJson,
            updatedAt: r.updatedAt,
          ),
        )
        .toList();
  }

  @override
  Future<List<SyncConflictModel>> listUnresolvedConflicts(
    String workspaceId,
  ) async {
    final rows = await (_db.select(_db.syncMetadata)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.conflictState.equals('pending_resolution'),
          ))
        .get();

    return rows.map((r) {
      final payload = r.conflictPayloadJson == null
          ? <String, dynamic>{}
          : jsonDecode(r.conflictPayloadJson!) as Map<String, dynamic>;
      return SyncConflictModel(
        metadataId: r.id,
        workspaceId: r.workspaceId,
        entityType: r.entityType,
        entityId: r.entityId,
        localRevision: r.localRevision,
        remoteRevision: r.remoteRevision ?? 0,
        localPayloadJson: (payload['local'] as String?) ?? '{}',
        remotePayloadJson: (payload['remote'] as String?) ?? '{}',
        detectedAt: r.updatedAt,
      );
    }).toList();
  }

  @override
  Future<void> recordConflict({
    required String workspaceId,
    required String entityType,
    required String entityId,
    required int localRevision,
    required int remoteRevision,
    required String localPayloadJson,
    required String remotePayloadJson,
  }) async {
    final now = DateTime.now().toUtc();
    final conflictJson = jsonEncode({
      'local': localRevision >= 0 ? localPayloadJson : '{}',
      'remote': remotePayloadJson,
    });

    final existing = await (_db.select(_db.syncMetadata)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.entityType.equals(entityType) &
                t.entityId.equals(entityId),
          ))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.syncMetadata).insert(
            SyncMetadataCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: entityType,
              entityId: entityId,
              localRevision: Value(localRevision),
              remoteRevision: Value(remoteRevision),
              conflictState: const Value('pending_resolution'),
              conflictPayloadJson: Value(conflictJson),
              updatedAt: now,
            ),
          );
    } else {
      await (_db.update(_db.syncMetadata)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        SyncMetadataCompanion(
          localRevision: Value(localRevision),
          remoteRevision: Value(remoteRevision),
          conflictState: const Value('pending_resolution'),
          conflictPayloadJson: Value(conflictJson),
          updatedAt: Value(now),
        ),
      );
    }
  }
}
