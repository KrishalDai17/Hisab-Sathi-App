import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/accounting/data/drift_accounting_repository.dart';
import '../../features/accounting/domain/accounting_repository.dart';
import '../../features/ai_assistant/data/ai_assistant_service.dart';
import '../../features/ai_assistant/data/ai_nlu_and_provider_service.dart';
import '../../features/ai_assistant/data/financial_action_engine.dart';
import '../../features/ai_assistant/data/financial_query_service.dart';
import '../../features/ai_assistant/data/speech_to_text_service.dart';
import '../../features/ai_assistant/data/text_to_speech_service.dart';
import '../../features/authentication/data/local_auth_repository_impl.dart';
import '../../features/authentication/domain/local_auth_repository.dart';
import '../../features/business/data/drift_business_report_repository.dart';
import '../../features/business/data/drift_business_settings_repository.dart';
import '../../features/business/data/drift_customer_and_supplier_repositories.dart';
import '../../features/business/data/drift_inventory_repository.dart';
import '../../features/business/data/drift_invoice_and_payment_repository.dart';
import '../../features/business/domain/business_models.dart';
import '../../features/business/domain/business_repositories.dart';
import '../../features/cloud_sync/data/backup_and_document_sync_service.dart';
import '../../features/cloud_sync/data/cloud_auth_repository.dart';
import '../../features/cloud_sync/data/cloud_sync_engine.dart';
import '../../features/cloud_sync/data/supabase_gateway.dart';
import '../../features/cloud_sync/domain/cloud_sync_models.dart';
import '../../features/personal_finance/data/drift_account_repository.dart';
import '../../features/personal_finance/data/drift_budget_repository.dart';
import '../../features/personal_finance/data/drift_category_repository.dart';
import '../../features/personal_finance/data/drift_document_and_report_repositories.dart';
import '../../features/personal_finance/data/drift_recurring_repository.dart';
import '../../features/personal_finance/data/drift_savings_goal_repository.dart';
import '../../features/personal_finance/data/drift_transaction_repository.dart';
import '../../features/personal_finance/domain/finance_models.dart';
import '../../features/personal_finance/domain/finance_repositories.dart';
import '../../features/synchronisation/data/drift_sync_repository.dart';
import '../../features/synchronisation/domain/sync_repository.dart';
import '../../features/workspace/data/drift_workspace_repository.dart';
import '../../features/workspace/domain/workspace_models.dart';
import '../../features/workspace/domain/workspace_repository.dart';
import '../constants/app_constants.dart';
import '../database/app_database.dart';
import '../database/seed_data.dart';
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

final budgetRepositoryProvider = Provider<BudgetRepository>(
  (ref) => DriftBudgetRepository(ref.watch(appDatabaseProvider)),
);

final savingsGoalRepositoryProvider = Provider<SavingsGoalRepository>(
  (ref) => DriftSavingsGoalRepository(ref.watch(appDatabaseProvider)),
);

final recurringTransactionRepositoryProvider =
    Provider<RecurringTransactionRepository>(
  (ref) => DriftRecurringTransactionRepository(ref.watch(appDatabaseProvider)),
);

final documentRepositoryProvider = Provider<DocumentRepository>(
  (ref) => DriftDocumentRepository(
    ref.watch(appDatabaseProvider),
    backupService: ref.watch(backupRestoreServiceProvider),
  ),
);

