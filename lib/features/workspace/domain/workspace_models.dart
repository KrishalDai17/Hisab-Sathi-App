import '../../../core/constants/app_constants.dart';

class UserProfileEntity {
  const UserProfileEntity({
    required this.id,
    required this.fullName,
    this.email,
    this.phone,
    required this.preferredLanguage,
    required this.isLocalOnly,
    this.authSubjectId,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
  });

  final String id;
  final String fullName;
  final String? email;
  final String? phone;
  final String preferredLanguage;

  /// Explicitly distinguishes a local-only profile from a verified cloud identity.
  final bool isLocalOnly;
  final String? authSubjectId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;
}

class WorkspaceEntity {
  const WorkspaceEntity({
    required this.id,
    required this.ownerUserId,
    required this.name,
    required this.workspaceType,
    this.businessCategory,
    required this.currencyCode,
    required this.isDefault,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
    this.deletedAt,
  });

  final String id;
  final String ownerUserId;
  final String name;
  final WorkspaceType workspaceType;
  final String? businessCategory;
  final String currencyCode;
  final bool isDefault;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;
  final DateTime? deletedAt;

  bool get isBusiness => workspaceType == WorkspaceType.business;
}

class WorkspaceMemberEntity {
  const WorkspaceMemberEntity({
    required this.id,
    required this.workspaceId,
    required this.userId,
    required this.role,
    required this.membershipStatus,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
  });

  final String id;
  final String workspaceId;
  final String userId;
  final String role;
  final String membershipStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
}

class WorkspaceSettingsEntity {
  const WorkspaceSettingsEntity({
    required this.id,
    required this.workspaceId,
    required this.fiscalYearStartMonth,
    required this.dateCalendar,
    required this.budgetAlertThresholdPercent,
    required this.appLockEnabled,
    required this.updatedAt,
    required this.revision,
  });

  final String id;
  final String workspaceId;
  final int fiscalYearStartMonth;
  final String dateCalendar;
  final int budgetAlertThresholdPercent;
  final bool appLockEnabled;
  final DateTime updatedAt;
  final int revision;
}
