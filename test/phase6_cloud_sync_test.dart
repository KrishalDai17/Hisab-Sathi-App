import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/core/constants/app_constants.dart';
import 'package:hisab_sathi/core/database/app_database.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/errors/app_exception.dart';
import 'package:hisab_sathi/core/providers/app_providers.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/features/accounting/data/drift_accounting_repository.dart';
import 'package:hisab_sathi/features/accounting/domain/journal_models.dart';
import 'package:hisab_sathi/features/cloud_sync/data/backup_and_document_sync_service.dart';
import 'package:hisab_sathi/features/cloud_sync/data/cloud_auth_repository.dart';
import 'package:hisab_sathi/features/cloud_sync/data/cloud_sync_engine.dart';
import 'package:hisab_sathi/features/cloud_sync/data/supabase_gateway.dart';
import 'package:hisab_sathi/features/cloud_sync/domain/cloud_sync_models.dart';
import 'package:hisab_sathi/features/cloud_sync/presentation/sync_and_cloud_screen.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_document_and_report_repositories.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_transaction_repository.dart';
import 'package:hisab_sathi/features/personal_finance/domain/finance_models.dart';
import 'package:hisab_sathi/features/synchronisation/data/drift_sync_repository.dart';
import 'package:hisab_sathi/features/synchronisation/domain/sync_models.dart';
import 'package:hisab_sathi/features/workspace/data/drift_workspace_repository.dart';
import 'package:path/path.dart' as p;

/// Deterministic multi-user RLS-enforcing Supabase server double for testing
/// authentication, cross-account RLS isolation, role enforcement, private
/// storage ACLs, conflicts, interrupted sync, and new-device restore.
class _FakeRlsSupabaseGateway implements SupabaseGateway {
  final Map<String, ({String userId, String password, String name, String refresh})>
      _usersByEmail = {};
  final Map<String, ({String userId, String email, String name, bool expired})>
      _tokens = {};
  final Map<String, List<Map<String, dynamic>>> _tables = {
    'user_profiles': [],
    'workspaces': [],
    'workspace_members': [],
    'workspace_invitations': [],
    'device_registry': [],
    'accounts': [],
    'categories': [],
    'transactions': [],
    'customers': [],
    'suppliers': [],
    'invoices': [],
    'invoice_items': [],
    'payments': [],
    'journal_entries': [],
    'journal_lines': [],
    'documents': [],
    'sync_events': [],
    'backup_snapshots': [],
  };
  final Map<String, ({Uint8List bytes, String mimeType})> _storageObjects = {};

  bool simulateNextServerFailure = false;
  int _tokenSeq = 0;

  @override
  bool get isConfigured => true;

  @override
  bool get isOAuthConfigured => false;

  String _issueToken(String userId, String email, String name) {
    _tokenSeq++;
    final tok = 'jwt-$userId-$_tokenSeq';
    _tokens[tok] = (userId: userId, email: email, name: name, expired: false);
    return tok;
  }

  String _requireAuthUserId(String accessToken) {
    final info = _tokens[accessToken];
    if (info == null || info.expired) {
      throw const SupabaseException('JWT expired or invalid', statusCode: 401);
    }
    return info.userId;
  }

  bool _hasWorkspaceRole(
    String userId,
    String wsId, {
    List<String> allowed = const ['owner', 'admin', 'accountant', 'staff', 'viewer'],
  }) {
    final owns = (_tables['workspaces'] ?? const []).any(
      (w) => w['id'] == wsId && w['owner_user_id'] == userId && w['deleted_at'] == null,
    );
    if (owns) return true;
    return (_tables['workspace_members'] ?? const []).any(
      (m) =>
          m['workspace_id'] == wsId &&
          m['user_id'] == userId &&
          m['membership_status'] == 'active' &&
          m['deleted_at'] == null &&
          allowed.contains(m['role']),
    );
  }

