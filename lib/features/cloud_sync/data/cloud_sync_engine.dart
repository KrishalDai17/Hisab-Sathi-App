import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../synchronisation/data/drift_sync_repository.dart';
import '../../synchronisation/domain/sync_models.dart';
import '../domain/cloud_sync_models.dart';
import 'cloud_auth_repository.dart';
import 'supabase_gateway.dart';

class CloudSyncEngine {
  CloudSyncEngine({
    required AppDatabase database,
    required CloudAuthRepository authRepository,
    required SupabaseGateway gateway,
    Connectivity? connectivity,
  })  : _db = database,
        _authRepo = authRepository,
        _gateway = gateway,
        _connectivity = connectivity ?? Connectivity(),
        _queueRepo = DriftSyncQueueRepository(database),
        _syncRepo = DriftSyncRepository(database);

  final AppDatabase _db;
  final CloudAuthRepository _authRepo;
  final SupabaseGateway _gateway;
  final Connectivity _connectivity;
  final DriftSyncQueueRepository _queueRepo;
  final DriftSyncRepository _syncRepo;

  bool _isSyncing = false;
  StreamSubscription<ConnectivityResult>? _connSub;

  /// Financial records must NEVER be silently overwritten by Last-Write-Wins.
  static const Set<String> immutableFinancialEntityTypes = {
    'transaction',
    'transactions',
    'invoice',
    'invoices',
    'payment',
    'payments',
    'journal_entry',
    'journal_entries',
    'journal_line',
    'journal_lines',
    'stock_movement',
    'stock_movements',
  };

  Future<bool> checkIsOnline() async {
    try {
      final result = await _connectivity
          .checkConnectivity()
          .timeout(const Duration(milliseconds: 400));
      return result != ConnectivityResult.none;
    } catch (_) {
      // Fallback for headless test environments without platform connectivity plugin
      return _gateway.isConfigured;
    }
  }

  void startAutoSyncListener({
    required void Function(CloudSyncRunResult result) onSyncCompleted,
  }) {
    _connSub?.cancel();
    _connSub = _connectivity.onConnectivityChanged.listen((res) async {
      if (res != ConnectivityResult.none && _gateway.isConfigured) {
        final session = await _authRepo.getStoredSession();
        if (session != null) {
          final runRes = await syncAllWorkspaces();
          onSyncCompleted(runRes);
        }
      }
    });
  }

  void dispose() {
    _connSub?.cancel();
    _connSub = null;
  }

