import 'dart:convert';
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
  Future<List<AccountEntity>> listAccounts(
    String workspaceId, {
    bool includeArchived = false,
  }) async {
    final rows = await (_db.select(_db.accounts)
          ..where((t) {
            final base = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            return includeArchived ? base : base & t.isArchived.equals(false);
          })
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapAccount).toList();
  }

  @override
  Stream<List<AccountEntity>> watchAccounts(
    String workspaceId, {
    bool includeArchived = false,
  }) {
    return (_db.select(_db.accounts)
          ..where((t) {
            final base = t.workspaceId.equals(workspaceId) & t.deletedAt.isNull();
            return includeArchived ? base : base & t.isArchived.equals(false);
          })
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
    if (openingBalancePaisa < 0) {
      throw const ValidationException(
        'Opening balance cannot be negative.',
      );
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
              payloadJson: jsonEncode({
                'id': id,
                'name': trimmed,
                'account_kind': accountKind,
                'opening_balance_paisa': openingBalancePaisa,
              }),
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
  Future<AccountEntity> updateAccount({
    required String workspaceId,
    required String accountId,
    required String name,
    required String accountKind,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Account name cannot be empty.');
    }
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final existing = await (_db.select(_db.accounts)
            ..where(
              (t) =>
                  t.id.equals(accountId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Account $accountId not found.');
      }

      final nextRev = existing.revision + 1;
      await (_db.update(_db.accounts)..where((t) => t.id.equals(accountId)))
          .write(
        AccountsCompanion(
          name: Value(trimmed),
          accountKind: Value(accountKind),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'account',
              entityId: accountId,
              operation: 'update',
              payloadJson: jsonEncode({
                'id': accountId,
                'name': trimmed,
                'account_kind': accountKind,
                'revision': nextRev,
              }),
              idempotencyKey: 'acct-upd-$accountId-r$nextRev',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.accounts)
          ..where((t) => t.id.equals(accountId)))
        .getSingle();
    return _mapAccount(row);
  }

  @override
  Future<void> setAccountArchived({
    required String workspaceId,
    required String accountId,
    required bool archived,
  }) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      final existing = await (_db.select(_db.accounts)
            ..where(
              (t) =>
                  t.id.equals(accountId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Account $accountId not found.');
      }
      final nextRev = existing.revision + 1;
      await (_db.update(_db.accounts)..where((t) => t.id.equals(accountId)))
          .write(
        AccountsCompanion(
          isArchived: Value(archived),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'account',
              entityId: accountId,
              operation: 'update',
              payloadJson: jsonEncode({
                'id': accountId,
                'is_archived': archived,
                'revision': nextRev,
              }),
              idempotencyKey: 'acct-arch-$accountId-r$nextRev',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });
  }

  @override
  Future<TransactionEntity> transferBetweenAccounts(TransferInput input) async {
    if (input.amountPaisa <= 0) {
      throw const ValidationException(
        'Transfer amount must be greater than zero paisa.',
      );
    }
    if (input.sourceAccountId == input.destinationAccountId) {
      throw const ValidationException(
        'Source and destination accounts must be different.',
      );
    }
    final trimmedDesc = input.description.trim();
    if (trimmedDesc.isEmpty) {
      throw const ValidationException('Transfer description is required.');
    }

    final idempotencyKey =
        input.idempotencyKey ?? 'xfr-${IdGenerator.nextUuid()}';
    final txId = IdGenerator.nextUuid();
    final transferGroupId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final duplicate = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (duplicate != null) {
        throw DuplicateOperationException(
          'Transfer with idempotency key "$idempotencyKey" already exists.',
        );
      }

      final source = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(input.sourceAccountId)))
          .getSingleOrNull();
      final dest = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(input.destinationAccountId)))
          .getSingleOrNull();

      if (source == null || dest == null) {
        throw const NotFoundException(
          'Source or destination account could not be found.',
        );
      }
      if (source.workspaceId != input.workspaceId ||
          dest.workspaceId != input.workspaceId) {
        throw const WorkspaceIsolationException(
          'Transfers between different workspaces are strictly prohibited.',
        );
      }
      if (source.isArchived || dest.isArchived) {
        throw const ValidationException(
          'Cannot transfer using an archived account.',
        );
      }
      if (source.currentBalancePaisa < input.amountPaisa) {
        throw const ValidationException(
          'Insufficient balance in the source account for this transfer.',
        );
      }

      // Deduct source, credit destination atomically
      await (_db.update(_db.accounts)..where((t) => t.id.equals(source.id)))
          .write(
        AccountsCompanion(
          currentBalancePaisa:
              Value(source.currentBalancePaisa - input.amountPaisa),
          updatedAt: Value(now),
          revision: Value(source.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
      await (_db.update(_db.accounts)..where((t) => t.id.equals(dest.id)))
          .write(
        AccountsCompanion(
          currentBalancePaisa:
              Value(dest.currentBalancePaisa + input.amountPaisa),
          updatedAt: Value(now),
          revision: Value(dest.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: txId,
              workspaceId: input.workspaceId,
              accountId: source.id,
              destinationAccountId: Value(dest.id),
              transferGroupId: Value(transferGroupId),
              transactionType: TransactionType.transfer.value,
              amountPaisa: input.amountPaisa,
              description: trimmedDesc,
              notes: Value(input.notes?.trim()),
              transactionDate: input.transactionDate.toUtc(),
              status: Value(FinancialRecordStatus.posted.value),
              idempotencyKey: idempotencyKey,
              currencyCode: const Value(AppConstants.defaultCurrency),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final payload = jsonEncode({
        'id': txId,
        'transfer_group_id': transferGroupId,
        'source_account_id': source.id,
        'destination_account_id': dest.id,
        'amount_paisa': input.amountPaisa,
        'description': trimmedDesc,
      });

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'transaction',
              entityId: txId,
              action: 'transfer',
              newSummary: payload,
              createdAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'transaction',
              entityId: txId,
              operation: 'insert',
              payloadJson: payload,
              idempotencyKey: 'outbox-$idempotencyKey',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.transactions)
          ..where((t) => t.id.equals(txId)))
        .getSingle();
    final accounts = await listAccounts(input.workspaceId, includeArchived: true);
    final byId = {for (final a in accounts) a.id: a};
    return TransactionEntity(
      id: row.id,
      workspaceId: row.workspaceId,
      accountId: row.accountId,
      accountName: byId[row.accountId]?.name,
      destinationAccountId: row.destinationAccountId,
      destinationAccountName: byId[row.destinationAccountId]?.name,
      transferGroupId: row.transferGroupId,
      transactionType: TransactionType.transfer,
      amountPaisa: row.amountPaisa,
      description: row.description,
      notes: row.notes,
      transactionDate: row.transactionDate,
      status: FinancialRecordStatus.posted,
      idempotencyKey: row.idempotencyKey,
      currencyCode: row.currencyCode,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      revision: row.revision,
      syncStatus: SyncStatus.fromValue(row.syncStatus),
    );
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