final reportRepositoryProvider = Provider<ReportRepository>(
  (ref) => DriftReportRepository(ref.watch(appDatabaseProvider)),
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

/// Selected date period on the Personal Dashboard (defaults to This Month).
final dashboardDateRangeProvider = StateProvider<DateRangeFilter>(
  (ref) => DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
);

/// Selected date period on Reports & Analytics.
final reportDateRangeProvider = StateProvider<DateRangeFilter>(
  (ref) => DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
);

/// Reactive Drift watch stream so dashboard and reports automatically recompute
/// whenever local SQLite tables (`transactions`, `accounts`, `budgets`, etc.) mutate.
final workspaceTxStreamProvider =
    StreamProvider.family<List<TransactionEntity>, String>((ref, workspaceId) {
  return ref
      .watch(transactionRepositoryProvider)
      .watchTransactions(workspaceId: workspaceId, limit: 20);
});

final workspaceAccountsStreamProvider =
    StreamProvider.family<List<AccountEntity>, String>((ref, workspaceId) {
  return ref.watch(accountRepositoryProvider).watchAccounts(workspaceId);
});

final workspaceGoalsStreamProvider =
    StreamProvider.family<List<SavingsGoalEntity>, String>((ref, workspaceId) {
  return ref.watch(savingsGoalRepositoryProvider).watchGoals(workspaceId);
});

final workspaceRecurringStreamProvider =
    StreamProvider.family<List<RecurringTransactionEntity>, String>(
        (ref, workspaceId) {
  return ref
      .watch(recurringTransactionRepositoryProvider)
      .watchRecurring(workspaceId);
});

/// Incremented after mutations for immediate invalidation alongside Drift streams.
final dashboardRefreshTickProvider = StateProvider<int>((ref) => 0);

final dashboardSummaryProvider =
    FutureProvider<WorkspaceDashboardSummary>((ref) async {
  ref.watch(dashboardRefreshTickProvider);
  final workspace = await ref.watch(activeWorkspaceProvider.future);
  final dateRange = ref.watch(dashboardDateRangeProvider);
  // Watch reactive streams so any DB mutation triggers recomputation
  ref.watch(workspaceTxStreamProvider(workspace.id));
  ref.watch(workspaceAccountsStreamProvider(workspace.id));
  ref.watch(workspaceGoalsStreamProvider(workspace.id));
  ref.watch(workspaceRecurringStreamProvider(workspace.id));

  return ref.watch(transactionRepositoryProvider).loadDashboardSummary(
        workspaceId: workspace.id,
        dateRange: dateRange,
      );
});

final personalReportProvider = FutureProvider<PersonalReportData>((ref) async {
  ref.watch(dashboardRefreshTickProvider);
  final workspace = await ref.watch(activeWorkspaceProvider.future);
  final dateRange = ref.watch(reportDateRangeProvider);
  ref.watch(workspaceTxStreamProvider(workspace.id));
  ref.watch(workspaceAccountsStreamProvider(workspace.id));
  return ref.watch(reportRepositoryProvider).buildPersonalReport(
        workspaceId: workspace.id,
        dateRange: dateRange,
      );
});

// ---------------------------------------------------------------------------
// Phase 4: Business Accounting (Karobar AI) Providers
// ---------------------------------------------------------------------------

final businessSettingsRepositoryProvider =
    Provider<BusinessSettingsRepository>(
  (ref) => DriftBusinessSettingsRepository(ref.watch(appDatabaseProvider)),
);

final customerRepositoryProvider = Provider<CustomerRepository>(
  (ref) => DriftCustomerRepository(ref.watch(appDatabaseProvider)),
);

final supplierRepositoryProvider = Provider<SupplierRepository>(
  (ref) => DriftSupplierRepository(ref.watch(appDatabaseProvider)),
);

final inventoryRepositoryProvider = Provider<InventoryRepository>(
  (ref) => DriftInventoryRepository(ref.watch(appDatabaseProvider)),
);

final invoiceAndPaymentRepositoryProvider =
    Provider<InvoiceAndPaymentRepository>(
  (ref) => DriftInvoiceAndPaymentRepository(ref.watch(appDatabaseProvider)),
);

final businessReportRepositoryProvider = Provider<BusinessReportRepository>(
  (ref) => DriftBusinessReportRepository(ref.watch(appDatabaseProvider)),
);

final selectedBusinessWorkspaceIdProvider = StateProvider<String?>((ref) => null);

final businessWorkspacesProvider =
    FutureProvider<List<WorkspaceEntity>>((ref) async {
  ref.watch(dashboardRefreshTickProvider);
  final all = await ref.watch(workspacesListProvider.future);
  return all.where((w) => w.workspaceType == WorkspaceType.business).toList();
});

final activeBusinessWorkspaceProvider =
    FutureProvider<WorkspaceEntity>((ref) async {
  ref.watch(dashboardRefreshTickProvider);
  final selectedId = ref.watch(selectedBusinessWorkspaceIdProvider);
  final bizList = await ref.watch(businessWorkspacesProvider.future);

  if (selectedId != null) {
    final match = bizList.where((w) => w.id == selectedId).firstOrNull;
    if (match != null) return match;
  }

  final active = await ref.watch(activeWorkspaceProvider.future);
  if (active.workspaceType == WorkspaceType.business) {
    return active;
  }

  if (bizList.isNotEmpty) {
    return bizList.first;
  }

  final profile = await ref.watch(localUserProfileProvider.future);
  return ref.read(workspaceRepositoryProvider).createWorkspace(
        ownerUserId: profile?.id ?? LocalSeedData.localUserId,
        name: 'My Business',
        type: WorkspaceType.business,
      );
});

final businessRefreshTickProvider = StateProvider<int>((ref) => 0);

final businessDateRangeProvider = StateProvider<DateRangeFilter>(
  (ref) => DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
);

final businessReportDateRangeProvider = StateProvider<DateRangeFilter>(
  (ref) => DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth),
);