  Future<CloudSyncStatusSnapshot> getWorkspaceStatus(
    String workspaceId, {
    bool? overrideOnline,
  }) async {
    final overview = await _syncRepo.getOverview(workspaceId);
    final session = await _authRepo.getStoredSession(autoRefresh: false);
    final online = overrideOnline ?? await checkIsOnline();
    final latestBackupRow = await (_db.select(_db.backupRecords)
          ..where((t) => t.workspaceId.equals(workspaceId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();

    return CloudSyncStatusSnapshot(
      workspaceId: workspaceId,
      isConfigured: _gateway.isConfigured,
      isSignedIn: session != null,
      isOnline: online,
      pendingUploads: overview.pendingCount,
      failedUploads: overview.failedCount,
      unresolvedConflicts: overview.conflictCount,
      lastSyncedAt: overview.lastSyncedAt,
      latestBackup: latestBackupRow == null
          ? null
          : CloudBackupRecordModel(
              id: latestBackupRow.id,
              userId: latestBackupRow.userId,
              workspaceId: latestBackupRow.workspaceId,
              status: latestBackupRow.status,
              recordCount: latestBackupRow.recordCount,
              checksumSha256: latestBackupRow.checksumSha256,
              errorMessage: latestBackupRow.errorMessage,
              startedAt: latestBackupRow.startedAt,
              completedAt: latestBackupRow.completedAt,
            ),
    );
  }

  Future<CloudSyncRunResult> syncAllWorkspaces({
    bool? forceOnlineOverride,
  }) async {
    final workspaces = await (_db.select(_db.workspaces)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    var up = 0;
    var down = 0;
    var fail = 0;
    var conflicts = 0;
    var online = forceOnlineOverride ?? await checkIsOnline();
    String? lastMsg;

    for (final ws in workspaces) {
      final res = await syncWorkspace(
        ws.id,
        forceOnlineOverride: forceOnlineOverride,
      );
      up += res.uploadedCount;
      down += res.downloadedCount;
      fail += res.failedCount;
      conflicts += res.conflictCount;
      online = res.isOnline;
      lastMsg = res.statusMessage;
    }

    return CloudSyncRunResult(
      uploadedCount: up,
      downloadedCount: down,
      failedCount: fail,
      conflictCount: conflicts,
      documentsUploaded: 0,
      isOnline: online,
      statusMessage: lastMsg,
    );
  }

  /// Bidirectional incremental synchronisation for [workspaceId]:
  /// 1. Ensures active session & non-revoked device.
  /// 2. Pushes pending transactional outbox (`sync_queue`) in dependency order.
  /// 3. Detects revision/version conflicts without overwriting financial history.
  /// 4. Incrementally pulls remote updates via cursor timestamps.
  Future<CloudSyncRunResult> syncWorkspace(
    String workspaceId, {
    bool? forceOnlineOverride,
    int batchLimit = 100,
  }) async {
    if (_isSyncing) {
      return const CloudSyncRunResult(
        uploadedCount: 0,
        downloadedCount: 0,
        failedCount: 0,
        conflictCount: 0,
        documentsUploaded: 0,
        isOnline: true,
        statusMessage: 'Sync already in progress.',
      );
    }

    final isOnline = forceOnlineOverride ?? await checkIsOnline();
    if (!isOnline) {
      final pending =
          await _queueRepo.countPendingItems(workspaceId: workspaceId);
      return CloudSyncRunResult(
        uploadedCount: 0,
        downloadedCount: 0,
        failedCount: 0,
        conflictCount: 0,
        documentsUploaded: 0,
        isOnline: false,
        statusMessage:
            'Offline. Your records are saved on this device. $pending changes waiting to sync.',
      );
    }

    if (!_gateway.isConfigured) {
      return const CloudSyncRunResult(
        uploadedCount: 0,
        downloadedCount: 0,
        failedCount: 0,
        conflictCount: 0,
        documentsUploaded: 0,
        isOnline: true,
        statusMessage:
            'Cloud sync disabled until SUPABASE_URL & SUPABASE_ANON_KEY are configured.',
      );
    }

    final session = await _authRepo.getStoredSession();
    if (session == null) {
      return const CloudSyncRunResult(
        uploadedCount: 0,
        downloadedCount: 0,
        failedCount: 0,
        conflictCount: 0,
        documentsUploaded: 0,
        isOnline: true,
        statusMessage: 'Sign in with Cloud Auth to sync across devices.',
      );
    }

    final deviceId = await _authRepo.getOrCreateStableDeviceId();
    final localDev = await (_db.select(_db.deviceRegistry)
          ..where((t) => t.id.equals(deviceId)))
        .getSingleOrNull();
    if (localDev != null && localDev.status == 'revoked') {
      throw const DatabaseSecurityException(
        'This device access has been revoked. Sign in again to re-authorize.',
      );
    }

    _isSyncing = true;
    var uploaded = 0;
    var downloaded = 0;
    var failed = 0;
    var conflicts = 0;

    try {
      // Phase A: Push Outbox Queue cleanly in batches
      final pending = await _queueRepo.listPendingItems(
        workspaceId: workspaceId,
        limit: batchLimit,
      );
      final now = DateTime.now().toUtc();
      final conflictedEntityIdsThisRun = <String>{};

      for (final item in pending) {
        if (item.nextAttemptAt != null && item.nextAttemptAt!.isAfter(now)) {
          continue;
        }
        try {
          final conflictDetected = await _pushOutboxItem(
            session: session,
            deviceId: deviceId,
            item: item,
          );
          if (conflictDetected) {
            conflictedEntityIdsThisRun.add(item.entityId);
            conflicts++;
          } else {
            uploaded++;
          }
        } catch (e) {
          failed++;
          final backoffSeconds = 30 * (item.retryCount + 1);
          await _queueRepo.markRetryFailed(
            queueItemId: item.id,
            errorMessage: e.toString(),
            nextAttemptAt: DateTime.now().toUtc().add(
                  Duration(seconds: backoffSeconds),
                ),
          );
        }
      }

      // Phase B: Incremental Cloud -> Local Pull (Cursor-based pagination)
      final pullRes = await _pullRemoteUpdates(
        session: session,
        workspaceId: workspaceId,
        skipConflictEntityIds: conflictedEntityIdsThisRun,
      );
      downloaded += pullRes.downloaded;
      conflicts += pullRes.conflicts;

      // Update device lastSyncAt
      final doneAt = DateTime.now().toUtc();
      await (_db.update(_db.deviceRegistry)..where((t) => t.id.equals(deviceId)))
          .write(DeviceRegistryCompanion(lastSyncAt: Value(doneAt)));

      return CloudSyncRunResult(
        uploadedCount: uploaded,
        downloadedCount: downloaded,
        failedCount: failed,
        conflictCount: conflicts,
        documentsUploaded: 0,
        isOnline: true,
        statusMessage: conflicts > 0
            ? 'Sync completed with $conflicts conflict(s) needing review.'
            : 'Synced $uploaded upload(s) and $downloaded remote update(s).',
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<bool> _pushOutboxItem({
    required CloudSessionModel session,
    required String deviceId,
    required SyncQueueItemModel item,
  }) async {
    final tableName = _mapEntityTypeToPgTable(item.entityType);
    if (tableName == null) {
      await _markOutboxSynced(item);
      return false;
    }

    final payload = Map<String, dynamic>.from(
      jsonDecode(item.payloadJson) as Map,
    );
    final localRevision = (payload['revision'] as int?) ?? 1;

    // Fetch authoritative local record columns for full relational cloud upsert.
    final fullRow = await _loadFullLocalRowForCloud(
      tableName: tableName,
      entityId: item.entityId,
      fallbackPayload: payload,
      ownerProfileId: session.profileId,
    );

    // Check remote revision before pushing to detect concurrent multi-device edits.
    final remoteRows = await _gateway.selectRows(
      accessToken: session.accessToken,
      table: tableName,
      filters: {
        'id': 'eq.${item.entityId}',
        if (tableName != 'workspaces') 'workspace_id': 'eq.${item.workspaceId}',
      },
      limit: 1,
    );

    if (remoteRows.isNotEmpty) {
      final remote = remoteRows.first;
      final remoteRev = (remote['revision'] as int?) ?? 1;
      final isFinancial =
          immutableFinancialEntityTypes.contains(item.entityType);

      final localMeta = await (_db.select(_db.syncMetadata)
            ..where(
              (t) =>
                  t.workspaceId.equals(item.workspaceId) &
                  t.entityType.equals(item.entityType) &
                  t.entityId.equals(item.entityId),
            ))
          .getSingleOrNull();
      final lastKnownRemoteRev = localMeta?.remoteRevision ?? 0;

      // Conflict condition: server evolved independently since last sync!
      final hasDiverged = remoteRev > lastKnownRemoteRev &&
          (localRevision <= remoteRev || isFinancial) &&
          !_rowsMatchKeyFields(fullRow, remote);

      if (hasDiverged) {
        await _syncRepo.recordConflict(
          workspaceId: item.workspaceId,
          entityType: item.entityType,
          entityId: item.entityId,
          localRevision: localRevision,
          remoteRevision: remoteRev,
          localPayloadJson: jsonEncode(fullRow),
          remotePayloadJson: jsonEncode(remote),
        );
        await _queueRepo.markRetryFailed(
          queueItemId: item.id,
          errorMessage: 'Conflict detected: server revision $remoteRev vs local $localRevision.',
          nextAttemptAt: DateTime.now().toUtc().add(const Duration(minutes: 5)),
        );
        return true;
      }
    }

    // 1. Upsert target table row in PostgreSQL (RLS checked server-side!)
    await _gateway.upsertRow(
      accessToken: session.accessToken,
      table: tableName,
      onConflict: 'id',
      row: {
        ...fullRow,
        'sync_status': 'synced',
      },
    );

    // 2. Record idempotent audit event in `sync_events`
    await _gateway.upsertRow(
      accessToken: session.accessToken,
      table: 'sync_events',
      onConflict: 'idempotency_key',
      row: {
        'id': IdGenerator.nextUuid(),
        'workspace_id': item.workspaceId,
        'device_id': deviceId,
        'actor_user_id': session.profileId,
        'entity_type': item.entityType,
        'entity_id': item.entityId,
        'operation': item.operation.value,
        'idempotency_key': item.idempotencyKey,
        'payload_json': fullRow,
        'server_revision': localRevision,
      },
    );

    await _markOutboxSynced(item, remoteRevision: localRevision);
    return false;
  }

  /// Ensures baseline workspace tables created locally before outbox queueing
  /// (e.g. default Cash/Bank accounts, categories) are present in Supabase
  /// without overriding conflicted or pending-outbox rows.
  Future<void> pushWorkspaceBaselineRecords({
    required CloudSessionModel session,
    required String workspaceId,
  }) async {
    final pendingIds = (await (_db.select(_db.syncQueue)
              ..where(
                (t) =>
                    t.workspaceId.equals(workspaceId) &
                    t.status.isIn(['pending', 'failed']),
              ))
            .get())
        .map((e) => e.entityId)
        .toSet();

    final accounts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull()))
        .get();
    for (final a in accounts) {
      if (pendingIds.contains(a.id)) continue;
      final row = await _loadFullLocalRowForCloud(
        tableName: 'accounts',
        entityId: a.id,
        fallbackPayload: const {},
        ownerProfileId: session.profileId,
      );
      await _gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'accounts',
        onConflict: 'id',
        row: {...row, 'sync_status': 'synced'},
      );
    }

    final categories = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull()))
        .get();
    for (final c in categories) {
      if (pendingIds.contains(c.id)) continue;
      await _gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'categories',
        onConflict: 'id',
        row: {
          'id': c.id,
          'workspace_id': c.workspaceId,
          'name': c.name,
          'name_ne': c.nameNe,
          'category_type': c.categoryType,
          'icon_name': c.iconName,
          'color_hex': c.colorHex,
          'is_system': c.isSystem,
          'created_at': c.createdAt.toUtc().toIso8601String(),
          'updated_at': c.updatedAt.toUtc().toIso8601String(),
          'revision': c.revision,
          'sync_status': 'synced',
        },
      );
    }
  }

  Future<({int downloaded, int conflicts})> _pullRemoteUpdates({
    required CloudSessionModel session,
    required String workspaceId,
    Set<String> skipConflictEntityIds = const {},
  }) async {
    var downloaded = 0;
    var conflicts = 0;

    final metaList = await _syncRepo.listMetadata(workspaceId);
    DateTime? latestCursor;
    for (final m in metaList) {
      if (m.lastSyncedAt != null &&
          (latestCursor == null || m.lastSyncedAt!.isAfter(latestCursor))) {
        latestCursor = m.lastSyncedAt;
      }
    }

    const syncTablesInOrder = [
      ('accounts', 'account'),
      ('categories', 'category'),
      ('customers', 'customer'),
      ('suppliers', 'supplier'),
      ('products', 'product'),
      ('inventory', 'inventory'),
      ('invoices', 'invoice'),
      ('invoice_items', 'invoice_item'),
      ('payments', 'payment'),
      ('transactions', 'transaction'),
      ('journal_entries', 'journal_entry'),
      ('journal_lines', 'journal_line'),
    ];

    for (final pair in syncTablesInOrder) {
      final pgTable = pair.$1;
      final entityType = pair.$2;
      final filters = <String, String>{
        'workspace_id': 'eq.$workspaceId',
        if (latestCursor != null)
          'updated_at': 'gt.${latestCursor.toIso8601String()}',
      };

      final rows = await _gateway.selectRows(
        accessToken: session.accessToken,
        table: pgTable,
        filters: filters,
        orderBy: 'updated_at.asc',
        limit: 200,
      );

      for (final remote in rows) {
        final entityId = remote['id'] as String;
        if (skipConflictEntityIds.contains(entityId)) {
          continue;
        }
        final remoteRev = (remote['revision'] as int?) ?? 1;

        final pendingLocally = await (_db.select(_db.syncQueue)
              ..where(
                (t) =>
                    t.workspaceId.equals(workspaceId) &
                    t.entityId.equals(entityId) &
                    t.status.isIn(['pending', 'failed']),
              ))
            .get();

        if (pendingLocally.isNotEmpty) {
          await _syncRepo.recordConflict(
            workspaceId: workspaceId,
            entityType: entityType,
            entityId: entityId,
            localRevision: 1,
            remoteRevision: remoteRev,
            localPayloadJson: pendingLocally.first.payloadJson,
            remotePayloadJson: jsonEncode(remote),
          );
          conflicts++;
          continue;
        }

        await applyRemoteRowLocally(
          tableName: pgTable,
          row: remote,
          remoteRevision: remoteRev,
        );
        downloaded++;
      }
    }

    return (downloaded: downloaded, conflicts: conflicts);
  }

  /// Explicitly resolves a conflict according to user choice.
  Future<void> resolveConflict({
    required SyncConflictModel conflict,
    required ConflictResolutionStrategy strategy,
  }) async {
    final session = await _authRepo.getStoredSession();
    final now = DateTime.now().toUtc();
    final isFinancial =
        immutableFinancialEntityTypes.contains(conflict.entityType);

    if (isFinancial &&
        strategy == ConflictResolutionStrategy.keepLocalCreateReversal) {
      // Financial safety: push local version cleanly as a higher revision or keep local & close conflict
      final localMap = jsonDecode(conflict.localPayloadJson) as Map<String, dynamic>;
      final nextRev = (conflict.localRevision > conflict.remoteRevision
              ? conflict.localRevision
              : conflict.remoteRevision) +
          1;
      localMap['revision'] = nextRev;
      localMap['updated_at'] = now.toIso8601String();
      if (session != null && _gateway.isConfigured) {
        final table = _mapEntityTypeToPgTable(conflict.entityType);
        if (table != null) {
          await _gateway.upsertRow(
            accessToken: session.accessToken,
            table: table,
            onConflict: 'id',
            row: localMap,
          );
        }
      }
    } else if (strategy == ConflictResolutionStrategy.acceptRemoteCreateReversal) {
      final remoteMap =
          jsonDecode(conflict.remotePayloadJson) as Map<String, dynamic>;
      final table = _mapEntityTypeToPgTable(conflict.entityType);
      if (table != null) {
        await applyRemoteRowLocally(
          tableName: table,
          row: remoteMap,
          remoteRevision: conflict.remoteRevision,
        );
      }
    }
    // For preserveBothVersions, conflict is marked resolved after user review
    // while both snapshots remain audited in sync_metadata/audit_logs.
    await (_db.update(_db.syncMetadata)
          ..where((t) => t.id.equals(conflict.metadataId)))
        .write(
      SyncMetadataCompanion(
        conflictState: const Value('resolved'),
        lastSyncedAt: Value(now),
        updatedAt: Value(now),
      ),
    );

    // Clear queued items for that conflicted entity so retry loop stops blocking.
    await (_db.update(_db.syncQueue)
          ..where(
            (t) =>
                t.workspaceId.equals(conflict.workspaceId) &
                t.entityId.equals(conflict.entityId) &
                t.status.equals('failed'),
          ))
        .write(
      SyncQueueCompanion(
        status: Value(SyncStatus.synced.value),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> _markOutboxSynced(
    SyncQueueItemModel item, {
    int? remoteRevision,
  }) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      await (_db.update(_db.syncQueue)..where((t) => t.id.equals(item.id)))
          .write(
        SyncQueueCompanion(
          status: Value(SyncStatus.synced.value),
          lastError: const Value(null),
          updatedAt: Value(now),
        ),
      );

      final meta = await (_db.select(_db.syncMetadata)
            ..where(
              (t) =>
                  t.workspaceId.equals(item.workspaceId) &
                  t.entityType.equals(item.entityType) &
                  t.entityId.equals(item.entityId),
            ))
          .getSingleOrNull();
      if (meta == null) {
        await _db.into(_db.syncMetadata).insert(
              SyncMetadataCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: item.workspaceId,
                entityType: item.entityType,
                entityId: item.entityId,
                localRevision: Value(remoteRevision ?? 1),
                remoteRevision: Value(remoteRevision ?? 1),
                lastSyncedAt: Value(now),
                updatedAt: now,
              ),
            );
      } else {
        await (_db.update(_db.syncMetadata)..where((t) => t.id.equals(meta.id)))
            .write(
          SyncMetadataCompanion(
            remoteRevision: Value(remoteRevision ?? meta.remoteRevision),
            lastSyncedAt: Value(now),
            conflictState: const Value('none'),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<Map<String, dynamic>> _loadFullLocalRowForCloud({
    required String tableName,
    required String entityId,
    required Map<String, dynamic> fallbackPayload,
    required String ownerProfileId,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    switch (tableName) {
      case 'workspaces':
        final r = await (_db.select(_db.workspaces)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'owner_user_id': ownerProfileId,
            'name': r.name,
            'workspace_type': r.workspaceType,
            'business_category': r.businessCategory,
            'currency_code': r.currencyCode,
            'is_default': r.isDefault,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      case 'accounts':
        final r = await (_db.select(_db.accounts)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'workspace_id': r.workspaceId,
            'name': r.name,
            'account_kind': r.accountKind,
            'code': r.code,
            'opening_balance_paisa': r.openingBalancePaisa,
            'current_balance_paisa': r.currentBalancePaisa,
            'currency_code': r.currencyCode,
            'is_system_account': r.isSystemAccount,
            'is_archived': r.isArchived,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      case 'transactions':
        final r = await (_db.select(_db.transactions)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'workspace_id': r.workspaceId,
            'account_id': r.accountId,
            'category_id': r.categoryId,
            'transaction_type': r.transactionType,
            'amount_paisa': r.amountPaisa,
            'description': r.description,
            'notes': r.notes,
            'destination_account_id': r.destinationAccountId,
            'transfer_group_id': r.transferGroupId,
            'transaction_date': r.transactionDate.toUtc().toIso8601String(),
            'status': r.status,
            'reversed_transaction_id': r.reversedTransactionId,
            'idempotency_key': r.idempotencyKey,
            'currency_code': r.currencyCode,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      case 'customers':
        final r = await (_db.select(_db.customers)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'workspace_id': r.workspaceId,
            'name': r.name,
            'phone': r.phone,
            'address': r.address,
            'email': r.email,
            'opening_balance_paisa': r.openingBalancePaisa,
            'receivable_balance_paisa': r.receivableBalancePaisa,
            'credit_limit_paisa': r.creditLimitPaisa,
            'is_archived': r.isArchived,
            'notes': r.notes,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      case 'invoices':
        final r = await (_db.select(_db.invoices)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'workspace_id': r.workspaceId,
            'customer_id': r.customerId,
            'supplier_id': r.supplierId,
            'invoice_number': r.invoiceNumber,
            'invoice_type': r.invoiceType,
            'subtotal_paisa': r.subtotalPaisa,
            'discount_paisa': r.discountPaisa,
            'tax_amount_paisa': r.taxAmountPaisa,
            'tax_rate_basis_points': r.taxRateBasisPoints,
            'is_tax_inclusive': r.isTaxInclusive,
            'total_amount_paisa': r.totalAmountPaisa,
            'paid_amount_paisa': r.paidAmountPaisa,
            'outstanding_amount_paisa': r.outstandingAmountPaisa,
            'status': r.status,
            'notes': r.notes,
            'issued_at': r.issuedAt.toUtc().toIso8601String(),
            'due_at': r.dueAt?.toUtc().toIso8601String(),
            'idempotency_key': r.idempotencyKey,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      case 'payments':
        final r = await (_db.select(_db.payments)
              ..where((t) => t.id.equals(entityId)))
            .getSingleOrNull();
        if (r != null) {
          return {
            'id': r.id,
            'workspace_id': r.workspaceId,
            'invoice_id': r.invoiceId,
            'customer_id': r.customerId,
            'supplier_id': r.supplierId,
            'account_id': r.accountId,
            'payment_direction': r.paymentDirection,
            'payment_method': r.paymentMethod,
            'payment_category': r.paymentCategory,
            'amount_paisa': r.amountPaisa,
            'paid_at': r.paidAt.toUtc().toIso8601String(),
            'notes': r.notes,
            'idempotency_key': r.idempotencyKey,
            'created_at': r.createdAt.toUtc().toIso8601String(),
            'updated_at': r.updatedAt.toUtc().toIso8601String(),
            'revision': r.revision,
          };
        }
      default:
        break;
    }
    return {
      ...fallbackPayload,
      'updated_at': fallbackPayload['updated_at'] ?? nowIso,
    };
  }

  /// Applies a validated remote row into SQLite without emitting an echo outbox event.
  Future<void> applyRemoteRowLocally({
    required String tableName,
    required Map<String, dynamic> row,
    required int remoteRevision,
  }) async {
    final now = DateTime.now().toUtc();
    DateTime parseDt(dynamic v) =>
        v is String ? DateTime.parse(v).toUtc() : now;

    switch (tableName) {
      case 'accounts':
        await _db.into(_db.accounts).insertOnConflictUpdate(
              AccountsCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                name: row['name'] as String,
                accountKind: row['account_kind'] as String,
                code: Value(row['code'] as String?),
                openingBalancePaisa:
                    Value((row['opening_balance_paisa'] as int?) ?? 0),
                currentBalancePaisa:
                    Value((row['current_balance_paisa'] as int?) ?? 0),
                currencyCode:
                    Value((row['currency_code'] as String?) ?? 'NPR'),
                isSystemAccount:
                    Value(row['is_system_account'] == true),
                isArchived: Value(row['is_archived'] == true),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'categories':
        await _db.into(_db.categories).insertOnConflictUpdate(
              CategoriesCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                name: row['name'] as String,
                nameNe: Value(row['name_ne'] as String?),
                categoryType: row['category_type'] as String,
                iconName: Value((row['icon_name'] as String?) ?? 'category'),
                colorHex: Value((row['color_hex'] as String?) ?? '#14593E'),
                isSystem: Value(row['is_system'] == true),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'customers':
        await _db.into(_db.customers).insertOnConflictUpdate(
              CustomersCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                name: row['name'] as String,
                phone: Value(row['phone'] as String?),
                address: Value(row['address'] as String?),
                email: Value(row['email'] as String?),
                openingBalancePaisa:
                    Value((row['opening_balance_paisa'] as int?) ?? 0),
                receivableBalancePaisa:
                    Value((row['receivable_balance_paisa'] as int?) ?? 0),
                creditLimitPaisa: Value(row['credit_limit_paisa'] as int?),
                isArchived: Value(row['is_archived'] == true),
                notes: Value(row['notes'] as String?),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'suppliers':
        await _db.into(_db.suppliers).insertOnConflictUpdate(
              SuppliersCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                name: row['name'] as String,
                phone: Value(row['phone'] as String?),
                address: Value(row['address'] as String?),
                email: Value(row['email'] as String?),
                openingBalancePaisa:
                    Value((row['opening_balance_paisa'] as int?) ?? 0),
                payableBalancePaisa:
                    Value((row['payable_balance_paisa'] as int?) ?? 0),
                isArchived: Value(row['is_archived'] == true),
                notes: Value(row['notes'] as String?),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'transactions':
        await _db.into(_db.transactions).insertOnConflictUpdate(
              TransactionsCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                accountId: row['account_id'] as String,
                categoryId: Value(row['category_id'] as String?),
                transactionType: row['transaction_type'] as String,
                amountPaisa: row['amount_paisa'] as int,
                description: row['description'] as String,
                notes: Value(row['notes'] as String?),
                destinationAccountId:
                    Value(row['destination_account_id'] as String?),
                transferGroupId: Value(row['transfer_group_id'] as String?),
                transactionDate: parseDt(row['transaction_date']),
                status: Value((row['status'] as String?) ?? 'posted'),
                reversedTransactionId:
                    Value(row['reversed_transaction_id'] as String?),
                idempotencyKey: row['idempotency_key'] as String,
                currencyCode:
                    Value((row['currency_code'] as String?) ?? 'NPR'),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'invoices':
        await _db.into(_db.invoices).insertOnConflictUpdate(
              InvoicesCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                customerId: Value(row['customer_id'] as String?),
                supplierId: Value(row['supplier_id'] as String?),
                invoiceNumber: row['invoice_number'] as String,
                invoiceType: row['invoice_type'] as String,
                subtotalPaisa: Value((row['subtotal_paisa'] as int?) ?? 0),
                discountPaisa: Value((row['discount_paisa'] as int?) ?? 0),
                taxAmountPaisa: Value((row['tax_amount_paisa'] as int?) ?? 0),
                taxRateBasisPoints:
                    Value((row['tax_rate_basis_points'] as int?) ?? 0),
                isTaxInclusive: Value(row['is_tax_inclusive'] == true),
                totalAmountPaisa: row['total_amount_paisa'] as int,
                paidAmountPaisa: Value((row['paid_amount_paisa'] as int?) ?? 0),
                outstandingAmountPaisa:
                    Value((row['outstanding_amount_paisa'] as int?) ?? 0),
                status: Value((row['status'] as String?) ?? 'posted'),
                notes: Value(row['notes'] as String?),
                issuedAt: parseDt(row['issued_at']),
                dueAt: Value(row['due_at'] != null
                    ? parseDt(row['due_at'])
                    : null),
                idempotencyKey: row['idempotency_key'] as String,
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'payments':
        await _db.into(_db.payments).insertOnConflictUpdate(
              PaymentsCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                invoiceId: Value(row['invoice_id'] as String?),
                customerId: Value(row['customer_id'] as String?),
                supplierId: Value(row['supplier_id'] as String?),
                accountId: row['account_id'] as String,
                paymentDirection: row['payment_direction'] as String,
                paymentMethod:
                    Value((row['payment_method'] as String?) ?? 'cash'),
                paymentCategory: Value(
                    (row['payment_category'] as String?) ?? 'customer_receipt'),
                amountPaisa: row['amount_paisa'] as int,
                paidAt: parseDt(row['paid_at']),
                notes: Value(row['notes'] as String?),
                idempotencyKey: row['idempotency_key'] as String,
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'journal_entries':
        await _db.into(_db.journalEntries).insertOnConflictUpdate(
              JournalEntriesCompanion.insert(
                id: row['id'] as String,
                workspaceId: row['workspace_id'] as String,
                description: row['description'] as String,
                transactionDate: parseDt(row['transaction_date']),
                status: Value((row['status'] as String?) ?? 'posted'),
                idempotencyKey: row['idempotency_key'] as String,
                reversedEntryId: Value(row['reversed_entry_id'] as String?),
                sourceEntityType: Value(row['source_entity_type'] as String?),
                sourceEntityId: Value(row['source_entity_id'] as String?),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      case 'journal_lines':
        await _db.into(_db.journalLines).insertOnConflictUpdate(
              JournalLinesCompanion.insert(
                id: row['id'] as String,
                journalEntryId: row['journal_entry_id'] as String,
                workspaceId: row['workspace_id'] as String,
                accountId: row['account_id'] as String,
                debitAmountPaisa:
                    Value((row['debit_amount_paisa'] as int?) ?? 0),
                creditAmountPaisa:
                    Value((row['credit_amount_paisa'] as int?) ?? 0),
                lineMemo: Value(row['line_memo'] as String?),
                createdAt: parseDt(row['created_at']),
                updatedAt: parseDt(row['updated_at']),
                revision: Value(remoteRevision),
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
      default:
        break;
    }

    final wsId = row['workspace_id'] as String?;
    final entityId = row['id'] as String?;
    if (wsId != null && entityId != null) {
      final entityType = _pgTableToEntityType(tableName);
      final meta = await (_db.select(_db.syncMetadata)
            ..where(
              (t) =>
                  t.workspaceId.equals(wsId) &
                  t.entityType.equals(entityType) &
                  t.entityId.equals(entityId),
            ))
          .getSingleOrNull();
      if (meta == null) {
        await _db.into(_db.syncMetadata).insert(
              SyncMetadataCompanion.insert(
                id: IdGenerator.nextUuid(),
                workspaceId: wsId,
                entityType: entityType,
                entityId: entityId,
                localRevision: Value(remoteRevision),
                remoteRevision: Value(remoteRevision),
                lastSyncedAt: Value(now),
                updatedAt: now,
              ),
            );
      } else {
        await (_db.update(_db.syncMetadata)..where((t) => t.id.equals(meta.id)))
            .write(
          SyncMetadataCompanion(
            localRevision: Value(remoteRevision),
            remoteRevision: Value(remoteRevision),
            lastSyncedAt: Value(now),
            conflictState: const Value('none'),
            updatedAt: Value(now),
          ),
        );
      }
    }
  }

  static bool _rowsMatchKeyFields(
    Map<String, dynamic> local,
    Map<String, dynamic> remote,
  ) {
    return (local['revision'] ?? 1) == (remote['revision'] ?? 1) &&
        (local['name'] == remote['name']) &&
        (local['amount_paisa'] == remote['amount_paisa']) &&
        (local['total_amount_paisa'] == remote['total_amount_paisa']);
  }

  static String? _mapEntityTypeToPgTable(String entityType) =>
      switch (entityType) {
        'workspace' || 'workspaces' => 'workspaces',
        'account' || 'accounts' => 'accounts',
        'category' || 'categories' => 'categories',
        'transaction' || 'transactions' => 'transactions',
        'budget' || 'budgets' => 'budgets',
        'savings_goal' || 'savings_goals' => 'savings_goals',
        'recurring' || 'recurring_transactions' => 'recurring_transactions',
        'customer' || 'customers' => 'customers',
        'supplier' || 'suppliers' => 'suppliers',
        'product' || 'products' => 'products',
        'inventory' => 'inventory',
        'stock_movement' || 'stock_movements' => 'stock_movements',
        'invoice' || 'invoices' => 'invoices',
        'invoice_item' || 'invoice_items' => 'invoice_items',
        'payment' || 'payments' => 'payments',
        'journal_entry' || 'journal_entries' => 'journal_entries',
        'journal_line' || 'journal_lines' => 'journal_lines',
        'audit_log' || 'audit_logs' => 'audit_logs',
        _ => null,
      };

  static String _pgTableToEntityType(String table) => switch (table) {
        'accounts' => 'account',
        'categories' => 'category',
        'customers' => 'customer',
        'suppliers' => 'supplier',
        'products' => 'product',
        'inventory' => 'inventory',
        'invoices' => 'invoice',
        'invoice_items' => 'invoice_item',
        'payments' => 'payment',
        'transactions' => 'transaction',
        'journal_entries' => 'journal_entry',
        'journal_lines' => 'journal_line',
        _ => table,
      };
}
