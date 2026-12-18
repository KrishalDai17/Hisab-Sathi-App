import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DriftTransactionRepository implements TransactionRepository {
  DriftTransactionRepository(this._db);

  final AppDatabase _db;

  @override
  Future<TransactionEntity> createTransaction(CreateTransactionInput input) async {
    if (input.amountPaisa <= 0) {
      throw const ValidationException(
        'Transaction amount must be greater than zero paisa.',
      );
    }
    final trimmedDesc = input.description.trim();
    if (trimmedDesc.isEmpty) {
      throw const ValidationException('Description cannot be empty.');
    }

    final idempotencyKey =
        input.idempotencyKey ?? 'tx-${IdGenerator.nextUuid()}';
    final txId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      // Idempotency duplicate check inside transaction boundary
      final duplicate = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (duplicate != null) {
        throw DuplicateOperationException(
          'Transaction with idempotency key "$idempotencyKey" already exists.',
        );
      }

      // Enforce workspace isolation on Account & Category
      final account = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(input.accountId)))
          .getSingleOrNull();
      if (account == null) {
        throw NotFoundException('Account ${input.accountId} not found.');
      }
      if (account.workspaceId != input.workspaceId) {
        throw const WorkspaceIsolationException(
          'Cannot post a transaction to an account in another workspace.',
        );
      }

      if (input.categoryId != null) {
        final category = await (_db.select(_db.categories)
              ..where((t) => t.id.equals(input.categoryId!)))
            .getSingleOrNull();
        if (category == null) {
          throw NotFoundException('Category ${input.categoryId} not found.');
        }
        if (category.workspaceId != input.workspaceId) {
          throw const WorkspaceIsolationException(
            'Cannot assign a category from another workspace.',
          );
        }
      }

      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: txId,
              workspaceId: input.workspaceId,
              accountId: input.accountId,
              categoryId: Value(input.categoryId),
              transactionType: input.transactionType.value,
              amountPaisa: input.amountPaisa,
              description: trimmedDesc,
              transactionDate: input.transactionDate.toUtc(),
              status: Value(input.status.value),
              idempotencyKey: idempotencyKey,
              currencyCode: const Value(AppConstants.defaultCurrency),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // Update account balance atomically only when posted
      if (input.status == FinancialRecordStatus.posted) {
        final delta = _signedDeltaFor(
          type: input.transactionType,
          amountPaisa: input.amountPaisa,
        );
        await (_db.update(_db.accounts)
              ..where((t) => t.id.equals(account.id)))
            .write(
          AccountsCompanion(
            currentBalancePaisa: Value(account.currentBalancePaisa + delta),
            updatedAt: Value(now),
            revision: Value(account.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

      // Audit log + Outbox event + SyncMetadata atomically
      await _writeAuditAndOutbox(
        workspaceId: input.workspaceId,
        entityType: 'transaction',
        entityId: txId,
        action: input.status == FinancialRecordStatus.draft ? 'draft' : 'post',
        operation: 'insert',
        idempotencyKey: 'outbox-$idempotencyKey',
        payload: {
          'id': txId,
          'workspace_id': input.workspaceId,
          'account_id': input.accountId,
          'category_id': input.categoryId,
          'transaction_type': input.transactionType.value,
          'amount_paisa': input.amountPaisa,
          'description': trimmedDesc,
          'status': input.status.value,
          'revision': 1,
        },
        now: now,
      );
    });

    return (await getTransactionById(
      workspaceId: input.workspaceId,
      transactionId: txId,
    ))!;
  }

  @override
  Future<TransactionEntity?> getTransactionById({
    required String workspaceId,
    required String transactionId,
  }) async {
    final row = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.id.equals(transactionId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (row == null) return null;
    final categories = await _categoriesById(workspaceId);
    return _mapTransaction(row, categories[row.categoryId]);
  }

  @override
  Future<List<TransactionEntity>> listTransactions({
    required String workspaceId,
    int limit = 50,
  }) async {
    final rows = await (_db.select(_db.transactions)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.transactionDate),
            (t) => OrderingTerm.desc(t.createdAt),
          ])
          ..limit(limit))
        .get();
    final categories = await _categoriesById(workspaceId);
    return rows
        .map((r) => _mapTransaction(r, categories[r.categoryId]))
        .toList();
  }

  @override
  Stream<List<TransactionEntity>> watchTransactions({
    required String workspaceId,
    int limit = 50,
  }) {
    return (_db.select(_db.transactions)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.transactionDate),
            (t) => OrderingTerm.desc(t.createdAt),
          ])
          ..limit(limit))
        .watch()
        .asyncMap((rows) async {
          final categories = await _categoriesById(workspaceId);
          return rows
              .map((r) => _mapTransaction(r, categories[r.categoryId]))
              .toList();
        });
  }

  @override
  Future<TransactionEntity> updateDraftTransaction(
    UpdateDraftTransactionInput input,
  ) async {
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final existing = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.id.equals(input.transactionId) &
                  t.workspaceId.equals(input.workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();

      if (existing == null) {
        throw NotFoundException('Transaction ${input.transactionId} not found.');
      }

      if (existing.status != FinancialRecordStatus.draft.value) {
        throw const ImmutableRecordException(
          'Posted or reversed transactions cannot be modified directly. Record a reversal instead.',
        );
      }

      final nextAmount = input.amountPaisa ?? existing.amountPaisa;
      if (nextAmount <= 0) {
        throw const ValidationException(
          'Transaction amount must be greater than zero paisa.',
        );
      }

      final nextAccountId = input.accountId ?? existing.accountId;
      final account = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(nextAccountId)))
          .getSingleOrNull();
      if (account == null || account.workspaceId != input.workspaceId) {
        throw const WorkspaceIsolationException(
          'Target account does not belong to this workspace.',
        );
      }

      final nextType = input.transactionType ??
          TransactionType.fromValue(existing.transactionType);
      final nextStatus = input.postImmediately
          ? FinancialRecordStatus.posted
          : FinancialRecordStatus.draft;
      final nextDesc = (input.description ?? existing.description).trim();
      if (nextDesc.isEmpty) {
        throw const ValidationException('Description cannot be empty.');
      }
      final nextRevision = existing.revision + 1;

      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        TransactionsCompanion(
          accountId: Value(nextAccountId),
          categoryId: Value(input.categoryId ?? existing.categoryId),
          transactionType: Value(nextType.value),
          amountPaisa: Value(nextAmount),
          description: Value(nextDesc),
          transactionDate:
              Value((input.transactionDate ?? existing.transactionDate).toUtc()),
          status: Value(nextStatus.value),
          updatedAt: Value(now),
          revision: Value(nextRevision),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      if (nextStatus == FinancialRecordStatus.posted) {
        final delta = _signedDeltaFor(
          type: nextType,
          amountPaisa: nextAmount,
        );
        await (_db.update(_db.accounts)
              ..where((t) => t.id.equals(account.id)))
            .write(
          AccountsCompanion(
            currentBalancePaisa: Value(account.currentBalancePaisa + delta),
            updatedAt: Value(now),
            revision: Value(account.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

      await _writeAuditAndOutbox(
        workspaceId: input.workspaceId,
        entityType: 'transaction',
        entityId: existing.id,
        action: input.postImmediately ? 'post' : 'update',
        operation: 'update',
        idempotencyKey: 'tx-upd-${existing.id}-r$nextRevision',
        previousSummary: jsonEncode({
          'amount_paisa': existing.amountPaisa,
          'status': existing.status,
          'revision': existing.revision,
        }),
        payload: {
          'id': existing.id,
          'amount_paisa': nextAmount,
          'status': nextStatus.value,
          'revision': nextRevision,
        },
        now: now,
      );
    });

    return (await getTransactionById(
      workspaceId: input.workspaceId,
      transactionId: input.transactionId,
    ))!;
  }

  @override
  Future<TransactionEntity> reversePostedTransaction({
    required String workspaceId,
    required String transactionId,
    required String reason,
    String? idempotencyKey,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw const ValidationException('A reversal reason is required.');
    }

    final reversalKey = idempotencyKey ?? 'rev-${IdGenerator.nextUuid()}';
    final reversalId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final duplicate = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.workspaceId.equals(workspaceId) &
                  t.idempotencyKey.equals(reversalKey),
            ))
          .getSingleOrNull();
      if (duplicate != null) {
        throw DuplicateOperationException(
          'Reversal with idempotency key "$reversalKey" already exists.',
        );
      }

      final original = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.id.equals(transactionId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (original == null) {
        throw NotFoundException('Transaction $transactionId not found.');
      }
      if (original.status != FinancialRecordStatus.posted.value) {
        throw const ImmutableRecordException(
          'Only posted transactions can be reversed.',
        );
      }

      final origType = TransactionType.fromValue(original.transactionType);
      final oppositeType = origType == TransactionType.income
          ? TransactionType.expense
          : TransactionType.income;

      // Mark original as reversed without altering its amount or deleting it
      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(original.id)))
          .write(
        TransactionsCompanion(
          status: Value(FinancialRecordStatus.reversed.value),
          updatedAt: Value(now),
          revision: Value(original.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      // Create explicit reversal record linked to original
      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: reversalId,
              workspaceId: workspaceId,
              accountId: original.accountId,
              categoryId: Value(original.categoryId),
              transactionType: oppositeType.value,
              amountPaisa: original.amountPaisa,
              description: 'Reversal (${original.description}): $trimmedReason',
              transactionDate: now,
              status: Value(FinancialRecordStatus.posted.value),
              reversedTransactionId: Value(original.id),
              idempotencyKey: reversalKey,
              currencyCode: Value(original.currencyCode),
              createdAt: now,
              updatedAt: now,
            ),
          );

      // Reverse account balance effect atomically
      final account = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(original.accountId)))
          .getSingle();
      final reversalDelta = _signedDeltaFor(
        type: oppositeType,
        amountPaisa: original.amountPaisa,
      );
      await (_db.update(_db.accounts)..where((t) => t.id.equals(account.id)))
          .write(
        AccountsCompanion(
          currentBalancePaisa: Value(account.currentBalancePaisa + reversalDelta),
          updatedAt: Value(now),
          revision: Value(account.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _writeAuditAndOutbox(
        workspaceId: workspaceId,
        entityType: 'transaction',
        entityId: reversalId,
        action: 'reverse',
        operation: 'reverse',
        idempotencyKey: 'outbox-$reversalKey',
        previousSummary: jsonEncode({
          'original_transaction_id': original.id,
          'original_amount_paisa': original.amountPaisa,
        }),
        payload: {
          'reversal_id': reversalId,
          'reversed_transaction_id': original.id,
          'amount_paisa': original.amountPaisa,
          'reason': trimmedReason,
        },
        now: now,
      );
    });

    return (await getTransactionById(
      workspaceId: workspaceId,
      transactionId: reversalId,
    ))!;
  }

  @override
  Future<WorkspaceDashboardSummary> loadDashboardSummary({
    required String workspaceId,
    DateTime? referenceMonth,
  }) async {
    final target = (referenceMonth ?? DateTime.now()).toUtc();
    final monthStart = DateTime.utc(target.year, target.month, 1);
    final nextMonthStart = target.month == 12
        ? DateTime.utc(target.year + 1, 1, 1)
        : DateTime.utc(target.year, target.month + 1, 1);

    final accounts = await (_db.select(_db.accounts)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isArchived.equals(false),
          ))
        .get();
    final totalBalancePaisa = accounts.fold<int>(
      0,
      (sum, a) => sum + a.currentBalancePaisa,
    );

    // Exclude reversed originals & reversal offsets so net monthly totals are exact
    final monthTx = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals(FinancialRecordStatus.posted.value) &
                t.reversedTransactionId.isNull() &
                t.transactionDate.isBiggerOrEqualValue(monthStart) &
                t.transactionDate.isSmallerThanValue(nextMonthStart),
          ))
        .get();

    var monthlyIncomePaisa = 0;
    var monthlyExpensePaisa = 0;
    for (final tx in monthTx) {
      if (tx.transactionType == TransactionType.income.value) {
        monthlyIncomePaisa += tx.amountPaisa;
      } else if (tx.transactionType == TransactionType.expense.value) {
        monthlyExpensePaisa += tx.amountPaisa;
      }
    }

    final budgets = await (_db.select(_db.budgets)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.year.equals(target.year) &
                t.month.equals(target.month),
          ))
        .get();
    final budgetLimitPaisa = budgets.fold<int>(
      0,
      (sum, b) => sum + b.limitPaisa,
    );
    final budgetUsedPercent = budgetLimitPaisa > 0
        ? (monthlyExpensePaisa * 100) ~/ budgetLimitPaisa
        : 0;

    final recent = await listTransactions(
      workspaceId: workspaceId,
      limit: 5,
    );

    return WorkspaceDashboardSummary(
      workspaceId: workspaceId,
      totalBalancePaisa: totalBalancePaisa,
      monthlyIncomePaisa: monthlyIncomePaisa,
      monthlyExpensePaisa: monthlyExpensePaisa,
      monthlyBudgetLimitPaisa: budgetLimitPaisa,
      budgetUsedPercent: budgetUsedPercent,
      recentTransactions: recent,
    );
  }

  int _signedDeltaFor({
    required TransactionType type,
    required int amountPaisa,
  }) {
    return switch (type) {
      TransactionType.income => amountPaisa,
      TransactionType.expense => -amountPaisa,
      TransactionType.transfer => 0,
    };
  }

  Future<Map<String, CategoryRow>> _categoriesById(String workspaceId) async {
    final rows = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    return {for (final r in rows) r.id: r};
  }

  Future<void> _writeAuditAndOutbox({
    required String workspaceId,
    required String entityType,
    required String entityId,
    required String action,
    required String operation,
    required String idempotencyKey,
    String? previousSummary,
    required Map<String, Object?> payload,
    required DateTime now,
  }) async {
    final payloadJson = jsonEncode(payload);

    await _db.into(_db.auditLogs).insert(
          AuditLogsCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: workspaceId,
            entityType: entityType,
            entityId: entityId,
            action: action,
            previousSummary: Value(previousSummary),
            newSummary: payloadJson,
            createdAt: now,
          ),
        );

    await _db.into(_db.syncQueue).insert(
          SyncQueueCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: workspaceId,
            entityType: entityType,
            entityId: entityId,
            operation: operation,
            payloadJson: payloadJson,
            idempotencyKey: idempotencyKey,
            createdAt: now,
            updatedAt: now,
          ),
        );

    final existingMeta = await (_db.select(_db.syncMetadata)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.entityType.equals(entityType) &
                t.entityId.equals(entityId),
          ))
        .getSingleOrNull();

    if (existingMeta == null) {
      await _db.into(_db.syncMetadata).insert(
            SyncMetadataCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: entityType,
              entityId: entityId,
              localRevision: const Value(1),
              updatedAt: now,
            ),
          );
    } else {
      await (_db.update(_db.syncMetadata)
            ..where((t) => t.id.equals(existingMeta.id)))
          .write(
        SyncMetadataCompanion(
          localRevision: Value(existingMeta.localRevision + 1),
          updatedAt: Value(now),
        ),
      );
    }
  }

  TransactionEntity _mapTransaction(TransactionRow r, CategoryRow? cat) =>
      TransactionEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        accountId: r.accountId,
        categoryId: r.categoryId,
        categoryName: cat?.name,
        categoryIconName: cat?.iconName,
        categoryColorHex: cat?.colorHex,
        transactionType: TransactionType.fromValue(r.transactionType),
        amountPaisa: r.amountPaisa,
        description: r.description,
        transactionDate: r.transactionDate,
        status: FinancialRecordStatus.fromValue(r.status),
        reversedTransactionId: r.reversedTransactionId,
        idempotencyKey: r.idempotencyKey,
        currencyCode: r.currencyCode,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        revision: r.revision,
        syncStatus: SyncStatus.fromValue(r.syncStatus),
        deletedAt: r.deletedAt,
      );
}
