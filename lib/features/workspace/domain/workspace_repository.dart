import '../../../core/constants/app_constants.dart';
import 'workspace_models.dart';

/// Repository boundary for user profiles, Personal/Business workspaces,
/// and active workspace switching.
abstract interface class WorkspaceRepository {
  Future<UserProfileEntity?> getLocalUserProfile();

  Future<UserProfileEntity> upsertLocalProfile({
    required String fullName,
    String? email,
    String? phone,
    String preferredLanguage = 'en',
  });

  Future<List<WorkspaceEntity>> listWorkspaces();

  Stream<List<WorkspaceEntity>> watchWorkspaces();

  Future<WorkspaceEntity?> getWorkspaceById(String workspaceId);

  Future<WorkspaceEntity> getDefaultOrFirstWorkspace();

  Future<WorkspaceEntity> createWorkspace({
    required String ownerUserId,
    required String name,
    required WorkspaceType type,
    String? businessCategory,
  });

  Future<List<WorkspaceMemberEntity>> listMembers(String workspaceId);

  Future<WorkspaceSettingsEntity?> getSettings(String workspaceId);

  Future<String?> getPersistedActiveWorkspaceId();

  Future<void> setPersistedActiveWorkspaceId(String workspaceId);
}
