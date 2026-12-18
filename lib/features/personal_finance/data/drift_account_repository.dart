import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DriftAccountRepository implements AccountRepository {
  DriftAccountRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<AccountEntity>> listAccounts(String workspaceId) async {
    final rows = await (_db.select(_db.accounts)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapAccount).toList();
  }

  @override
  Stream<List<AccountEntity>> watchAccounts(String workspaceId) {
    return (_db.select(_db.accounts)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch()
        .map((rows) => rows.map(_mapAccount).toList());
  }

  @override
  Future<AccountEntity> createAccount({
    required String workspaceId,
    required String name,
    required String accountKind,
    int openingBalancePaisa = 0,
    String? code,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Account name cannot be empty.');
    }

    final now = DateTime.now().toUtc();
    final id = IdGenerator.nextUuid();

    await _db.transaction(() async {
      await _db.into(_db.accounts).insert(
            AccountsCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              name: trimmed,
              accountKind: accountKind,
              code: Value(code),
              openingBalancePaisa: Value(openingBalancePaisa),
              currentBalancePaisa: Value(openingBalancePaisa),
              currencyCode: const Value(AppConstants.defaultCurrency),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'account',
              entityId: id,
              operation: 'insert',
              payloadJson:
                  '{"id":"$id","name":"$trimmed","opening_balance_paisa":$openingBalancePaisa}',
              idempotencyKey: 'acct-create-$id',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return _mapAccount(row);
  }

  @override
  Future<int> getTotalBalancePaisa(String workspaceId) async {
    final accounts = await listAccounts(workspaceId);
    return accounts.fold<int>(
      0,
      (sum, account) => sum + account.currentBalancePaisa,
    );
  }

  AccountEntity _mapAccount(AccountRow r) => AccountEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        name: r.name,
        accountKind: r.accountKind,
        code: r.code,
        openingBalancePaisa: r.openingBalancePaisa,
        currentBalancePaisa: r.currentBalancePaisa,
        currencyCode: r.currencyCode,
        isSystemAccount: r.isSystemAccount,
        isArchived: r.isArchived,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        revision: r.revision,
        syncStatus: SyncStatus.fromValue(r.syncStatus),
        deletedAt: r.deletedAt,
      );
}
