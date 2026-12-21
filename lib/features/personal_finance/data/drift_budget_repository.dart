import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DriftBudgetRepository implements BudgetRepository {
  DriftBudgetRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<BudgetEntity>> listBudgetsForPeriod({
    required String workspaceId,
    required int year,
    required int month,
  }) async {
    final rows = await (_db.select(_db.budgets)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.year.equals(year) &
                t.month.equals(month),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();

    if (rows.isEmpty) return const [];

    final monthStart = DateTime.utc(year, month, 1);
    final nextMonth = month == 12
        ? DateTime.utc(year + 1, 1, 1)
        : DateTime.utc(year, month + 1, 1);

    final expenses = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals(FinancialRecordStatus.posted.value) &
                t.reversedTransactionId.isNull() &
                t.transactionType.equals(TransactionType.expense.value) &
                t.transactionDate.isBiggerOrEqualValue(monthStart) &
                t.transactionDate.isSmallerThanValue(nextMonth),
          ))
        .get();

    final categories = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final catById = {for (final c in categories) c.id: c};

    return rows.map((row) {
      final spentPaisa = expenses
          .where((e) => row.categoryId == null || e.categoryId == row.categoryId)
          .fold<int>(0, (sum, e) => sum + e.amountPaisa);
      final remainingPaisa = row.limitPaisa - spentPaisa;
      final utilization = row.limitPaisa > 0
          ? (spentPaisa * 100) ~/ row.limitPaisa
          : 0;
      final health = _computeHealth(
        utilizationPercent: utilization,
        warningThreshold: row.alertThresholdPercent,
        dangerThreshold: row.dangerThresholdPercent,
      );

      return BudgetEntity(
        id: row.id,
        workspaceId: row.workspaceId,
        categoryId: row.categoryId,
        categoryName:
            row.categoryId == null ? null : catById[row.categoryId]?.name,
        name: row.name,
        limitPaisa: row.limitPaisa,
        spentPaisa: spentPaisa,
        remainingPaisa: remainingPaisa,
        utilizationPercent: utilization,
        periodType: row.periodType,
        year: row.year,
        month: row.month,
        warningThresholdPercent: row.alertThresholdPercent,
        dangerThresholdPercent: row.dangerThresholdPercent,
        healthStatus: health,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
    }).toList();
  }

  @override
  Stream<List<BudgetEntity>> watchBudgetsForPeriod({
    required String workspaceId,
    required int year,
    required int month,
  }) {
    return (_db.select(_db.budgets)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.year.equals(year) &
                t.month.equals(month),
          ))
        .watch()
        .asyncMap(
          (_) => listBudgetsForPeriod(
            workspaceId: workspaceId,
            year: year,
            month: month,
          ),
        );
  }

  @override
  Future<BudgetEntity> createBudget({
    required String workspaceId,
    String? categoryId,
    required String name,
    required int limitPaisa,
    required int year,
    required int month,
    int warningThresholdPercent = 80,
    int dangerThresholdPercent = 100,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Budget name is required.');
    }
    if (limitPaisa <= 0) {
      throw const ValidationException('Budget limit must be greater than zero.');
    }
    if (warningThresholdPercent <= 0 ||
        warningThresholdPercent > dangerThresholdPercent) {
      throw const ValidationException(
        'Warning threshold must be positive and <= danger threshold.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = IdGenerator.nextUuid();

    await _db.transaction(() async {
      if (categoryId != null) {
        final cat = await (_db.select(_db.categories)
              ..where((t) => t.id.equals(categoryId)))
            .getSingleOrNull();
        if (cat == null || cat.workspaceId != workspaceId) {
          throw const WorkspaceIsolationException(
            'Budget category must belong to the active workspace.',
          );
        }
      }

      await _db.into(_db.budgets).insert(
            BudgetsCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              categoryId: Value(categoryId),
              name: trimmed,
              limitPaisa: limitPaisa,
              periodType: const Value('monthly'),
              year: year,
              month: month,
              alertThresholdPercent: Value(warningThresholdPercent),
              dangerThresholdPercent: Value(dangerThresholdPercent),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'budget',
              entityId: id,
              operation: 'insert',
              payloadJson: jsonEncode({
                'id': id,
                'name': trimmed,
                'limit_paisa': limitPaisa,
                'year': year,
                'month': month,
              }),
              idempotencyKey: 'budget-create-$id',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final all = await listBudgetsForPeriod(
      workspaceId: workspaceId,
      year: year,
      month: month,
    );
    return all.firstWhere((b) => b.id == id);
  }

  @override
  Future<BudgetEntity> updateBudget({
    required String workspaceId,
    required String budgetId,
    required String name,
    required int limitPaisa,
    int? warningThresholdPercent,
    int? dangerThresholdPercent,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Budget name is required.');
    }
    if (limitPaisa <= 0) {
      throw const ValidationException('Budget limit must be greater than zero.');
    }

    final now = DateTime.now().toUtc();
    late int year;
    late int month;

    await _db.transaction(() async {
      final existing = await (_db.select(_db.budgets)
            ..where(
              (t) =>
                  t.id.equals(budgetId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Budget $budgetId not found.');
      }

      final nextWarn = warningThresholdPercent ?? existing.alertThresholdPercent;
      final nextDanger =
          dangerThresholdPercent ?? existing.dangerThresholdPercent;
      if (nextWarn <= 0 || nextWarn > nextDanger) {
        throw const ValidationException(
          'Warning threshold must be positive and <= danger threshold.',
        );
      }

      year = existing.year;
      month = existing.month;
      final nextRev = existing.revision + 1;

      await (_db.update(_db.budgets)..where((t) => t.id.equals(budgetId)))
          .write(
        BudgetsCompanion(
          name: Value(trimmed),
          limitPaisa: Value(limitPaisa),
          alertThresholdPercent: Value(nextWarn),
          dangerThresholdPercent: Value(nextDanger),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'budget',
              entityId: budgetId,
              operation: 'update',
              payloadJson: jsonEncode({
                'id': budgetId,
                'name': trimmed,
                'limit_paisa': limitPaisa,
                'revision': nextRev,
              }),
              idempotencyKey: 'budget-upd-$budgetId-r$nextRev',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final all = await listBudgetsForPeriod(
      workspaceId: workspaceId,
      year: year,
      month: month,
    );
    return all.firstWhere((b) => b.id == budgetId);
  }

  @override
  Future<void> deleteBudget({
    required String workspaceId,
    required String budgetId,
  }) async {
    final now = DateTime.now().toUtc();
    await _db.transaction(() async {
      final existing = await (_db.select(_db.budgets)
            ..where(
              (t) =>
                  t.id.equals(budgetId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Budget $budgetId not found.');
      }

      final nextRev = existing.revision + 1;
      await (_db.update(_db.budgets)..where((t) => t.id.equals(budgetId)))
          .write(
        BudgetsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );
      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'budget',
              entityId: budgetId,
              operation: 'soft_delete',
              payloadJson: jsonEncode({'id': budgetId, 'revision': nextRev}),
              idempotencyKey: 'budget-del-$budgetId-r$nextRev',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });
  }

  static BudgetHealthStatus _computeHealth({
    required int utilizationPercent,
    required int warningThreshold,
    required int dangerThreshold,
  }) {
    if (utilizationPercent >= dangerThreshold) {
      return BudgetHealthStatus.danger;
    }
    if (utilizationPercent >= warningThreshold) {
      return BudgetHealthStatus.warning;
    }
    return BudgetHealthStatus.normal;
  }
}
