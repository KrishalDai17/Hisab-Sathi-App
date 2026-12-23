import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/security/encryption_key_service.dart';
import '../../../core/security/safe_logger.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/cloud_sync_models.dart';
import 'supabase_gateway.dart';

class CloudAuthRepository {
  CloudAuthRepository({
    required AppDatabase database,
    required KeyValueSecretStore secretStore,
    required SupabaseGateway gateway,
  })  : _db = database,
        _secretStore = secretStore,
        _gateway = gateway;

  final AppDatabase _db;
  final KeyValueSecretStore _secretStore;
  final SupabaseGateway _gateway;

  static const String _sessionStorageKey = 'hisab_sathi_cloud_session_v1';
  static const String _currentAppVersion = '1.0.0+1';

  bool get isConfigured => _gateway.isConfigured;
  bool get isOAuthConfigured => _gateway.isOAuthConfigured;

  Future<CloudSessionModel?> getStoredSession({bool autoRefresh = true}) async {
    final raw = await _secretStore.read(_sessionStorageKey);
    if (raw == null || raw.isEmpty) return null;

    CloudSessionModel session;
    try {
      session = CloudSessionModel.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      await _secretStore.delete(_sessionStorageKey);
      return null;
    }

    if (session.isExpired && autoRefresh && _gateway.isConfigured) {
      try {
        final refreshed = await _gateway.refreshSession(
          refreshToken: session.refreshToken,
        );
        await _persistSessionAndProfile(refreshed);
        return refreshed;
      } on SupabaseException catch (e) {
        if (e.isUnauthorized || e.statusCode == 400) {
          // Refresh token invalidated or expired -> clear session gracefully.
          await _secretStore.delete(_sessionStorageKey);
          return null;
        }
        // Network offline while refreshing: keep local session readable so
        // offline workspace remains accessible until connectivity returns.
        return session;
      } catch (_) {
        return session;
      }
    }
    return session;
  }

  Future<CloudSessionModel> registerWithEmail({
    required String fullName,
    required String email,
    required String password,
    String preferredLanguage = 'en',
  }) async {
    final trimmedName = fullName.trim();
    final trimmedEmail = email.trim();
    if (trimmedName.isEmpty || !trimmedEmail.contains('@')) {
      throw const ValidationException('Enter a valid name and email address.');
    }
    if (password.length < 6) {
      throw const ValidationException(
        'Password must be at least 6 characters.',
      );
    }

    final session = await _gateway.signUp(
      email: trimmedEmail,
      password: password,
      fullName: trimmedName,
      preferredLanguage: preferredLanguage,
    );
    await _persistSessionAndProfile(session);
    await registerCurrentDevice(session);
    SafeLogger.info('CloudAuth', 'Cloud account registered');
    return session;
  }

