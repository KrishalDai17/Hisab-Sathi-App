import '../../../core/constants/app_constants.dart';

enum WorkspaceRole {
  owner('owner', 'Owner'),
  admin('admin', 'Admin'),
  accountant('accountant', 'Accountant'),
  staff('staff', 'Staff'),
  viewer('viewer', 'Viewer');

  const WorkspaceRole(this.value, this.label);
  final String value;
  final String label;

  static WorkspaceRole fromValue(String raw) => values.firstWhere(
        (e) => e.value == raw,
        orElse: () => WorkspaceRole.viewer,
      );

  bool get canManageMembers =>
      this == WorkspaceRole.owner || this == WorkspaceRole.admin;
  bool get canEditSettings =>
      this == WorkspaceRole.owner || this == WorkspaceRole.admin;
  bool get canWriteTransactions =>
      this != WorkspaceRole.viewer;
  bool get canManageInventory =>
      this != WorkspaceRole.viewer;
}

class CloudSessionModel {
  const CloudSessionModel({
    required this.authUserId,
    required this.profileId,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    required this.emailVerified,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.accountStatus,
    this.lastLoginAt,
  });

  final String authUserId;
  final String profileId;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final bool emailVerified;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String accountStatus;
  final DateTime? lastLoginAt;

  bool get isExpired => DateTime.now().toUtc().isAfter(expiresAt);

  Map<String, dynamic> toJson() => {
        'authUserId': authUserId,
        'profileId': profileId,
        'email': email,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'emailVerified': emailVerified,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt.toIso8601String(),
        'accountStatus': accountStatus,
        'lastLoginAt': lastLoginAt?.toIso8601String(),
      };

  factory CloudSessionModel.fromJson(Map<String, dynamic> json) =>
      CloudSessionModel(
        authUserId: json['authUserId'] as String,
        profileId: json['profileId'] as String,
        email: json['email'] as String,
        displayName: (json['displayName'] as String?) ?? 'User',
        avatarUrl: json['avatarUrl'] as String?,
        emailVerified: json['emailVerified'] == true,
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String,
        expiresAt: DateTime.parse(json['expiresAt'] as String).toUtc(),
        accountStatus: (json['accountStatus'] as String?) ?? 'active',
        lastLoginAt: json['lastLoginAt'] != null
            ? DateTime.parse(json['lastLoginAt'] as String).toUtc()
            : null,
      );
}

class CloudDeviceModel {
  const CloudDeviceModel({
    required this.id,
    required this.userId,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    required this.status,
    this.lastSyncAt,
    required this.lastSeenAt,
  });

  final String id;
  final String userId;
  final String deviceName;
  final String platform;
  final String appVersion;
  final String status; // active | revoked
  final DateTime? lastSyncAt;
  final DateTime lastSeenAt;

  bool get isRevoked => status == 'revoked';
}

class CloudBackupRecordModel {
  const CloudBackupRecordModel({
    required this.id,
    required this.userId,
    required this.workspaceId,
    required this.status,
    required this.recordCount,
    required this.checksumSha256,
    this.errorMessage,
    required this.startedAt,
    this.completedAt,
  });

  final String id;
  final String userId;
  final String workspaceId;
  final String status; // pending | completed | failed | interrupted
  final int recordCount;
  final String checksumSha256;
  final String? errorMessage;
  final DateTime startedAt;
  final DateTime? completedAt;
}

class CloudSyncRunResult {
  const CloudSyncRunResult({
    required this.uploadedCount,
    required this.downloadedCount,
    required this.failedCount,
    required this.conflictCount,
    required this.documentsUploaded,
    required this.isOnline,
    this.statusMessage,
  });

  final int uploadedCount;
  final int downloadedCount;
  final int failedCount;
  final int conflictCount;
  final int documentsUploaded;
  final bool isOnline;
  final String? statusMessage;
}

class CloudWorkspaceCandidate {
  const CloudWorkspaceCandidate({
    required this.workspaceId,
    required this.name,
    required this.workspaceType,
    required this.ownerUserId,
    required this.updatedAt,
  });

  final String workspaceId;
  final String name;
  final WorkspaceType workspaceType;
  final String ownerUserId;
  final DateTime updatedAt;
}

class RestoreValidationReport {
  const RestoreValidationReport({
    required this.workspaceId,
    required this.restoredRecordCount,
    required this.journalEntryCount,
    required this.balancedJournalsVerified,
    required this.foreignKeysVerified,
    required this.inventoryConsistent,
    required this.documentsRestored,
    required this.warnings,
    required this.restoredAt,
  });

  final String workspaceId;
  final int restoredRecordCount;
  final int journalEntryCount;
  final bool balancedJournalsVerified;
  final bool foreignKeysVerified;
  final bool inventoryConsistent;
  final int documentsRestored;
  final List<String> warnings;
  final DateTime restoredAt;

  bool get allChecksPassed =>
      balancedJournalsVerified && foreignKeysVerified && inventoryConsistent;
}

class CloudSyncStatusSnapshot {
  const CloudSyncStatusSnapshot({
    required this.workspaceId,
    required this.isConfigured,
    required this.isSignedIn,
    required this.isOnline,
    required this.pendingUploads,
    required this.failedUploads,
    required this.unresolvedConflicts,
    this.lastSyncedAt,
    this.latestBackup,
  });

  final String workspaceId;
  final bool isConfigured;
  final bool isSignedIn;
  final bool isOnline;
  final int pendingUploads;
  final int failedUploads;
  final int unresolvedConflicts;
  final DateTime? lastSyncedAt;
  final CloudBackupRecordModel? latestBackup;

  String get userStatusBanner {
    if (!isOnline) {
      return pendingUploads > 0
          ? 'Offline mode. Your records are saved on this device. $pendingUploads changes are waiting to sync.'
          : 'Offline mode. Your records are saved safely on this device.';
    }
    if (!isSignedIn) {
      return 'Local-only mode. Sign in with Supabase Cloud Auth to enable backup & multi-device sync.';
    }
    if (unresolvedConflicts > 0) {
      return '$unresolvedConflicts sync conflict(s) require your review.';
    }
    if (failedUploads > 0) {
      return '$failedUploads change(s) failed to sync. Tap Retry Failed Sync.';
    }
    if (pendingUploads > 0) {
      return 'Your records are saved on this device. $pendingUploads changes are waiting to sync.';
    }
    if (latestBackup?.status == 'completed') {
      return 'All local changes synced and verified in cloud backup.';
    }
    return 'Synced with cloud; tap Back Up Now to store a verified snapshot.';
  }
}

class WorkspaceInvitationInfo {
  const WorkspaceInvitationInfo({
    required this.id,
    required this.workspaceId,
    required this.invitedEmail,
    required this.role,
    required this.status,
    required this.expiresAt,
  });

  final String id;
  final String workspaceId;
  final String invitedEmail;
  final WorkspaceRole role;
  final String status;
  final DateTime expiresAt;
}

class SupabaseException implements Exception {
  const SupabaseException(
    this.message, {
    this.statusCode,
    this.code,
  });

  final String message;
  final int? statusCode;
  final String? code;

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isConflict => statusCode == 409;
  bool get isNetworkError => statusCode == null || statusCode == 0;

  @override
  String toString() =>
      'SupabaseException(${statusCode ?? "net"}): $message';
}
