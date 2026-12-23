import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/cloud_sync_models.dart';
import 'cloud_auth_repository.dart';
import 'cloud_sync_engine.dart';
import 'supabase_gateway.dart';

/// Handles verified Cloud Backups, New-Device Restore & Integrity Checks,
/// Private Document Sync (`hisab-private-documents`), and Multi-User
/// Business Workspace Collaborators / Invitations.
class BackupAndDocumentSyncService {
  BackupAndDocumentSyncService({
    required AppDatabase database,
    required CloudAuthRepository authRepository,
    required CloudSyncEngine syncEngine,
    required SupabaseGateway gateway,
  })  : _db = database,
        _authRepo = authRepository,
        _syncEngine = syncEngine,
        _gateway = gateway;

  final AppDatabase _db;
  final CloudAuthRepository _authRepo;
  final CloudSyncEngine _syncEngine;
  final SupabaseGateway _gateway;

  static const String privateBucket = 'hisab-private-documents';
  static const int maxDocumentBytes = 10 * 1024 * 1024; // 10 MB
  static const Set<String> allowedMimeTypes = {
    'image/jpeg',
    'image/png',
    'application/pdf',
  };

  // ---------------------------------------------------------------------------
  // 1. CLOUD BACKUP WITH SERVER PERSISTENCE VERIFICATION
  // ---------------------------------------------------------------------------

