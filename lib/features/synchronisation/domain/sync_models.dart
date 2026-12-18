import '../../../core/constants/app_constants.dart';

enum SyncOperation {
  insert('insert'),
  update('update'),
  reverse('reverse'),
  softDelete('soft_delete');

  const SyncOperation(this.value);
  final String value;

  static SyncOperation fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => SyncOperation.insert,
      );
}

enum ConflictResolutionStrategy {
  preserveBothVersions,
  keepLocalCreateReversal,
  acceptRemoteCreateReversal,
}

class SyncQueueItemModel {
  const SyncQueueItemModel({
    required this.id,
    required this.workspaceId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payloadJson,
    required this.idempotencyKey,
    required this.status,
    required this.retryCount,
    this.nextAttemptAt,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String entityType;
  final String entityId;
  final SyncOperation operation;
  final String payloadJson;
  final String idempotencyKey;
  final SyncStatus status;
  final int retryCount;
  final DateTime? nextAttemptAt;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class SyncMetadataModel {
  const SyncMetadataModel({
    required this.id,
    required this.workspaceId,
    required this.entityType,
    required this.entityId,
    required this.localRevision,
    this.remoteRevision,
    this.lastSyncedAt,
    required this.conflictState,
    this.conflictPayloadJson,
    required this.updatedAt,
  });

  final String id;
  final String workspaceId;
  final String entityType;
  final String entityId;
  final int localRevision;
  final int? remoteRevision;
  final DateTime? lastSyncedAt;
  final String conflictState;
  final String? conflictPayloadJson;
  final DateTime updatedAt;
}

class SyncConflictModel {
  const SyncConflictModel({
    required this.metadataId,
    required this.workspaceId,
    required this.entityType,
    required this.entityId,
    required this.localRevision,
    required this.remoteRevision,
    required this.localPayloadJson,
    required this.remotePayloadJson,
    required this.detectedAt,
    this.resolvedAt,
    this.chosenStrategy,
  });

  final String metadataId;
  final String workspaceId;
  final String entityType;
  final String entityId;
  final int localRevision;
  final int remoteRevision;
  final String localPayloadJson;
  final String remotePayloadJson;
  final DateTime detectedAt;
  final DateTime? resolvedAt;
  final ConflictResolutionStrategy? chosenStrategy;
}

class SyncStateOverview {
  const SyncStateOverview({
    required this.workspaceId,
    required this.pendingCount,
    required this.failedCount,
    required this.conflictCount,
    this.lastSyncedAt,
  });

  final String workspaceId;
  final int pendingCount;
  final int failedCount;
  final int conflictCount;
  final DateTime? lastSyncedAt;
}
