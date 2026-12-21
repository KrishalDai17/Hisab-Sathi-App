import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';
import 'drift_transaction_repository.dart';

class DriftRecurringTransactionRepository
    implements RecurringTransactionRepository {
  DriftRecurringTransactionRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<RecurringTransactionEntity>> listRecurring(
    String workspaceId,
  ) async {
    final rows = await (_db.select(_db.recurringTransactions)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.nextDueDate)]))
        .get();
    final accounts = await (_db.select(_db.accounts)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final categories = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final acctMap = {for (final a in accounts) a.id: a.name};
    final catMap = {for (final c in categories) c.id: c.name};

    return rows
        .map(
          (r) => _mapRow(
            r,
            acctMap[r.accountId],
            r.categoryId == null ? null : catMap[r.categoryId],
          ),
        )
        .toList();
  }

  @override
  Stream<List<RecurringTransactionEntity>> watchRecurring(String workspaceId) {
    return (_db.select(_db.recurringTransactions)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.nextDueDate)]))
        .watch()
        .asyncMap((_) => listRecurring(workspaceId));
  }

  @override
  Future<RecurringTransactionEntity> createRecurring({
    required String workspaceId,
    required String accountId,
    String? categoryId,
    required TransactionType transactionType,
    required int amountPaisa,
    required String description,
    required RecurringFrequency frequency,
    required DateTime nextDueDate,
  }) async {
    if (amountPaisa <= 0) {
      throw const ValidationException('Amount must be greater than zero.');
    }
    final trimmed = description.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Description is required.');
    }
    if (transactionType == TransactionType.transfer) {
      throw const ValidationException(
        'Recurring schedules support income or expense transactions.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = IdGenerator.nextUuid();

    await _db.transaction(() async {
      final acct = await (_db.select(_db.accounts)
            ..where((t) => t.id.equals(accountId)))
          .getSingleOrNull();
      if (acct == null || acct.workspaceId != workspaceId) {
        throw const WorkspaceIsolationException(
          'Recurring account must belong to the active workspace.',
        );
      }

      await _db.into(_db.recurringTransactions).insert(
            RecurringTransactionsCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              accountId: accountId,
              categoryId: Value(categoryId),
              transactionType: transactionType.value,
              amountPaisa: amountPaisa,
              description: trimmed,
              frequency: frequency.value,
              nextDueDate: nextDueDate.toUtc(),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'recurring_transaction',
              entityId: id,
              operation: 'insert',
              payloadJson: jsonEncode({
                'id': id,
                'description': trimmed,
                'amount_paisa': amountPaisa,
                'frequency': frequency.value,
              }),
              idempotencyKey: 'rec-create-$id',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final all = await listRecurring(workspaceId);
    return all.firstWhere((r) => r.id == id);
  }

  @override
  Future<RecurringTransactionEntity> updateRecurring({
    required String workspaceId,
    required String recurringId,
    String? accountId,
    String? categoryId,
    int? amountPaisa,
    String? description,
    RecurringFrequency? frequency,
    DateTime? nextDueDate,
  }) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      final existing = await (_db.select(_db.recurringTransactions)
            ..where(
              (t) =>
                  t.id.equals(recurringId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Recurring schedule $recurringId not found.');
      }

      final nextAmt = amountPaisa ?? existing.amountPaisa;
      if (nextAmt <= 0) {
        throw const ValidationException('Amount must be greater than zero.');
      }
      final nextDesc = (description ?? existing.description).trim();
      if (nextDesc.isEmpty) {
        throw const ValidationException('Description is required.');
      }

      final nextRev = existing.revision + 1;
      await (_db.update(_db.recurringTransactions)
            ..where((t) => t.id.equals(recurringId)))
          .write(
        RecurringTransactionsCompanion(
          accountId: Value(accountId ?? existing.accountId),
          categoryId: Value(categoryId ?? existing.categoryId),
          amountPaisa: Value(nextAmt),
          description: Value(nextDesc),
          frequency: Value((frequency ??
                  RecurringFrequency.fromValue(existing.frequency))
              .value),
          nextDueDate: Value((nextDueDate ?? existing.nextDueDate).toUtc()),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
    });

    final all = await listRecurring(workspaceId);
    return all.firstWhere((r) => r.id == recurringId);
  }

  @override
  Future<void> setPaused({
    required String workspaceId,
    required String recurringId,
    required bool paused,
  }) async {
    final existing = await (_db.select(_db.recurringTransactions)
          ..where(
            (t) =>
                t.id.equals(recurringId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (existing == null) {
      throw NotFoundException('Recurring schedule $recurringId not found.');
    }
    await (_db.update(_db.recurringTransactions)
          ..where((t) => t.id.equals(recurringId)))
        .write(
      RecurringTransactionsCompanion(
        isActive: Value(!paused),
        updatedAt: Value(DateTime.now().toUtc()),
        revision: Value(existing.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  @override
  Future<void> cancelRecurring({
    required String workspaceId,
    required String recurringId,
  }) async {
    final existing = await (_db.select(_db.recurringTransactions)
          ..where(
            (t) =>
                t.id.equals(recurringId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (existing == null) {
      throw NotFoundException('Recurring schedule $recurringId not found.');
    }
    final now = DateTime.now().toUtc();
    await (_db.update(_db.recurringTransactions)
          ..where((t) => t.id.equals(recurringId)))
        .write(
      RecurringTransactionsCompanion(
        isActive: const Value(false),
        deletedAt: Value(now),
        updatedAt: Value(now),
        revision: Value(existing.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  @override
  Future<TransactionEntity> materializeDueOccurrence({
    required String workspaceId,
    required String recurringId,
    bool postImmediately = false,
  }) async {
    final row = await (_db.select(_db.recurringTransactions)
          ..where(
            (t) =>
                t.id.equals(recurringId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (row == null) {
      throw NotFoundException('Recurring schedule $recurringId not found.');
    }
    if (!row.isActive) {
      throw const ValidationException(
        'Cannot generate occurrence for a paused recurring schedule.',
      );
    }

    final dueDateLocal = row.nextDueDate.toLocal();
    final cycleKey =
        '${dueDateLocal.year}-${dueDateLocal.month.toString().padLeft(2, '0')}-${dueDateLocal.day.toString().padLeft(2, '0')}';
    final idempotencyKey = 'rec-${row.id}-$cycleKey';

    final tx = await DriftTransactionRepository(_db).createTransaction(
      CreateTransactionInput(
        workspaceId: workspaceId,
        accountId: row.accountId,
        categoryId: row.categoryId,
        transactionType: TransactionType.fromValue(row.transactionType),
        amountPaisa: row.amountPaisa,
        description: row.description,
        notes: 'Recurring (${row.frequency}) for $cycleKey',
        transactionDate: row.nextDueDate,
        status: postImmediately
            ? FinancialRecordStatus.posted
            : FinancialRecordStatus.draft,
        idempotencyKey: idempotencyKey,
      ),
    );

    final nextDue = advanceDueDate(
      row.nextDueDate,
      RecurringFrequency.fromValue(row.frequency),
    );
    await (_db.update(_db.recurringTransactions)
          ..where((t) => t.id.equals(row.id)))
        .write(
      RecurringTransactionsCompanion(
        lastGeneratedDueDate: Value(row.nextDueDate),
        nextDueDate: Value(nextDue),
        updatedAt: Value(DateTime.now().toUtc()),
        revision: Value(row.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );

    return tx;
  }

  /// Advances a due date cleanly across month lengths (e.g. Jan 31 -> Feb 28/29).
  static DateTime advanceDueDate(DateTime currentUtc, RecurringFrequency freq) {
    final c = currentUtc.toLocal();
    switch (freq) {
      case RecurringFrequency.daily:
        return DateTime(c.year, c.month, c.day + 1, c.hour, c.minute).toUtc();
      case RecurringFrequency.weekly:
        return DateTime(c.year, c.month, c.day + 7, c.hour, c.minute).toUtc();
      case RecurringFrequency.monthly:
        final nextMonth = c.month == 12 ? 1 : c.month + 1;
        final nextYear = c.month == 12 ? c.year + 1 : c.year;
        final maxDay = DateTime(nextYear, nextMonth + 1, 0).day;
        final clampedDay = c.day > maxDay ? maxDay : c.day;
        return DateTime(nextYear, nextMonth, clampedDay, c.hour, c.minute)
            .toUtc();
      case RecurringFrequency.yearly:
        final maxDay = DateTime(c.year + 1, c.month + 1, 0).day;
        final clampedDay = c.day > maxDay ? maxDay : c.day;
        return DateTime(c.year + 1, c.month, clampedDay, c.hour, c.minute)
            .toUtc();
    }
  }

  RecurringTransactionEntity _mapRow(
    RecurringTransactionRow r,
    String? accountName,
    String? categoryName,
  ) =>
      RecurringTransactionEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        accountId: r.accountId,
        accountName: accountName,
        categoryId: r.categoryId,
        categoryName: categoryName,
        transactionType: TransactionType.fromValue(r.transactionType),
        amountPaisa: r.amountPaisa,
        description: r.description,
        frequency: RecurringFrequency.fromValue(r.frequency),
        nextDueDate: r.nextDueDate,
        lastGeneratedDueDate: r.lastGeneratedDueDate,
        isActive: r.isActive,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}
