import 'sync_models.dart';

/// Outbox queue contract populated atomically within financial DB transactions.
abstract interface class SyncQueueRepository {
  Future<List<SyncQueueItemModel>> listPendingItems({
    String? workspaceId,
    int limit = 50,
  });

  Future<void> markRetryFailed({
    required String queueItemId,
    required String errorMessage,
    required DateTime nextAttemptAt,
  });

  Future<int> countPendingItems({String? workspaceId});
}

/// Future cloud-synchronisation readiness boundary (no cloud sync in Phase 2).
///
/// Conflicts on financial records are never silently resolved via last-write-wins;
/// both versions are preserved in `sync_metadata` until explicit resolution.
abstract interface class SyncRepository {
  Future<SyncStateOverview> getOverview(String workspaceId);

  Future<List<SyncMetadataModel>> listMetadata(String workspaceId);

  Future<List<SyncConflictModel>> listUnresolvedConflicts(String workspaceId);

  Future<void> recordConflict({
    required String workspaceId,
    required String entityType,
    required String entityId,
    required int localRevision,
    required int remoteRevision,
    required String localPayloadJson,
    required String remotePayloadJson,
  });
}
