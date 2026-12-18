import '../../../core/security/app_lock_service.dart';
import '../../workspace/domain/workspace_repository.dart';
import '../domain/local_auth_repository.dart';

class LocalAuthRepositoryImpl implements LocalAuthRepository {
  LocalAuthRepositoryImpl({
    required WorkspaceRepository workspaceRepository,
    required AppLockService appLockService,
  })  : _workspaceRepository = workspaceRepository,
        _appLockService = appLockService;

  final WorkspaceRepository _workspaceRepository;
  final AppLockService _appLockService;

  @override
  Future<LocalAuthState> loadLocalSession() async {
    final profile = await _workspaceRepository.getLocalUserProfile();
    final lockEnabled = await _appLockService.isAppLockEnabled();
    return LocalAuthState(
      userId: profile?.id ?? 'local-user',
      displayName: profile?.fullName ?? 'Ram Kumar',
      isLocalOnly: profile?.isLocalOnly ?? true,
      isAppLockEnabled: lockEnabled,
      isUnlocked: !lockEnabled,
    );
  }

  @override
  Future<void> enableAppLock(String pin) => _appLockService.setPin(pin);

  @override
  Future<bool> unlockWithPin(String pin) => _appLockService.verifyPin(pin);

  @override
  Future<void> disableAppLock() => _appLockService.disablePin();
}
