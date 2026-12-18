import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/accounting/data/drift_accounting_repository.dart';
import '../../features/accounting/domain/accounting_repository.dart';
import '../../features/authentication/data/local_auth_repository_impl.dart';
import '../../features/authentication/domain/local_auth_repository.dart';
import '../../features/personal_finance/data/drift_account_repository.dart';
import '../../features/personal_finance/data/drift_category_repository.dart';
import '../../features/personal_finance/data/drift_transaction_repository.dart';
import '../../features/personal_finance/domain/finance_models.dart';
import '../../features/personal_finance/domain/finance_repositories.dart';
import '../../features/synchronisation/data/drift_sync_repository.dart';
import '../../features/synchronisation/domain/sync_repository.dart';
import '../../features/workspace/data/drift_workspace_repository.dart';
import '../../features/workspace/domain/workspace_models.dart';
import '../../features/workspace/domain/workspace_repository.dart';
import '../database/app_database.dart';
import '../security/app_lock_service.dart';
import '../security/backup_restore_service.dart';
import '../security/encryption_key_service.dart';

final secretStoreProvider = Provider<KeyValueSecretStore>(
  (ref) => FlutterSecureSecretStore(),
);

final encryptionKeyServiceProvider = Provider<EncryptionKeyService>(
  (ref) => EncryptionKeyService(secretStore: ref.watch(secretStoreProvider)),
);

final appLockServiceProvider = Provider<AppLockService>(
  (ref) => AppLockService(secretStore: ref.watch(secretStoreProvider)),
);

final backupRestoreServiceProvider = Provider<BackupRestoreService>(
  (ref) => const BackupRestoreService(),
);

/// Must be overridden in `main()` (encrypted file DB) or tests (in-memory DB).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'appDatabaseProvider must be overridden at app startup or in tests.',
  );
});

final workspaceRepositoryProvider = Provider<WorkspaceRepository>(
  (ref) => DriftWorkspaceRepository(
    database: ref.watch(appDatabaseProvider),
    secretStore: ref.watch(secretStoreProvider),
  ),
);

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => DriftAccountRepository(ref.watch(appDatabaseProvider)),
);

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => DriftCategoryRepository(ref.watch(appDatabaseProvider)),
);

final transactionRepositoryProvider = Provider<TransactionRepository>(
  (ref) => DriftTransactionRepository(ref.watch(appDatabaseProvider)),
);

final accountingRepositoryProvider = Provider<AccountingRepository>(
  (ref) => DriftAccountingRepository(ref.watch(appDatabaseProvider)),
);

final syncQueueRepositoryProvider = Provider<SyncQueueRepository>(
  (ref) => DriftSyncQueueRepository(ref.watch(appDatabaseProvider)),
);

final syncRepositoryProvider = Provider<SyncRepository>(
  (ref) => DriftSyncRepository(ref.watch(appDatabaseProvider)),
);

final localAuthRepositoryProvider = Provider<LocalAuthRepository>(
  (ref) => LocalAuthRepositoryImpl(
    workspaceRepository: ref.watch(workspaceRepositoryProvider),
    appLockService: ref.watch(appLockServiceProvider),
  ),
);

final localUserProfileProvider = FutureProvider<UserProfileEntity?>((ref) {
  return ref.watch(workspaceRepositoryProvider).getLocalUserProfile();
});

final workspacesListProvider = FutureProvider<List<WorkspaceEntity>>((ref) {
  return ref.watch(workspaceRepositoryProvider).listWorkspaces();
});

class ActiveWorkspaceNotifier extends AsyncNotifier<WorkspaceEntity> {
  @override
  Future<WorkspaceEntity> build() {
    return ref.watch(workspaceRepositoryProvider).getDefaultOrFirstWorkspace();
  }

  Future<void> switchWorkspace(String workspaceId) async {
    final repo = ref.read(workspaceRepositoryProvider);
    await repo.setPersistedActiveWorkspaceId(workspaceId);
    final selected = await repo.getWorkspaceById(workspaceId);
    if (selected != null) {
      state = AsyncData(selected);
    }
  }
}

final activeWorkspaceProvider =
    AsyncNotifierProvider<ActiveWorkspaceNotifier, WorkspaceEntity>(
  ActiveWorkspaceNotifier.new,
);

/// Incremented after local mutations to refresh dashboard summaries cleanly.
final dashboardRefreshTickProvider = StateProvider<int>((ref) => 0);

final dashboardSummaryProvider =
    FutureProvider<WorkspaceDashboardSummary>((ref) async {
  ref.watch(dashboardRefreshTickProvider);
  final workspace = await ref.watch(activeWorkspaceProvider.future);
  return ref
      .watch(transactionRepositoryProvider)
      .loadDashboardSummary(workspaceId: workspace.id);
});
