import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../accounting/domain/journal_models.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';
import 'drift_account_repository.dart';
import 'drift_budget_repository.dart';
import 'drift_savings_goal_repository.dart';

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
    if (input.transactionType == TransactionType.transfer) {
      throw const ValidationException(
        'Use AccountRepository.transferBetweenAccounts for transfers.',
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
      if (account.isArchived) {
        throw const ValidationException(
          'Cannot record transactions on an archived account.',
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
              notes: Value(input.notes?.trim()),
              transactionDate: input.transactionDate.toUtc(),
              status: Value(input.status.value),
              idempotencyKey: idempotencyKey,
              currencyCode: const Value(AppConstants.defaultCurrency),
              createdAt: now,
              updatedAt: now,
            ),
          );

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
          'notes': input.notes?.trim(),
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
    final accounts = await _accountsById(workspaceId);
    return _mapTransaction(
      row,
      categories[row.categoryId],
      accounts[row.accountId],
      accounts[row.destinationAccountId],
    );
  }

  @override
  Future<List<TransactionEntity>> listTransactions({
    required String workspaceId,
    int limit = 50,
  }) =>
      listTransactionsFiltered(
        TransactionFilter(workspaceId: workspaceId, limit: limit),
      );

  @override
  Future<List<TransactionEntity>> listTransactionsFiltered(
    TransactionFilter filter,
  ) async {
    final query = _db.select(_db.transactions)
      ..where((t) {
        var expr = t.workspaceId.equals(filter.workspaceId) & t.deletedAt.isNull();
        if (filter.type != null) {
          expr = expr & t.transactionType.equals(filter.type!.value);
        }
        if (filter.categoryId != null) {
          expr = expr & t.categoryId.equals(filter.categoryId!);
        }
        if (filter.accountId != null) {
          expr = expr &
              (t.accountId.equals(filter.accountId!) |
                  t.destinationAccountId.equals(filter.accountId!));
        }
        if (filter.dateRange != null) {
          expr = expr &
              t.transactionDate
                  .isBiggerOrEqualValue(filter.dateRange!.startInclusive) &
              t.transactionDate
                  .isSmallerThanValue(filter.dateRange!.endExclusive);
        }
        final q = filter.searchQuery?.trim();
        if (q != null && q.isNotEmpty) {
          expr = expr &
              (t.description.lower().contains(q.toLowerCase()) |
                  t.notes.lower().contains(q.toLowerCase()));
        }
        return expr;
      })
      ..orderBy([
        (t) => switch (filter.sortOrder) {
              TransactionSortOrder.dateDesc =>
                OrderingTerm.desc(t.transactionDate),
              TransactionSortOrder.dateAsc =>
                OrderingTerm.asc(t.transactionDate),
              TransactionSortOrder.amountDesc =>
                OrderingTerm.desc(t.amountPaisa),
              TransactionSortOrder.amountAsc =>
                OrderingTerm.asc(t.amountPaisa),
            },
        (t) => OrderingTerm.desc(t.createdAt),
      ])
      ..limit(filter.limit, offset: filter.offset);

    final rows = await query.get();
    final categories = await _categoriesById(filter.workspaceId);
    final accounts = await _accountsById(filter.workspaceId);
    return rows
        .map(
          (r) => _mapTransaction(
            r,
            categories[r.categoryId],
            accounts[r.accountId],
            accounts[r.destinationAccountId],
          ),
        )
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
          final accounts = await _accountsById(workspaceId);
          return rows
              .map(
                (r) => _mapTransaction(
                  r,
                  categories[r.categoryId],
                  accounts[r.accountId],
                  accounts[r.destinationAccountId],
                ),
              )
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
      final nextNotes = input.notes ?? existing.notes;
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
          notes: Value(nextNotes?.trim()),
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
  Future<void> deleteDraftTransaction({
    required String workspaceId,
    required String transactionId,
  }) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.id.equals(transactionId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Transaction $transactionId not found.');
      }
      if (existing.status != FinancialRecordStatus.draft.value) {
        throw const ImmutableRecordException(
          'Only unposted draft transactions can be deleted. Record a reversal for posted records.',
        );
      }

      await (_db.delete(_db.transactions)
            ..where((t) => t.id.equals(transactionId)))
          .go();

      final now = DateTime.now().toUtc();
      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'transaction',
              entityId: transactionId,
              action: 'delete_draft',
              previousSummary: Value(jsonEncode({
                'description': existing.description,
                'amount_paisa': existing.amountPaisa,
              })),
              newSummary: jsonEncode({'deleted': true}),
              createdAt: now,
            ),
          );
    });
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

      if (origType == TransactionType.transfer &&
          original.destinationAccountId != null) {
        // Reverse transfer: return money to source, deduct from destination
        final source = await (_db.select(_db.accounts)
              ..where((t) => t.id.equals(original.accountId)))
            .getSingle();
        final dest = await (_db.select(_db.accounts)
              ..where((t) => t.id.equals(original.destinationAccountId!)))
            .getSingle();

        await _db.into(_db.transactions).insert(
              TransactionsCompanion.insert(
                id: reversalId,
                workspaceId: workspaceId,
                accountId: dest.id,
                destinationAccountId: Value(source.id),
                transferGroupId: Value(original.transferGroupId),
                transactionType: TransactionType.transfer.value,
                amountPaisa: original.amountPaisa,
                description:
                    'Reversal (${original.description}): $trimmedReason',
                transactionDate: now,
                status: Value(FinancialRecordStatus.posted.value),
                reversedTransactionId: Value(original.id),
                idempotencyKey: reversalKey,
                currencyCode: Value(original.currencyCode),
                createdAt: now,
                updatedAt: now,
              ),
            );

        await (_db.update(_db.accounts)..where((t) => t.id.equals(source.id)))
            .write(
          AccountsCompanion(
            currentBalancePaisa:
                Value(source.currentBalancePaisa + original.amountPaisa),
            updatedAt: Value(now),
            revision: Value(source.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
        await (_db.update(_db.accounts)..where((t) => t.id.equals(dest.id)))
            .write(
          AccountsCompanion(
            currentBalancePaisa:
                Value(dest.currentBalancePaisa - original.amountPaisa),
            updatedAt: Value(now),
            revision: Value(dest.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      } else {
        final oppositeType = origType == TransactionType.income
            ? TransactionType.expense
            : TransactionType.income;

        await _db.into(_db.transactions).insert(
              TransactionsCompanion.insert(
                id: reversalId,
                workspaceId: workspaceId,
                accountId: original.accountId,
                categoryId: Value(original.categoryId),
                transactionType: oppositeType.value,
                amountPaisa: original.amountPaisa,
                description:
                    'Reversal (${original.description}): $trimmedReason',
                transactionDate: now,
                status: Value(FinancialRecordStatus.posted.value),
                reversedTransactionId: Value(original.id),
                idempotencyKey: reversalKey,
                currencyCode: Value(original.currencyCode),
                createdAt: now,
                updatedAt: now,
              ),
            );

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
            currentBalancePaisa:
                Value(account.currentBalancePaisa + reversalDelta),
            updatedAt: Value(now),
            revision: Value(account.revision + 1),
            syncStatus: Value(SyncStatus.pending.value),
          ),
        );
      }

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
  Future<List<AuditLogEntity>> listEntityAuditLogs({
    required String workspaceId,
    required String entityId,
  }) async {
    final rows = await (_db.select(_db.auditLogs)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.entityId.equals(entityId),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows
        .map(
          (r) => AuditLogEntity(
            id: r.id,
            workspaceId: r.workspaceId,
            entityType: r.entityType,
            entityId: r.entityId,
            action: r.action,
            previousSummary: r.previousSummary,
            newSummary: r.newSummary,
            createdAt: r.createdAt,
          ),
        )
        .toList();
  }

  @override
  Future<WorkspaceDashboardSummary> loadDashboardSummary({
    required String workspaceId,
    DateRangeFilter? dateRange,
  }) async {
    final activeRange =
        dateRange ?? DateRangeFilter.fromPreset(DatePeriodPreset.thisMonth);

    final accounts = await DriftAccountRepository(_db).listAccounts(workspaceId);
    final totalBalancePaisa = accounts.fold<int>(
      0,
      (sum, a) => sum + a.currentBalancePaisa,
    );

    // Exclude drafts, reversed pairs, and transfers from income/expense totals
    final periodTx = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals(FinancialRecordStatus.posted.value) &
                t.reversedTransactionId.isNull() &
                t.transactionDate
                    .isBiggerOrEqualValue(activeRange.startInclusive) &
                t.transactionDate.isSmallerThanValue(activeRange.endExclusive),
          ))
        .get();

    var periodIncomePaisa = 0;
    var periodExpensePaisa = 0;
    final expenseByCatId = <String?, int>{};

    for (final tx in periodTx) {
      if (tx.transactionType == TransactionType.income.value) {
        periodIncomePaisa += tx.amountPaisa;
      } else if (tx.transactionType == TransactionType.expense.value) {
        periodExpensePaisa += tx.amountPaisa;
        expenseByCatId[tx.categoryId] =
            (expenseByCatId[tx.categoryId] ?? 0) + tx.amountPaisa;
      }
    }

    final categories = await _categoriesById(workspaceId);
    final breakdown = expenseByCatId.entries.map((entry) {
      final cat = entry.key == null ? null : categories[entry.key];
      final pct = periodExpensePaisa > 0
          ? (entry.value * 100) ~/ periodExpensePaisa
          : 0;
      return CategoryBreakdownItem(
        categoryId: entry.key,
        categoryName: cat?.name ?? 'Uncategorized',
        colorHex: cat?.colorHex ?? '#CF3131',
        iconName: cat?.iconName ?? 'category',
        totalPaisa: entry.value,
        percentage: pct,
      );
    }).toList()
      ..sort((a, b) => b.totalPaisa.compareTo(a.totalPaisa));

    final refLocal = activeRange.startInclusive.toLocal();
    final budgets = await DriftBudgetRepository(_db).listBudgetsForPeriod(
      workspaceId: workspaceId,
      year: refLocal.year,
      month: refLocal.month,
    );

    // Prefer overall monthly budget (categoryId == null), else aggregate active budgets
    final overallBudgets =
        budgets.where((b) => b.categoryId == null).toList();
    final hasActiveBudget = budgets.isNotEmpty;
    var budgetLimitPaisa = 0;
    var budgetSpentPaisa = 0;
    var budgetUsedPercent = 0;
    var healthStatus = BudgetHealthStatus.normal;

    if (overallBudgets.isNotEmpty) {
      final primary = overallBudgets.first;
      budgetLimitPaisa = primary.limitPaisa;
      budgetSpentPaisa = primary.spentPaisa;
      budgetUsedPercent = primary.utilizationPercent;
      healthStatus = primary.healthStatus;
    } else if (budgets.isNotEmpty) {
      budgetLimitPaisa = budgets.fold<int>(0, (s, b) => s + b.limitPaisa);
      budgetSpentPaisa = budgets.fold<int>(0, (s, b) => s + b.spentPaisa);
      budgetUsedPercent = budgetLimitPaisa > 0
          ? (budgetSpentPaisa * 100) ~/ budgetLimitPaisa
          : 0;
      if (budgets.any((b) => b.healthStatus == BudgetHealthStatus.danger)) {
        healthStatus = BudgetHealthStatus.danger;
      } else if (budgets.any(
        (b) => b.healthStatus == BudgetHealthStatus.warning,
      )) {
        healthStatus = BudgetHealthStatus.warning;
      }
    }

    final goals = await DriftSavingsGoalRepository(_db).listGoals(workspaceId);

    final nowEndOfDay = () {
      final n = DateTime.now().toLocal();
      return DateTime(n.year, n.month, n.day, 23, 59, 59).toUtc();
    }();
    final dueRecurring = await (_db.select(_db.recurringTransactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.isActive.equals(true) &
                t.nextDueDate.isSmallerOrEqualValue(nowEndOfDay),
          ))
        .get();

    final recent = await listTransactionsFiltered(
      TransactionFilter(
        workspaceId: workspaceId,
        dateRange: dateRange,
        limit: 5,
      ),
    );

    return WorkspaceDashboardSummary(
      workspaceId: workspaceId,
      dateRange: activeRange,
      totalBalancePaisa: totalBalancePaisa,
      monthlyIncomePaisa: periodIncomePaisa,
      monthlyExpensePaisa: periodExpensePaisa,
      monthlyBudgetLimitPaisa: budgetLimitPaisa,
      budgetUsedPercent: budgetUsedPercent,
      budgetHealthStatus: healthStatus,
      hasActiveBudget: hasActiveBudget,
      recentTransactions: recent,
      accounts: accounts,
      expenseBreakdown: breakdown,
      budgets: budgets,
      savingsGoals: goals,
      dueRecurringCount: dueRecurring.length,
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

  Future<Map<String, AccountRow>> _accountsById(String workspaceId) async {
    final rows = await (_db.select(_db.accounts)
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

  TransactionEntity _mapTransaction(
    TransactionRow r,
    CategoryRow? cat,
    AccountRow? sourceAcct,
    AccountRow? destAcct,
  ) =>
      TransactionEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        accountId: r.accountId,
        accountName: sourceAcct?.name,
        destinationAccountId: r.destinationAccountId,
        destinationAccountName: destAcct?.name,
        transferGroupId: r.transferGroupId,
        categoryId: r.categoryId,
        categoryName: cat?.name,
        categoryIconName: cat?.iconName,
        categoryColorHex: cat?.colorHex,
        transactionType: TransactionType.fromValue(r.transactionType),
        amountPaisa: r.amountPaisa,
        description: r.description,
        notes: r.notes,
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