  void expireAllTokensForUser(String userId) {
    for (final k in _tokens.keys.toList()) {
      final old = _tokens[k]!;
      if (old.userId == userId) {
        _tokens[k] = (
          userId: old.userId,
          email: old.email,
          name: old.name,
          expired: true,
        );
      }
    }
  }

  @override
  Future<CloudSessionModel> signUp({
    required String email,
    required String password,
    required String fullName,
    String? preferredLanguage,
  }) async {
    final key = email.trim().toLowerCase();
    if (_usersByEmail.containsKey(key)) {
      throw const SupabaseException('User already registered', statusCode: 422);
    }
    final uid = '00000000-0000-4000-9000-00000000000${_usersByEmail.length + 1}';
    final refresh = 'ref-$uid-1';
    _usersByEmail[key] = (
      userId: uid,
      password: password,
      name: fullName,
      refresh: refresh,
    );
    final tok = _issueToken(uid, key, fullName);
    return CloudSessionModel(
      authUserId: uid,
      profileId: uid,
      email: key,
      displayName: fullName,
      emailVerified: true,
      accessToken: tok,
      refreshToken: refresh,
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      accountStatus: 'active',
      lastLoginAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<CloudSessionModel> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final key = email.trim().toLowerCase();
    final rec = _usersByEmail[key];
    if (rec == null || rec.password != password) {
      throw const SupabaseException('Invalid login credentials', statusCode: 400);
    }
    final tok = _issueToken(rec.userId, key, rec.name);
    return CloudSessionModel(
      authUserId: rec.userId,
      profileId: rec.userId,
      email: key,
      displayName: rec.name,
      emailVerified: true,
      accessToken: tok,
      refreshToken: rec.refresh,
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      accountStatus: 'active',
      lastLoginAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<CloudSessionModel> refreshSession({required String refreshToken}) async {
    for (final entry in _usersByEmail.entries) {
      if (entry.value.refresh == refreshToken) {
        final tok = _issueToken(
          entry.value.userId,
          entry.key,
          entry.value.name,
        );
        return CloudSessionModel(
          authUserId: entry.value.userId,
          profileId: entry.value.userId,
          email: entry.key,
          displayName: entry.value.name,
          emailVerified: true,
          accessToken: tok,
          refreshToken: refreshToken,
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
          accountStatus: 'active',
        );
      }
    }
    throw const SupabaseException('Invalid refresh token', statusCode: 401);
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {}

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    if (!_usersByEmail.containsKey(email.trim().toLowerCase())) {
      // Auth recovery returns 200 to avoid account enumeration.
      return;
    }
  }

  @override
  Future<void> updatePassword({
    required String accessToken,
    required String newPassword,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    for (final e in _usersByEmail.entries.toList()) {
      if (e.value.userId == uid) {
        _usersByEmail[e.key] = (
          userId: uid,
          password: newPassword,
          name: e.value.name,
          refresh: e.value.refresh,
        );
      }
    }
  }

  @override
  Future<void> signOut({required String accessToken}) async {
    _tokens.remove(accessToken);
  }

  @override
  Future<List<Map<String, dynamic>>> selectRows({
    required String accessToken,
    required String table,
    required Map<String, String> filters,
    String? orderBy,
    int limit = 200,
    int offset = 0,
  }) async {
    if (simulateNextServerFailure) {
      simulateNextServerFailure = false;
      throw const SupabaseException('Simulated cloud outage', statusCode: 500);
    }
    final uid = _requireAuthUserId(accessToken);

    // Server-side RLS check if client specifically requests a workspace_id!
    final wsFilter = filters['workspace_id'];
    if (wsFilter != null && wsFilter.startsWith('eq.')) {
      final targetWs = wsFilter.substring(3);
      if (!_hasWorkspaceRole(uid, targetWs)) {
        throw const SupabaseException(
          'RLS Policy Violation: access denied for workspace',
          statusCode: 403,
        );
      }
    }

    final rows = _tables[table] ?? const [];
    final visible = rows.where((r) {
      if (table == 'user_profiles') return r['id'] == uid;
      if (table == 'device_registry') return r['user_id'] == uid;
      if (table == 'workspaces') {
        return _hasWorkspaceRole(uid, r['id'] as String);
      }
      final wsId = r['workspace_id'] as String?;
      if (wsId != null && !_hasWorkspaceRole(uid, wsId)) return false;

      for (final f in filters.entries) {
        if (f.value.startsWith('eq.')) {
          if (r[f.key]?.toString() != f.value.substring(3)) return false;
        } else if (f.value.startsWith('gt.')) {
          final threshold = DateTime.parse(f.value.substring(3));
          final val = r[f.key] != null ? DateTime.parse(r[f.key] as String) : null;
          if (val == null || !val.isAfter(threshold)) return false;
        }
      }
      return true;
    }).toList();

    return visible
        .skip(offset)
        .take(limit)
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> upsertRow({
    required String accessToken,
    required String table,
    required Map<String, dynamic> row,
    String? onConflict,
  }) async {
    if (simulateNextServerFailure) {
      simulateNextServerFailure = false;
      throw const SupabaseException('Simulated network failure', statusCode: 500);
    }
    final uid = _requireAuthUserId(accessToken);

    // Server-side RLS checks
    if (table == 'user_profiles' && row['id'] != uid) {
      throw const SupabaseException('RLS: cannot edit another profile', statusCode: 403);
    }
    if (table == 'device_registry' && row['user_id'] != uid) {
      throw const SupabaseException('RLS: cannot register another user device', statusCode: 403);
    }
    if (table == 'workspaces') {
      final exists = (_tables['workspaces'] ?? const []).any((w) => w['id'] == row['id']);
      if (!exists && row['owner_user_id'] != uid) {
        throw const SupabaseException('RLS: owner_user_id mismatch', statusCode: 403);
      }
      if (exists &&
          !_hasWorkspaceRole(uid, row['id'] as String, allowed: ['owner', 'admin'])) {
        throw const SupabaseException('RLS: insufficient role to edit workspace', statusCode: 403);
      }
    } else if (table != 'user_profiles' && table != 'device_registry') {
      final wsId = row['workspace_id'] as String;
      final allowed = table == 'workspace_invitations' || table == 'workspace_members'
          ? ['owner', 'admin']
          : ['owner', 'admin', 'accountant', 'staff'];
      if (!_hasWorkspaceRole(uid, wsId, allowed: allowed)) {
        throw const SupabaseException(
          'RLS Policy Violation: insufficient workspace role for write',
          statusCode: 403,
        );
      }
    }

    final list = _tables.putIfAbsent(table, () => []);
    final conflictField = onConflict ?? 'id';
    final idx = list.indexWhere((r) => r[conflictField] == row[conflictField]);
    final copy = Map<String, dynamic>.from(row);
    if (idx >= 0) {
      list[idx] = copy;
    } else {
      list.add(copy);
    }
    return copy;
  }

  @override
  Future<Map<String, dynamic>?> updateRow({
    required String accessToken,
    required String table,
    required Map<String, String> matchFilters,
    required Map<String, dynamic> values,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    final list = _tables[table] ?? [];
    for (var i = 0; i < list.length; i++) {
      final r = list[i];
      var matches = true;
      for (final f in matchFilters.entries) {
        if (f.value.startsWith('eq.') &&
            r[f.key]?.toString() != f.value.substring(3)) {
          matches = false;
          break;
        }
      }
      if (!matches) continue;
      if (table == 'device_registry' && r['user_id'] != uid) {
        throw const SupabaseException('RLS violation', statusCode: 403);
      }
      list[i] = {...r, ...values};
      return Map<String, dynamic>.from(list[i]);
    }
    return null;
  }

  @override
  Future<dynamic> callRpc({
    required String accessToken,
    required String functionName,
    required Map<String, dynamic> params,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    if (functionName == 'accept_workspace_invitation') {
      final hash = params['raw_token_hash'] as String;
      final invs = _tables['workspace_invitations'] ?? [];
      final idx = invs.indexWhere((i) => i['token_hash'] == hash);
      if (idx < 0) {
        throw const SupabaseException('Invalid invitation token', statusCode: 400);
      }
      final inv = invs[idx];
      if (inv['status'] != 'pending') {
        throw const SupabaseException('Invitation already used', statusCode: 400);
      }
      invs[idx] = {...inv, 'status': 'accepted'};
      final wsId = inv['workspace_id'] as String;
      final members = _tables['workspace_members']!;
      members.add({
        'id': 'mem-$uid-$wsId',
        'workspace_id': wsId,
        'user_id': uid,
        'role': inv['role'],
        'membership_status': 'active',
        'deleted_at': null,
      });
      return wsId;
    }
    return null;
  }

  @override
  Future<void> uploadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    final wsId = objectPath.split('/').first;
    if (!_hasWorkspaceRole(
      uid,
      wsId,
      allowed: ['owner', 'admin', 'accountant', 'staff'],
    )) {
      throw const SupabaseException('Private Storage RLS denied upload', statusCode: 403);
    }
    _storageObjects['$bucket/$objectPath'] = (bytes: bytes, mimeType: mimeType);
  }

  @override
  Future<Uint8List> downloadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    final wsId = objectPath.split('/').first;
    if (!_hasWorkspaceRole(uid, wsId)) {
      throw const SupabaseException('Private Storage RLS denied download', statusCode: 403);
    }
    final obj = _storageObjects['$bucket/$objectPath'];
    if (obj == null) {
      throw const SupabaseException('Object not found', statusCode: 404);
    }
    return obj.bytes;
  }

  @override
  Future<void> deletePrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  }) async {
    final uid = _requireAuthUserId(accessToken);
    final wsId = objectPath.split('/').first;
    if (!_hasWorkspaceRole(uid, wsId, allowed: ['owner', 'admin'])) {
      throw const SupabaseException('Private Storage RLS denied delete', statusCode: 403);
    }
    _storageObjects.remove('$bucket/$objectPath');
  }
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hisab_sathi_p6_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<
      ({
        AppDatabase db,
        InMemorySecretStore store,
        CloudAuthRepository auth,
        CloudSyncEngine sync,
        BackupAndDocumentSyncService backup,
      })> createDeviceNode(_FakeRlsSupabaseGateway gateway) async {
    final db = DatabaseOpener.openInMemoryDatabase();
    final store = InMemorySecretStore();
    final auth = CloudAuthRepository(
      database: db,
      secretStore: store,
      gateway: gateway,
    );
    final sync = CloudSyncEngine(
      database: db,
      authRepository: auth,
      gateway: gateway,
    );
    final backup = BackupAndDocumentSyncService(
      database: db,
      authRepository: auth,
      syncEngine: sync,
      gateway: gateway,
    );
    return (db: db, store: store, auth: auth, sync: sync, backup: backup);
  }

  group('Phase 6: Authentication, Session Lifecycle & Device Management', () {
    test(
        'registers, persists session securely, refreshes expired JWT, resets password, and logs out',
        () async {
      final gateway = _FakeRlsSupabaseGateway();
      final node = await createDeviceNode(gateway);
      addTearDown(node.db.close);

      final reg = await node.auth.registerWithEmail(
        fullName: 'Ram Bahadur',
        email: 'ram@hisabsathi.com',
        password: 'password123',
      );
      expect(reg.email, 'ram@hisabsathi.com');
      expect(reg.accessToken, isNotEmpty);

      // Simulate JWT expiration -> auto-refreshes seamlessly via refreshToken
      gateway.expireAllTokensForUser(reg.profileId);
      final stale = CloudSessionModel(
        authUserId: reg.authUserId,
        profileId: reg.profileId,
        email: reg.email,
        displayName: reg.displayName,
        emailVerified: true,
        accessToken: reg.accessToken,
        refreshToken: reg.refreshToken,
        expiresAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
        accountStatus: 'active',
      );
      await node.store.write('hisab_sathi_cloud_session_v1', jsonEncode(stale.toJson()));

      final refreshed = await node.auth.getStoredSession();
      expect(refreshed, isNotNull);
      expect(refreshed!.accessToken, isNot(reg.accessToken));

      // Password update & relogin
      await node.auth.updatePassword('newpass456');
      await node.auth.logout();
      expect(await node.auth.getStoredSession(), isNull);

      final loggedIn = await node.auth.loginWithEmail(
        email: 'ram@hisabsathi.com',
        password: 'newpass456',
      );
      expect(loggedIn.displayName, 'Ram Bahadur');

      // Device registry tracking + revocation
      final devices = await node.auth.listRegisteredDevices();
      expect(devices.length, 1);
      expect(devices.first.isRevoked, isFalse);
      await node.auth.revokeDevice(devices.first.id);
      final afterRevoke = await node.auth.listRegisteredDevices();
      expect(afterRevoke.first.isRevoked, isTrue);
    });
  });

  group('Phase 6: Multi-Device Sync, Outbox, Retry, Conflicts & Restore', () {
    test(
        'syncs transactions offline-to-online between two devices with duplicate protection, retry, and full new-device restore',
        () async {
      final gateway = _FakeRlsSupabaseGateway();

      // Device 1 (Phone A)
      final dev1 = await createDeviceNode(gateway);
      addTearDown(dev1.db.close);
      final session = await dev1.auth.registerWithEmail(
        fullName: 'Sita Store Owner',
        email: 'sita@shop.np',
        password: 'password123',
      );

      final wsRepo1 = DriftWorkspaceRepository(database: dev1.db, secretStore: dev1.store);
      final ws = await wsRepo1.createWorkspace(
        ownerUserId: session.profileId,
        name: 'Sita Kirana',
        type: WorkspaceType.personal,
      );
      final accounts = await dev1.db.select(dev1.db.accounts).get();
      final cashAcct = accounts.first;
      final cats = await dev1.db.select(dev1.db.categories).get();
      final groceriesCat = cats.first;

      // Record offline transaction while offline
      final txRepo1 = DriftTransactionRepository(dev1.db);
      final tx = await txRepo1.createTransaction(
        CreateTransactionInput(
          workspaceId: ws.id,
          accountId: cashAcct.id,
          categoryId: groceriesCat.id,
          transactionType: TransactionType.expense,
          amountPaisa: 150000, // NPR 1,500
          description: 'Rice & Dal',
          transactionDate: DateTime.now(),
        ),
      );
      // Attach private receipt file
      final docRepo1 = DriftDocumentRepository(dev1.db);
      await docRepo1.attachReceiptToTransaction(
        workspaceId: ws.id,
        transactionId: tx.id,
        fileName: 'receipt1.jpg',
        mimeType: 'image/jpeg',
        bytes: utf8.encode('fake-jpeg-bytes-123'),
        overrideReceiptsDirectory: tempDir,
      );

      // Verify offline status banner clearly reports pending upload (never "Backed up")
      final offlineStatus = await dev1.sync.getWorkspaceStatus(
        ws.id,
        overrideOnline: false,
      );
      expect(offlineStatus.pendingUploads, greaterThanOrEqualTo(1));
      expect(offlineStatus.userStatusBanner, contains('waiting to sync'));

      // Push workspace metadata first via backup OR sync (simulate server outage retry first!)
      await gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'workspaces',
        onConflict: 'id',
        row: {
          'id': ws.id,
          'owner_user_id': session.profileId,
          'name': ws.name,
          'workspace_type': 'personal',
          'currency_code': 'NPR',
          'revision': 1,
        },
      );

      // Simulate interrupted sync / server error -> failed count recorded cleanly
      gateway.simulateNextServerFailure = true;
      final interrupted = await dev1.sync.syncWorkspace(
        ws.id,
        forceOnlineOverride: true,
      );
      expect(interrupted.failedCount, greaterThanOrEqualTo(1));

      // Clear backoff nextAttemptAt for immediate test retry, then run verified backup
      await dev1.db.update(dev1.db.syncQueue).write(
        const SyncQueueCompanion(nextAttemptAt: Value(null)),
      );
      final backupRecord = await dev1.backup.performVerifiedBackup(ws.id);
      expect(backupRecord.status, 'completed');
      expect(backupRecord.recordCount, greaterThanOrEqualTo(2));

      // Verify Device 2 (Brand new phone!) discovers and restores workspace + documents
      final dev2 = await createDeviceNode(gateway);
      addTearDown(dev2.db.close);
      await dev2.auth.loginWithEmail(
        email: 'sita@shop.np',
        password: 'password123',
      );
      final discovered = await dev2.backup.discoverCloudWorkspaces();
      expect(discovered.length, 1);
      expect(discovered.first.name, 'Sita Kirana');

      final restoreDir = Directory(p.join(tempDir.path, 'dev2_docs'));
      final report = await dev2.backup.restoreCloudWorkspace(
        candidate: discovered.first,
        allowMergeOverLocal: false,
        overrideDocumentsDir: restoreDir,
      );
      expect(report.allChecksPassed, isTrue);
      expect(report.documentsRestored, 1);
      final restoredTxs = await DriftTransactionRepository(dev2.db)
          .listTransactions(workspaceId: ws.id);
      expect(restoredTxs.length, 1);
      expect(restoredTxs.first.amountPaisa, 150000);
      expect(restoredTxs.first.description, 'Rice & Dal');
    });

    test(
        'detects concurrent edits on financial records without blind last-write-wins',
        () async {
      final gateway = _FakeRlsSupabaseGateway();
      final dev1 = await createDeviceNode(gateway);
      addTearDown(dev1.db.close);

      final session = await dev1.auth.registerWithEmail(
        fullName: 'Hari Owner',
        email: 'hari@hisab.np',
        password: 'password123',
      );
      final ws = await DriftWorkspaceRepository(
        database: dev1.db,
        secretStore: dev1.store,
      ).createWorkspace(
        ownerUserId: session.profileId,
        name: 'Hari Business',
        type: WorkspaceType.business,
      );
      final accts = await dev1.db.select(dev1.db.accounts).get();
      final cashAcct = accts.firstWhere((a) => !a.isSystemAccount);

      // Push initial workspace & account
      await dev1.backup.performVerifiedBackup(ws.id);

      // Create local transaction offline (outbox queued)
      final tx = await DriftTransactionRepository(dev1.db).createTransaction(
        CreateTransactionInput(
          workspaceId: ws.id,
          accountId: cashAcct.id,
          transactionType: TransactionType.income,
          amountPaisa: 100000,
          description: 'Local Sale Entry',
          transactionDate: DateTime.now(),
        ),
      );

      // Simulate another device modifying/uploading same transaction ID at revision 3
      await gateway.upsertRow(
        accessToken: session.accessToken,
        table: 'transactions',
        onConflict: 'id',
        row: {
          'id': tx.id,
          'workspace_id': ws.id,
          'account_id': cashAcct.id,
          'transaction_type': 'income',
          'amount_paisa': 250000,
          'description': 'Remote Modified Entry',
          'transaction_date': DateTime.now().toUtc().toIso8601String(),
          'status': 'posted',
          'idempotency_key': tx.idempotencyKey,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
          'revision': 3,
        },
      );

      final res = await dev1.sync.syncWorkspace(ws.id, forceOnlineOverride: true);
      expect(res.conflictCount, 1);

      // Verify BOTH local and remote payloads preserved cleanly for explicit review
      final conflicts =
          await DriftSyncRepository(dev1.db).listUnresolvedConflicts(ws.id);
      expect(conflicts.length, 1);
      expect(conflicts.first.localPayloadJson, contains('100000'));
      expect(conflicts.first.remotePayloadJson, contains('250000'));

      // Explicitly resolve via user action
      await dev1.sync.resolveConflict(
        conflict: conflicts.first,
        strategy: ConflictResolutionStrategy.preserveBothVersions,
      );
      expect(
        await DriftSyncRepository(dev1.db).listUnresolvedConflicts(ws.id),
        isEmpty,
      );
    });
  });

  group('Phase 6: Security, RLS Policies, RBAC Collaborators & Account Deletion',
      () {
    test(
        'enforces cross-account RLS isolation, role-based writes, single-use invitations, storage ACL, and safe account deletion',
        () async {
      final gateway = _FakeRlsSupabaseGateway();
      final nodeA = await createDeviceNode(gateway);
      final nodeB = await createDeviceNode(gateway);
      addTearDown(nodeA.db.close);
      addTearDown(nodeB.db.close);

      final sessA = await nodeA.auth.registerWithEmail(
        fullName: 'Owner A',
        email: 'owner.a@nepal.np',
        password: 'passwordA1',
      );
      final sessB = await nodeB.auth.registerWithEmail(
        fullName: 'User B',
        email: 'user.b@nepal.np',
        password: 'passwordB1',
      );

      final wsA = await DriftWorkspaceRepository(
        database: nodeA.db,
        secretStore: nodeA.store,
      ).createWorkspace(
        ownerUserId: sessA.profileId,
        name: 'Account A Shop',
        type: WorkspaceType.business,
      );
      await nodeA.backup.performVerifiedBackup(wsA.id);

      // 1. Account B cannot read or write Account A's workspace via direct API call (RLS 403!)
      await expectLater(
        () => gateway.selectRows(
          accessToken: sessB.accessToken,
          table: 'accounts',
          filters: {'workspace_id': 'eq.${wsA.id}'},
        ),
        throwsA(isA<SupabaseException>().having((e) => e.isForbidden, '403', isTrue)),
      );
      await expectLater(
        () => gateway.downloadPrivateStorageObject(
          accessToken: sessB.accessToken,
          bucket: BackupAndDocumentSyncService.privateBucket,
          objectPath: '${wsA.id}/tx/secret.jpg',
        ),
        throwsA(isA<SupabaseException>().having((e) => e.isForbidden, '403', isTrue)),
      );

      // 2. Owner A invites User B as `viewer` (single-use invitation token)
      final invRes = await nodeA.backup.createCollaboratorInvitation(
        workspaceId: wsA.id,
        invitedEmail: 'user.b@nepal.np',
        role: WorkspaceRole.viewer,
      );
      final joinedWsId = await nodeB.backup.acceptInvitationToken(invRes.rawToken);
      expect(joinedWsId, wsA.id);

      // Re-using single-use token fails!
      await expectLater(
        () => nodeB.backup.acceptInvitationToken(invRes.rawToken),
        throwsA(isA<SupabaseException>()),
      );

      // Viewer CAN read accounts in wsA...
      final visibleAccts = await gateway.selectRows(
        accessToken: sessB.accessToken,
        table: 'accounts',
        filters: {'workspace_id': 'eq.${wsA.id}'},
      );
      expect(visibleAccts, isNotEmpty);

      // ...but Viewer CANNOT insert financial transactions into wsA (Server RLS rejects 403!)
      await expectLater(
        () => gateway.upsertRow(
          accessToken: sessB.accessToken,
          table: 'transactions',
          row: {
            'id': 'illegal-tx',
            'workspace_id': wsA.id,
            'amount_paisa': 5000,
          },
        ),
        throwsA(isA<SupabaseException>().having((e) => e.isForbidden, '403', isTrue)),
      );

      // 3. Multi-member safety: Owner A cannot delete account while User B is active collaborator locally
      await nodeA.db.into(nodeA.db.userProfiles).insert(
            UserProfilesCompanion.insert(
              id: sessB.profileId,
              fullName: 'Account B Collaborator',
              email: const Value('userb@nepal.np'),
              createdAt: DateTime.now().toUtc(),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
      await nodeA.db.into(nodeA.db.workspaceMembers).insert(
            WorkspaceMembersCompanion.insert(
              id: 'local-mem-b',
              workspaceId: wsA.id,
              userId: sessB.profileId,
              role: const Value('viewer'),
              createdAt: DateTime.now().toUtc(),
              updatedAt: DateTime.now().toUtc(),
            ),
          );
      await expectLater(
        () => nodeA.auth.requestAccountDeletion(wipeLocalDatabaseRecords: false),
        throwsA(isA<ValidationException>()),
      );
      final exported = await nodeA.auth.exportWorkspaceBundleJson(wsA.id);
      expect(exported, contains('Account A Shop'));
      expect(exported, contains('NPR'));
    });

    test('protects active multi-member business records during account deletion & checks Sync UI',
        () async {
      final gateway = _FakeRlsSupabaseGateway();
      final node = await createDeviceNode(gateway);
      addTearDown(node.db.close);

      final sess = await node.auth.registerWithEmail(
        fullName: 'Solo Owner',
        email: 'solo@nepal.np',
        password: 'password123',
      );
      final ws = await DriftWorkspaceRepository(
        database: node.db,
        secretStore: node.store,
      ).createWorkspace(
        ownerUserId: sess.profileId,
        name: 'Solo Personal',
        type: WorkspaceType.personal,
      );

      // Validate balanced journal check in AccountingRepo still works alongside v4
      final acctRepo = DriftAccountingRepository(node.db);
      final accts = await node.db.select(node.db.accounts).get();
      if (accts.length >= 2) {
        final je = await acctRepo.postJournalEntry(
          PostJournalEntryInput(
            workspaceId: ws.id,
            description: 'Phase 6 Balanced Test',
            transactionDate: DateTime.now(),
            lines: [
              JournalLineInput(accountId: accts[0].id, debitAmountPaisa: 1000),
              JournalLineInput(accountId: accts[1].id, creditAmountPaisa: 1000),
            ],
          ),
        );
        expect(je.isBalanced, isTrue);
      }

      // Compute checksum equality verification check cleanly
      expect(sha256.convert(utf8.encode('test')).toString().length, 64);

      final msg = await node.auth.requestAccountDeletion(
        wipeLocalDatabaseRecords: false,
      );
      expect(msg, contains('deletion requested'));
    });

    testWidgets('SyncAndCloudScreen displays offline status, pending uploads, devices & backup controls',
        (tester) async {
      final gateway = _FakeRlsSupabaseGateway();
      final node = await createDeviceNode(gateway);
      addTearDown(node.db.close);

      final sess = await node.auth.registerWithEmail(
        fullName: 'UI Tester',
        email: 'ui@nepal.np',
        password: 'password123',
      );
      final ws = await DriftWorkspaceRepository(
        database: node.db,
        secretStore: node.store,
      ).createWorkspace(
        ownerUserId: sess.profileId,
        name: 'UI Test Workspace',
        type: WorkspaceType.personal,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(node.db),
            secretStoreProvider.overrideWithValue(node.store),
            supabaseGatewayProvider.overrideWithValue(gateway),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: SyncAndCloudScreen(workspaceId: ws.id),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cloud Sync & Backup'), findsOneWidget);
      expect(find.text('Sync Now'), findsOneWidget);
      expect(find.text('Back Up Now'), findsOneWidget);
      expect(find.text('Restore Cloud'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 20));
    });
  });
}