final businessSettingsProvider =
    FutureProvider<BusinessSettingsModel>((ref) async {
  ref.watch(businessRefreshTickProvider);
  final ws = await ref.watch(activeBusinessWorkspaceProvider.future);
  return ref.watch(businessSettingsRepositoryProvider).getSettings(ws.id);
});

final businessDashboardProvider =
    FutureProvider<BusinessDashboardSummary>((ref) async {
  ref.watch(businessRefreshTickProvider);
  final ws = await ref.watch(activeBusinessWorkspaceProvider.future);
  final dateRange = ref.watch(businessDateRangeProvider);
  return ref.watch(businessReportRepositoryProvider).loadBusinessDashboard(
        workspaceId: ws.id,
        dateRange: dateRange,
      );
});

final businessReportsProvider =
    FutureProvider<BusinessReportsBundle>((ref) async {
  ref.watch(businessRefreshTickProvider);
  final ws = await ref.watch(activeBusinessWorkspaceProvider.future);
  final dateRange = ref.watch(businessReportDateRangeProvider);
  return ref.watch(businessReportRepositoryProvider).buildBusinessReports(
        workspaceId: ws.id,
        dateRange: dateRange,
      );
});

final udhaarSummaryProvider = FutureProvider<UdhaarSummaryModel>((ref) async {
  ref.watch(businessRefreshTickProvider);
  final ws = await ref.watch(activeBusinessWorkspaceProvider.future);
  return ref.watch(invoiceAndPaymentRepositoryProvider).getUdhaarSummary(ws.id);
});

void refreshBusinessModule(WidgetRef ref) {
  ref.read(businessRefreshTickProvider.notifier).state++;
  ref.read(dashboardRefreshTickProvider.notifier).state++;
  ref.invalidate(workspacesListProvider);
  ref.invalidate(businessWorkspacesProvider);
  ref.invalidate(activeBusinessWorkspaceProvider);
  ref.invalidate(businessSettingsProvider);
  ref.invalidate(businessDashboardProvider);
  ref.invalidate(businessReportsProvider);
  ref.invalidate(udhaarSummaryProvider);
}

// ---------------------------------------------------------------------------
// Phase 5: Nepali + English Voice AI Assistant (Hisab AI) Providers
// ---------------------------------------------------------------------------

final speechToTextServiceProvider = Provider<SpeechToTextService>(
  (ref) => DeviceSpeechToTextService(),
);

final textToSpeechServiceProvider = Provider<TextToSpeechService>(
  (ref) => MethodChannelTextToSpeechService(),
);

final aiProviderServiceProvider = Provider<AiProviderService>(
  (ref) => LocalHybridAiProvider(),
);

final financialActionExecutorProvider = Provider<FinancialActionExecutor>(
  (ref) => FinancialActionExecutor(
    database: ref.watch(appDatabaseProvider),
    transactionRepository: ref.watch(transactionRepositoryProvider),
    accountRepository: ref.watch(accountRepositoryProvider),
    invoiceAndPaymentRepository: ref.watch(invoiceAndPaymentRepositoryProvider),
  ),
);

