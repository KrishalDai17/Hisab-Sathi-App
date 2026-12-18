class LocalAuthState {
  const LocalAuthState({
    required this.userId,
    required this.displayName,
    required this.isLocalOnly,
    required this.isAppLockEnabled,
    required this.isUnlocked,
  });

  final String userId;
  final String displayName;
  final bool isLocalOnly;
  final bool isAppLockEnabled;
  final bool isUnlocked;
}

abstract interface class LocalAuthRepository {
  Future<LocalAuthState> loadLocalSession();
  Future<void> enableAppLock(String pin);
  Future<bool> unlockWithPin(String pin);
  Future<void> disableAppLock();
}