  Future<CloudSessionModel> loginWithEmail({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (!trimmedEmail.contains('@') || password.isEmpty) {
      throw const ValidationException('Enter a valid email and password.');
    }

    final session = await _gateway.signInWithPassword(
      email: trimmedEmail,
      password: password,
    );
    await _persistSessionAndProfile(session);
    await registerCurrentDevice(session);
    SafeLogger.info('CloudAuth', 'Cloud login succeeded');
    return session;
  }

  Future<void> resendVerificationEmail(String email) =>
      _gateway.resendVerificationEmail(email: email.trim());

  Future<void> sendPasswordReset(String email) {
    final trimmed = email.trim();
    if (!trimmed.contains('@')) {
      throw const ValidationException('Enter a valid registered email.');
    }
    return _gateway.sendPasswordResetEmail(email: trimmed);
  }

  Future<void> updatePassword(String newPassword) async {
    if (newPassword.length < 6) {
      throw const ValidationException(
        'New password must be at least 6 characters.',
      );
    }
    final session = await getStoredSession();
    if (session == null || session.isExpired) {
      throw const DatabaseSecurityException(
        'Active authenticated session required to update password.',
      );
    }
    await _gateway.updatePassword(
      accessToken: session.accessToken,
      newPassword: newPassword,
    );
  }

  Future<void> logout({bool revokeRemoteSession = true}) async {
    final raw = await _secretStore.read(_sessionStorageKey);
    if (raw != null && revokeRemoteSession) {
      try {
        final session = CloudSessionModel.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
        await _gateway.signOut(accessToken: session.accessToken);
      } catch (_) {}
    }
    await _secretStore.delete(_sessionStorageKey);
  }

  Future<String> getOrCreateStableDeviceId() async {
    final existing = await _secretStore.read(AppConstants.defaultDeviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = IdGenerator.nextUuid();
    await _secretStore.write(AppConstants.defaultDeviceIdKey, generated);
    return generated;
  }

  Future<CloudDeviceModel> registerCurrentDevice(
    CloudSessionModel session, {
    String? customDeviceName,
  }) async {
    final deviceId = await getOrCreateStableDeviceId();
    final now = DateTime.now().toUtc();
    final platform = Platform.operatingSystem;
    final deviceName = customDeviceName ??
        '${Platform.operatingSystem[0].toUpperCase()}${Platform.operatingSystem.substring(1)} Device';

    final existing = await (_db.select(_db.deviceRegistry)
          ..where((t) => t.id.equals(deviceId)))
        .getSingleOrNull();

    if (existing == null) {
      await _db.into(_db.deviceRegistry).insert(
            DeviceRegistryCompanion.insert(
              id: deviceId,
              userId: session.profileId,
              deviceName: deviceName,
              platform: platform,
              appVersion: const Value(_currentAppVersion),
              status: const Value('active'),
              lastSeenAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          );
    } else {
      await (_db.update(_db.deviceRegistry)
            ..where((t) => t.id.equals(deviceId)))
          .write(
        DeviceRegistryCompanion(
          userId: Value(session.profileId),
          deviceName: Value(deviceName),
          platform: Value(platform),
          appVersion: const Value(_currentAppVersion),
          lastSeenAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    }

    if (_gateway.isConfigured && session.accessToken.isNotEmpty) {
      try {
        await _gateway.upsertRow(
          accessToken: session.accessToken,
          table: 'device_registry',
          onConflict: 'id',
          row: {
            'id': deviceId,
            'user_id': session.profileId,
            'device_name': deviceName,
            'platform': platform,
            'app_version': _currentAppVersion,
            'status': existing?.status ?? 'active',
            'last_seen_at': now.toIso8601String(),
            'updated_at': now.toIso8601String(),
          },
        );
      } catch (_) {
        // Offline device registration stays local and syncs later.
      }
    }

    final updated = await (_db.select(_db.deviceRegistry)
          ..where((t) => t.id.equals(deviceId)))
        .getSingle();
    return _mapDevice(updated);
  }

  Future<List<CloudDeviceModel>> listRegisteredDevices() async {
    final session = await getStoredSession();
    if (session != null && _gateway.isConfigured && !session.isExpired) {
      try {
        final rows = await _gateway.selectRows(
          accessToken: session.accessToken,
          table: 'device_registry',
          filters: {'user_id': 'eq.${session.profileId}'},
          orderBy: 'last_seen_at.desc',
        );
        final now = DateTime.now().toUtc();
        for (final r in rows) {
          final id = r['id'] as String;
          await _db.into(_db.deviceRegistry).insertOnConflictUpdate(
                DeviceRegistryCompanion.insert(
                  id: id,
                  userId: session.profileId,
                  deviceName: (r['device_name'] as String?) ?? 'Device',
                  platform: (r['platform'] as String?) ?? 'unknown',
                  appVersion: Value((r['app_version'] as String?) ?? '1.0.0'),
                  status: Value((r['status'] as String?) ?? 'active'),
                  lastSyncAt: Value(
                    r['last_sync_at'] != null
                        ? DateTime.parse(r['last_sync_at'] as String).toUtc()
                        : null,
                  ),
                  lastSeenAt: r['last_seen_at'] != null
                      ? DateTime.parse(r['last_seen_at'] as String).toUtc()
                      : now,
                  createdAt: r['created_at'] != null
                      ? DateTime.parse(r['created_at'] as String).toUtc()
                      : now,
                  updatedAt: r['updated_at'] != null
                      ? DateTime.parse(r['updated_at'] as String).toUtc()
                      : now,
                  syncStatus: Value(SyncStatus.synced.value),
                ),
              );
        }
      } catch (_) {}
    }

    final local = await (_db.select(_db.deviceRegistry)
          ..orderBy([(t) => OrderingTerm.desc(t.lastSeenAt)]))
        .get();
    return local.map(_mapDevice).toList();
  }

  Future<void> revokeDevice(String deviceId) async {
    final session = await getStoredSession();
    final now = DateTime.now().toUtc();
    await (_db.update(_db.deviceRegistry)..where((t) => t.id.equals(deviceId)))
        .write(
      DeviceRegistryCompanion(
        status: const Value('revoked'),
        updatedAt: Value(now),
      ),
    );
    if (session != null && _gateway.isConfigured && !session.isExpired) {
      await _gateway.updateRow(
        accessToken: session.accessToken,
        table: 'device_registry',
        matchFilters: {'id': 'eq.$deviceId', 'user_id': 'eq.${session.profileId}'},
        values: {
          'status': 'revoked',
          'updated_at': now.toIso8601String(),
        },
      );
    }
  }

  /// Requests cloud account deletion while protecting co-members' legitimate
  /// shared business accounting records.
  Future<String> requestAccountDeletion({
    required bool wipeLocalDatabaseRecords,
  }) async {
    final session = await getStoredSession();
    if (session == null) {
      throw const ValidationException('Sign in to request cloud account deletion.');
    }

    // Check if the user owns any shared business workspace with other active members.
    final ownedWorkspaces = await (_db.select(_db.workspaces)
          ..where(
            (t) =>
                t.ownerUserId.equals(session.profileId) &
                t.workspaceType.equals('business') &
                t.deletedAt.isNull(),
          ))
        .get();

    for (final ws in ownedWorkspaces) {
      final otherMembers = await (_db.select(_db.workspaceMembers)
            ..where(
              (t) =>
                  t.workspaceId.equals(ws.id) &
                  t.userId.isNotValue(session.profileId) &
                  t.membershipStatus.equals('active') &
                  t.deletedAt.isNull(),
            ))
          .get();
      if (otherMembers.isNotEmpty) {
        throw ValidationException(
          'Business workspace "${ws.name}" has ${otherMembers.length} other active collaborator(s). Transfer ownership or revoke access before deleting your account.',
        );
      }
    }

    final now = DateTime.now().toUtc();
    if (_gateway.isConfigured && !session.isExpired) {
      await _gateway.updateRow(
        accessToken: session.accessToken,
        table: 'user_profiles',
        matchFilters: {'id': 'eq.${session.profileId}'},
        values: {
          'account_status': 'deletion_requested',
          'updated_at': now.toIso8601String(),
        },
      );
    }

    await (_db.update(_db.userProfiles)
          ..where((t) => t.id.equals(session.profileId)))
        .write(
      UserProfilesCompanion(
        accountStatus: const Value('deletion_requested'),
        updatedAt: Value(now),
      ),
    );

    if (wipeLocalDatabaseRecords) {
      await _db.transaction(() async {
        await _db.delete(_db.syncQueue).go();
        await _db.delete(_db.syncMetadata).go();
        await _db.delete(_db.deviceRegistry).go();
      });
    }

    await logout(revokeRemoteSession: true);
    return 'Cloud account deletion requested. Personal cloud data is queued for removal under retention policy while multi-member ledger history remains protected.';
  }

  /// Exports authorized Personal + Business records to JSON string cleanly.
  Future<String> exportWorkspaceBundleJson(String workspaceId) async {
    final ws = await (_db.select(_db.workspaces)
          ..where((t) => t.id.equals(workspaceId)))
        .getSingleOrNull();
    if (ws == null) {
      throw NotFoundException('Workspace $workspaceId not found.');
    }

    final accounts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final txs = await (_db.select(_db.transactions)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final invoices = await (_db.select(_db.invoices)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final customers = await (_db.select(_db.customers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final suppliers = await (_db.select(_db.suppliers)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();

    return const JsonEncoder.withIndent('  ').convert({
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'currency': AppConstants.defaultCurrency,
      'workspace': {
        'id': ws.id,
        'name': ws.name,
        'type': ws.workspaceType,
      },
      'accounts': accounts
          .map((a) => {
                'id': a.id,
                'name': a.name,
                'kind': a.accountKind,
                'balance_paisa': a.currentBalancePaisa,
              })
          .toList(),
      'transactions': txs
          .map((t) => {
                'id': t.id,
                'type': t.transactionType,
                'amount_paisa': t.amountPaisa,
                'description': t.description,
                'date': t.transactionDate.toIso8601String(),
                'status': t.status,
              })
          .toList(),
      'invoices': invoices
          .map((i) => {
                'id': i.id,
                'number': i.invoiceNumber,
                'type': i.invoiceType,
                'total_paisa': i.totalAmountPaisa,
                'paid_paisa': i.paidAmountPaisa,
                'outstanding_paisa': i.outstandingAmountPaisa,
                'status': i.status,
              })
          .toList(),
      'customers': customers
          .map((c) => {
                'id': c.id,
                'name': c.name,
                'receivable_paisa': c.receivableBalancePaisa,
              })
          .toList(),
      'suppliers': suppliers
          .map((s) => {
                'id': s.id,
                'name': s.name,
                'payable_paisa': s.payableBalancePaisa,
              })
          .toList(),
    });
  }

  Future<void> _persistSessionAndProfile(CloudSessionModel session) async {
    await _secretStore.write(_sessionStorageKey, jsonEncode(session.toJson()));
    final now = DateTime.now().toUtc();

    final existing = await (_db.select(_db.userProfiles)
          ..where((t) => t.id.equals(session.profileId)))
        .getSingleOrNull();
    if (existing == null) {
      await _db.into(_db.userProfiles).insert(
            UserProfilesCompanion.insert(
              id: session.profileId,
              fullName: session.displayName,
              email: Value(session.email),
              isLocalOnly: const Value(false),
              authSubjectId: Value(session.authUserId),
              avatarUrl: Value(session.avatarUrl),
              accountStatus: Value(session.accountStatus),
              lastLoginAt: Value(session.lastLoginAt ?? now),
              createdAt: now,
              updatedAt: now,
              syncStatus: Value(SyncStatus.synced.value),
            ),
          );
    } else {
      await (_db.update(_db.userProfiles)
            ..where((t) => t.id.equals(session.profileId)))
          .write(
        UserProfilesCompanion(
          fullName: Value(session.displayName),
          email: Value(session.email),
          isLocalOnly: const Value(false),
          authSubjectId: Value(session.authUserId),
          accountStatus: Value(session.accountStatus),
          lastLoginAt: Value(session.lastLoginAt ?? now),
          updatedAt: Value(now),
          syncStatus: Value(SyncStatus.synced.value),
        ),
      );
    }

    if (_gateway.isConfigured && session.accessToken.isNotEmpty) {
      try {
        await _gateway.upsertRow(
          accessToken: session.accessToken,
          table: 'user_profiles',
          onConflict: 'id',
          row: {
            'id': session.profileId,
            'auth_subject_id': session.authUserId,
            'full_name': session.displayName,
            'email': session.email,
            'is_local_only': false,
            'account_status': session.accountStatus,
            'last_login_at': (session.lastLoginAt ?? now).toIso8601String(),
            'updated_at': now.toIso8601String(),
          },
        );
      } catch (_) {}
    }
  }

  CloudDeviceModel _mapDevice(DeviceRegistryRow r) => CloudDeviceModel(
        id: r.id,
        userId: r.userId,
        deviceName: r.deviceName,
        platform: r.platform,
        appVersion: r.appVersion,
        status: r.status,
        lastSyncAt: r.lastSyncAt,
        lastSeenAt: r.lastSeenAt,
      );
}