final financialQueryServiceProvider = Provider<FinancialQueryService>(
  (ref) => FinancialQueryService(
    accountRepository: ref.watch(accountRepositoryProvider),
    transactionRepository: ref.watch(transactionRepositoryProvider),
    budgetRepository: ref.watch(budgetRepositoryProvider),
    savingsGoalRepository: ref.watch(savingsGoalRepositoryProvider),
    reportRepository: ref.watch(reportRepositoryProvider),
    customerRepository: ref.watch(customerRepositoryProvider),
    supplierRepository: ref.watch(supplierRepositoryProvider),
    inventoryRepository: ref.watch(inventoryRepositoryProvider),
    invoiceAndPaymentRepository: ref.watch(invoiceAndPaymentRepositoryProvider),
    businessReportRepository: ref.watch(businessReportRepositoryProvider),
  ),
);

final aiAssistantServiceProvider = Provider<AiAssistantService>(
  (ref) => AiAssistantService(
    database: ref.watch(appDatabaseProvider),
    workspaceRepository: ref.watch(workspaceRepositoryProvider),
    accountRepository: ref.watch(accountRepositoryProvider),
    categoryRepository: ref.watch(categoryRepositoryProvider),
    customerRepository: ref.watch(customerRepositoryProvider),
    supplierRepository: ref.watch(supplierRepositoryProvider),
    inventoryRepository: ref.watch(inventoryRepositoryProvider),
    actionExecutor: ref.watch(financialActionExecutorProvider),
    queryService: ref.watch(financialQueryServiceProvider),
    provider: ref.watch(aiProviderServiceProvider),
  ),
);

// ---------------------------------------------------------------------------
// Phase 6: Cloud Backup, Supabase Auth & Multi-Device Synchronisation Providers
// ---------------------------------------------------------------------------

final supabaseConfigProvider = Provider<SupabaseConfig>(
  (ref) => SupabaseConfig.fromEnvironment(),
);

final supabaseGatewayProvider = Provider<SupabaseGateway>(
  (ref) => HttpSupabaseGateway(config: ref.watch(supabaseConfigProvider)),
);

final cloudAuthRepositoryProvider = Provider<CloudAuthRepository>(
  (ref) => CloudAuthRepository(
    database: ref.watch(appDatabaseProvider),
    secretStore: ref.watch(secretStoreProvider),
    gateway: ref.watch(supabaseGatewayProvider),
  ),
);

final cloudSyncEngineProvider = Provider<CloudSyncEngine>((ref) {
  final engine = CloudSyncEngine(
    database: ref.watch(appDatabaseProvider),
    authRepository: ref.watch(cloudAuthRepositoryProvider),
    gateway: ref.watch(supabaseGatewayProvider),
  );
  ref.onDispose(engine.dispose);
  return engine;
});

final backupAndDocumentSyncServiceProvider =
    Provider<BackupAndDocumentSyncService>(
  (ref) => BackupAndDocumentSyncService(
    database: ref.watch(appDatabaseProvider),
    authRepository: ref.watch(cloudAuthRepositoryProvider),
    syncEngine: ref.watch(cloudSyncEngineProvider),
    gateway: ref.watch(supabaseGatewayProvider),
  ),
);

final cloudSessionProvider = FutureProvider<CloudSessionModel?>((ref) {
  ref.watch(businessRefreshTickProvider);
  return ref.watch(cloudAuthRepositoryProvider).getStoredSession();
});

final cloudDevicesProvider = FutureProvider<List<CloudDeviceModel>>((ref) {
  ref.watch(businessRefreshTickProvider);
  return ref.watch(cloudAuthRepositoryProvider).listRegisteredDevices();
});

final workspaceCloudSyncStatusProvider =
    FutureProvider.family<CloudSyncStatusSnapshot, String>((ref, workspaceId) {
  ref.watch(dashboardRefreshTickProvider);
  ref.watch(businessRefreshTickProvider);
  return ref.watch(cloudSyncEngineProvider).getWorkspaceStatus(workspaceId);
});