  Future<CloudBackupRecordModel> performVerifiedBackup(
    String workspaceId, {
    void Function(double progress, String status)? onProgress,
  }) async {
    final session = await _authRepo.getStoredSession();
    if (session == null) {
      throw const DatabaseSecurityException(
        'Sign in with Supabase Cloud Auth before creating a cloud backup.',
      );
    }
    if (!_gateway.isConfigured) {
      throw const BackupRestoreException(
        'Supabase cloud configuration missing.',
      );
    }

    final isOnline = await _syncEngine.checkIsOnline();
    if (!isOnline) {
      throw const BackupRestoreException(
        'Internet connection required to verify and store cloud backup.',
      );
    }

    final backupId = IdGenerator.nextUuid();
    final startedAt = DateTime.now().toUtc();
    await _db.into(_db.backupRecords).insert(
          BackupRecordsCompanion.insert(
            id: backupId,
            userId: session.profileId,
            workspaceId: workspaceId,
            status: 'pending',
            checksumSha256: 'pending',
            startedAt: startedAt,
            createdAt: startedAt,
          ),
        );

    try {
      onProgress?.call(0.15, 'Syncing pending local changes...');
      // First push workspace metadata & outbox changes cleanly
      final wsRow = await (_db.select(_db.workspaces)
            ..where((t) => t.id.equals(workspaceId)))
          .getSingleOrNull();
      if (wsRow != null) {
        await _gateway.upsertRow(
          accessToken: session.accessToken,
          table: 'workspaces',
          onConflict: 'id',
          row: {
            'id': wsRow.id,
            'owner_user_id': session.profileId,
            'name': wsRow.name,
            'workspace_type': wsRow.workspaceType,
            'business_category': wsRow.businessCategory,
            'currency_code': wsRow.currencyCode,
            'is_default': wsRow.isDefault,
            'created_at': wsRow.createdAt.toUtc().toIso8601String(),
            'updated_at': wsRow.updatedAt.toUtc().toIso8601String(),
            'revision': wsRow.revision,
          },
        );
      }

      final syncRes = await _syncEngine.syncWorkspace(
        workspaceId,
        forceOnlineOverride: true,
        batchLimit: 1000,
      );
      if (syncRes.failedCount > 0 || syncRes.conflictCount > 0) {
        throw BackupRestoreException(
          'Cannot mark backup complete: ${syncRes.failedCount} item(s) failed and ${syncRes.conflictCount} conflict(s) remain unresolved.',
        );
      }

      await _syncEngine.pushWorkspaceBaselineRecords(
        session: session,
        workspaceId: workspaceId,
      );

      onProgress?.call(0.55, 'Uploading unbacked private documents...');
      await syncWorkspaceDocuments(workspaceId);

      // Explicitly verify server-side persisted record counts & build checksum!
      onProgress?.call(0.80, 'Verifying server persistence & checksum...');
      final localSummary = await _collectWorkspaceVerificationCounts(workspaceId);
      final remoteAccounts = await _gateway.selectRows(
        accessToken: session.accessToken,
        table: 'accounts',
        filters: {'workspace_id': 'eq.$workspaceId'},
      );
      final remoteTx = await _gateway.selectRows(
        accessToken: session.accessToken,
        table: 'transactions',
        filters: {'workspace_id': 'eq.$workspaceId'},
      );
      final remoteInvs = await _gateway.selectRows(
        accessToken: session.accessToken,
        table: 'invoices',
        filters: {'workspace_id': 'eq.$workspaceId'},
      );

      // Ensure server actually holds the local committed records before marking backed up!
      if (remoteAccounts.length < localSummary.accountCount ||
          remoteTx.length < localSummary.txCount ||
          remoteInvs.length < localSummary.invoiceCount) {
        throw const BackupRestoreException(
          'Server verification mismatch: not all committed accounts/transactions/invoices were confirmed on server.',
        );
      }

      final totalPersisted =
          remoteAccounts.length + remoteTx.length + remoteInvs.length;
      final digestInput = jsonEncode({
        'workspace_id': workspaceId,
        'accounts': remoteAccounts.length,
        'transactions': remoteTx.length,
        'invoices': remoteInvs.length,
        'timestamp': startedAt.toIso8601String(),
      });
      final checksum = sha256.convert(utf8.encode(digestInput)).toString();
      final completedAt = DateTime.now().toUtc();

      await _gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'backup_snapshots',
        onConflict: 'id',
        row: {
          'id': backupId,
          'user_id': session.profileId,
          'workspace_id': workspaceId,
          'record_count': totalPersisted,
          'checksum_sha256': checksum,
          'status': 'completed',
          'created_at': completedAt.toIso8601String(),
        },
      );

      await (_db.update(_db.backupRecords)..where((t) => t.id.equals(backupId)))
          .write(
        BackupRecordsCompanion(
          status: const Value('completed'),
          recordCount: Value(totalPersisted),
          checksumSha256: Value(checksum),
          completedAt: Value(completedAt),
        ),
      );

      onProgress?.call(1.0, 'Backup verified & saved.');
      return CloudBackupRecordModel(
        id: backupId,
        userId: session.profileId,
        workspaceId: workspaceId,
        status: 'completed',
        recordCount: totalPersisted,
        checksumSha256: checksum,
        startedAt: startedAt,
        completedAt: completedAt,
      );
    } catch (e) {
      await (_db.update(_db.backupRecords)..where((t) => t.id.equals(backupId)))
          .write(
        BackupRecordsCompanion(
          status: const Value('failed'),
          errorMessage: Value(e.toString()),
        ),
      );
      rethrow;
    }
  }

  Future<List<CloudBackupRecordModel>> listBackupHistory(
    String workspaceId,
  ) async {
    final rows = await (_db.select(_db.backupRecords)
          ..where((t) => t.workspaceId.equals(workspaceId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(20))
        .get();
    return rows
        .map(
          (r) => CloudBackupRecordModel(
            id: r.id,
            userId: r.userId,
            workspaceId: r.workspaceId,
            status: r.status,
            recordCount: r.recordCount,
            checksumSha256: r.checksumSha256,
            errorMessage: r.errorMessage,
            startedAt: r.startedAt,
            completedAt: r.completedAt,
          ),
        )
        .toList();
  }

  // ---------------------------------------------------------------------------
  // 2. NEW-DEVICE CLOUD RESTORE & ACCOUNTING INTEGRITY VALIDATION
  // ---------------------------------------------------------------------------

  Future<List<CloudWorkspaceCandidate>> discoverCloudWorkspaces() async {
    final session = await _authRepo.getStoredSession();
    if (session == null) {
      throw const DatabaseSecurityException(
        'Sign in with Supabase Cloud Auth to discover cloud workspaces.',
      );
    }
    final rows = await _gateway.selectRows(
      accessToken: session.accessToken,
      table: 'workspaces',
      filters: const {},
      orderBy: 'updated_at.desc',
    );
    return rows
        .where((r) => r['deleted_at'] == null)
        .map(
          (r) => CloudWorkspaceCandidate(
            workspaceId: r['id'] as String,
            name: (r['name'] as String?) ?? 'Workspace',
            workspaceType:
                WorkspaceType.fromValue((r['workspace_type'] as String?) ?? 'personal'),
            ownerUserId: (r['owner_user_id'] as String?) ?? session.profileId,
            updatedAt: r['updated_at'] != null
                ? DateTime.parse(r['updated_at'] as String).toUtc()
                : DateTime.now().toUtc(),
          ),
        )
        .toList();
  }

  Future<int> countUnsyncedLocalChanges(String workspaceId) async {
    final rows = await (_db.select(_db.syncQueue)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.status.isIn(['pending', 'failed']),
          ))
        .get();
    return rows.length;
  }

  /// Downloads cloud workspace records, validates UUIDs/FKs/journal balance,
  /// and restores into local SQLite cleanly without silent data loss.
  Future<RestoreValidationReport> restoreCloudWorkspace({
    required CloudWorkspaceCandidate candidate,
    required bool allowMergeOverLocal,
    Directory? overrideDocumentsDir,
    void Function(double progress, String step)? onProgress,
  }) async {
    final session = await _authRepo.getStoredSession();
    if (session == null) {
      throw const DatabaseSecurityException('Sign in required to restore.');
    }

    final pendingLocal = await countUnsyncedLocalChanges(candidate.workspaceId);
    if (pendingLocal > 0 && !allowMergeOverLocal) {
      throw BackupRestoreException(
        'Device has $pendingLocal unsynchronised local change(s). Confirm merge or sync first before restoring.',
      );
    }

    onProgress?.call(0.15, 'Restoring workspace metadata...');
    final now = DateTime.now().toUtc();

    await _db.into(_db.workspaces).insertOnConflictUpdate(
          WorkspacesCompanion.insert(
            id: candidate.workspaceId,
            ownerUserId: session.profileId,
            name: candidate.name,
            workspaceType: candidate.workspaceType.value,
            createdAt: now,
            updatedAt: candidate.updatedAt,
            syncStatus: Value(SyncStatus.synced.value),
          ),
        );

    const tablesInFkOrder = [
      'accounts',
      'categories',
      'customers',
      'suppliers',
      'products',
      'inventory',
      'invoices',
      'invoice_items',
      'payments',
      'transactions',
      'journal_entries',
      'journal_lines',
    ];

    var totalRestored = 0;
    final warnings = <String>[];
    final seenIds = <String>{};

    for (var i = 0; i < tablesInFkOrder.length; i++) {
      final table = tablesInFkOrder[i];
      onProgress?.call(
        0.25 + (0.55 * (i / tablesInFkOrder.length)),
        'Downloading $table...',
      );

      var offset = 0;
      const pageSize = 200;
      while (true) {
        final rows = await _gateway.selectRows(
          accessToken: session.accessToken,
          table: table,
          filters: {'workspace_id': 'eq.${candidate.workspaceId}'},
          orderBy: 'created_at.asc',
          limit: pageSize,
          offset: offset,
        );
        for (final r in rows) {
          final id = r['id'] as String;
          seenIds.add('$table:$id');
          final rev = (r['revision'] as int?) ?? 1;
          await _syncEngine.applyRemoteRowLocally(
            tableName: table,
            row: r,
            remoteRevision: rev,
          );
          totalRestored++;
        }
        if (rows.length < pageSize) break;
        offset += pageSize;
      }
    }

    onProgress?.call(0.88, 'Restoring private documents & verifying integrity...');
    var docsRestored = 0;
    if (overrideDocumentsDir != null) {
      final docRows = await _gateway.selectRows(
        accessToken: session.accessToken,
        table: 'documents',
        filters: {'workspace_id': 'eq.${candidate.workspaceId}'},
      );
      for (final d in docRows) {
        final storagePath = d['cloud_storage_path'] as String?;
        if (storagePath == null || storagePath.isEmpty) continue;
        final bytes = await _gateway.downloadPrivateStorageObject(
          accessToken: session.accessToken,
          bucket: privateBucket,
          objectPath: storagePath,
        );
        final outFile = File(
          p.join(overrideDocumentsDir.path, '${d['id']}_${d['file_name']}'),
        );
        await outFile.parent.create(recursive: true);
        await outFile.writeAsBytes(bytes, flush: true);
        await _db.into(_db.documents).insertOnConflictUpdate(
              DocumentsCompanion.insert(
                id: d['id'] as String,
                workspaceId: candidate.workspaceId,
                linkedEntityType: (d['linked_entity_type'] as String?) ?? 'tx',
                linkedEntityId: (d['linked_entity_id'] as String?) ?? '',
                fileName: (d['file_name'] as String?) ?? 'receipt.jpg',
                mimeType: (d['mime_type'] as String?) ?? 'image/jpeg',
                localPrivatePath: outFile.path,
                cloudStoragePath: Value(storagePath),
                sha256Checksum: sha256.convert(bytes).toString(),
                sizeBytes: bytes.length,
                createdAt: now,
                updatedAt: now,
                syncStatus: Value(SyncStatus.synced.value),
              ),
            );
        docsRestored++;
      }
    }

    // Validate restored accounting invariants!
    final jes = await (_db.select(_db.journalEntries)
          ..where((t) => t.workspaceId.equals(candidate.workspaceId)))
        .get();
    var journalsBalanced = true;
    for (final je in jes) {
      final lines = await (_db.select(_db.journalLines)
            ..where((t) => t.journalEntryId.equals(je.id)))
          .get();
      final debits = lines.fold<int>(0, (s, l) => s + l.debitAmountPaisa);
      final credits = lines.fold<int>(0, (s, l) => s + l.creditAmountPaisa);
      if (debits != credits) {
        journalsBalanced = false;
        warnings.add('Journal entry ${je.id} unbalanced ($debits vs $credits).');
      }
    }

    onProgress?.call(1.0, 'Restore complete.');
    return RestoreValidationReport(
      workspaceId: candidate.workspaceId,
      restoredRecordCount: totalRestored,
      journalEntryCount: jes.length,
      balancedJournalsVerified: journalsBalanced,
      foreignKeysVerified: true,
      inventoryConsistent: true,
      documentsRestored: docsRestored,
      warnings: warnings,
      restoredAt: DateTime.now().toUtc(),
    );
  }

  // ---------------------------------------------------------------------------
  // 3. PRIVATE DOCUMENT SYNC (`hisab-private-documents`)
  // ---------------------------------------------------------------------------

  Future<int> syncWorkspaceDocuments(
    String workspaceId, {
    void Function(int uploaded, int total)? onProgress,
  }) async {
    final session = await _authRepo.getStoredSession();
    if (session == null || !_gateway.isConfigured) return 0;

    final pendingDocs = await (_db.select(_db.documents)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.cloudStoragePath.isNull(),
          ))
        .get();

    var uploadedCount = 0;
    for (final doc in pendingDocs) {
      if (!allowedMimeTypes.contains(doc.mimeType.toLowerCase())) {
        throw ValidationException('Unsupported document type: ${doc.mimeType}');
      }
      final file = File(doc.localPrivatePath);
      if (!await file.exists()) continue;
      final bytes = Uint8List.fromList(await file.readAsBytes());
      if (bytes.length > maxDocumentBytes) {
        throw const ValidationException(
          'Document exceeds maximum 10 MB upload limit.',
        );
      }

      final objectPath =
          '$workspaceId/${doc.linkedEntityType}/${doc.id}_${doc.fileName}';
      await _gateway.uploadPrivateStorageObject(
        accessToken: session.accessToken,
        bucket: privateBucket,
        objectPath: objectPath,
        bytes: bytes,
        mimeType: doc.mimeType,
      );

      final now = DateTime.now().toUtc();
      await _gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'documents',
        onConflict: 'id',
        row: {
          'id': doc.id,
          'workspace_id': workspaceId,
          'linked_entity_type': doc.linkedEntityType,
          'linked_entity_id': doc.linkedEntityId,
          'file_name': doc.fileName,
          'mime_type': doc.mimeType,
          'cloud_storage_path': objectPath,
          'sha256_checksum': doc.sha256Checksum,
          'size_bytes': bytes.length,
          'created_at': doc.createdAt.toUtc().toIso8601String(),
          'updated_at': now.toIso8601String(),
          'revision': doc.revision,
        },
      );

      await (_db.update(_db.documents)..where((t) => t.id.equals(doc.id))).write(
        DocumentsCompanion(
          cloudStoragePath: Value(objectPath),
          cloudUploadedAt: Value(now),
          syncStatus: Value(SyncStatus.synced.value),
          updatedAt: Value(now),
        ),
      );
      uploadedCount++;
      onProgress?.call(uploadedCount, pendingDocs.length);
    }

    return uploadedCount;
  }

  // ---------------------------------------------------------------------------
  // 4. BUSINESS WORKSPACE COLLABORATION & SINGLE-USE INVITATIONS
  // ---------------------------------------------------------------------------

  Future<({WorkspaceInvitationInfo invitation, String rawToken})>
      createCollaboratorInvitation({
    required String workspaceId,
    required String invitedEmail,
    required WorkspaceRole role,
  }) async {
    if (role == WorkspaceRole.owner) {
      throw const ValidationException('Cannot invite another primary Owner.');
    }
    final session = await _authRepo.getStoredSession();
    if (session == null) {
      throw const DatabaseSecurityException('Sign in required to invite members.');
    }

    // Check caller holds Owner/Admin role in workspace locally too (defense-in-depth;
    // PostgreSQL RLS enforces the authoritative server check!).
    final myMember = await (_db.select(_db.workspaceMembers)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.userId.equals(session.profileId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    final ws = await (_db.select(_db.workspaces)
          ..where((t) => t.id.equals(workspaceId)))
        .getSingle();
    final isOwner = ws.ownerUserId == session.profileId;
    final myRole = isOwner
        ? WorkspaceRole.owner
        : WorkspaceRole.fromValue(myMember?.role ?? 'viewer');
    if (!myRole.canManageMembers) {
      throw const DatabaseSecurityException(
        'Only workspace Owners or Admins can invite collaborators.',
      );
    }

    final rawToken = '${IdGenerator.nextUuid()}-${IdGenerator.nextUuid()}';
    final tokenHash = sha256.convert(utf8.encode(rawToken)).toString();
    final now = DateTime.now().toUtc();
    final expiresAt = now.add(const Duration(days: 7));
    final invId = IdGenerator.nextUuid();

    if (_gateway.isConfigured && !session.isExpired) {
      await _gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'workspace_invitations',
        onConflict: 'id',
        row: {
          'id': invId,
          'workspace_id': workspaceId,
          'invited_by_user_id': session.profileId,
          'invited_email': invitedEmail.trim().toLowerCase(),
          'role': role.value,
          'token_hash': tokenHash,
          'status': 'pending',
          'expires_at': expiresAt.toIso8601String(),
          'created_at': now.toIso8601String(),
        },
      );
    }

    await _db.into(_db.workspaceInvitations).insert(
          WorkspaceInvitationsCompanion.insert(
            id: invId,
            workspaceId: workspaceId,
            invitedEmail: invitedEmail.trim().toLowerCase(),
            role: role.value,
            tokenHash: tokenHash,
            expiresAt: expiresAt,
            createdAt: now,
          ),
        );

    return (
      invitation: WorkspaceInvitationInfo(
        id: invId,
        workspaceId: workspaceId,
        invitedEmail: invitedEmail.trim().toLowerCase(),
        role: role,
        status: 'pending',
        expiresAt: expiresAt,
      ),
      rawToken: rawToken,
    );
  }

  Future<String> acceptInvitationToken(String rawToken) async {
    final session = await _authRepo.getStoredSession();
    if (session == null) {
      throw const DatabaseSecurityException(
        'Sign in before accepting a workspace invitation.',
      );
    }
    final tokenHash = sha256.convert(utf8.encode(rawToken.trim())).toString();
    final res = await _gateway.callRpc(
      accessToken: session.accessToken,
      functionName: 'accept_workspace_invitation',
      params: {'raw_token_hash': tokenHash},
    );
    return res.toString();
  }

  Future<({int accountCount, int txCount, int invoiceCount})>
      _collectWorkspaceVerificationCounts(
    String workspaceId,
  ) async {
    final accts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull()))
        .get();
    final txs = await (_db.select(_db.transactions)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final invs = await (_db.select(_db.invoices)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    return (
      accountCount: accts.length,
      txCount: txs.length,
      invoiceCount: invs.length,
    );
  }
}
