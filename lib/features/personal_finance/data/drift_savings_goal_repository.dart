import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../accounting/domain/journal_models.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';

class DriftSavingsGoalRepository implements SavingsGoalRepository {
  DriftSavingsGoalRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<SavingsGoalEntity>> listGoals(String workspaceId) async {
    final rows = await (_db.select(_db.savingsGoals)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_mapGoal).toList();
  }

  @override
  Stream<List<SavingsGoalEntity>> watchGoals(String workspaceId) {
    return (_db.select(_db.savingsGoals)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch()
        .map((rows) => rows.map(_mapGoal).toList());
  }

  @override
  Future<SavingsGoalEntity> createGoal({
    required String workspaceId,
    required String name,
    required int targetAmountPaisa,
    DateTime? targetDate,
    int initialSavedPaisa = 0,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationException('Goal title cannot be empty.');
    }
    if (targetAmountPaisa <= 0) {
      throw const ValidationException('Target amount must be above zero.');
    }
    if (initialSavedPaisa < 0) {
      throw const ValidationException('Saved amount cannot be negative.');
    }

    final now = DateTime.now().toUtc();
    final id = IdGenerator.nextUuid();

    await _db.transaction(() async {
      await _db.into(_db.savingsGoals).insert(
            SavingsGoalsCompanion.insert(
              id: id,
              workspaceId: workspaceId,
              name: trimmed,
              targetAmountPaisa: targetAmountPaisa,
              savedAmountPaisa: Value(initialSavedPaisa),
              targetDate: Value(targetDate?.toUtc()),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final summary = jsonEncode({
        'id': id,
        'name': trimmed,
        'target_amount_paisa': targetAmountPaisa,
        'saved_amount_paisa': initialSavedPaisa,
      });

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'savings_goal',
              entityId: id,
              action: 'create',
              newSummary: summary,
              createdAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'savings_goal',
              entityId: id,
              operation: 'insert',
              payloadJson: summary,
              idempotencyKey: 'goal-create-$id',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.savingsGoals)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return _mapGoal(row);
  }

  @override
  Future<SavingsGoalEntity> addContribution({
    required String workspaceId,
    required String goalId,
    required int amountPaisa,
    String? note,
  }) async {
    if (amountPaisa <= 0) {
      throw const ValidationException(
        'Contribution amount must be greater than zero.',
      );
    }
    return _mutateSavedAmount(
      workspaceId: workspaceId,
      goalId: goalId,
      deltaPaisa: amountPaisa,
      action: 'contribute',
      reason: note?.trim().isNotEmpty == true ? note!.trim() : 'Goal contribution',
    );
  }

  @override
  Future<SavingsGoalEntity> recordWithdrawalOrAdjustment({
    required String workspaceId,
    required String goalId,
    required int deltaPaisa,
    required String reason,
  }) async {
    if (deltaPaisa == 0) {
      throw const ValidationException('Adjustment delta cannot be zero.');
    }
    if (reason.trim().isEmpty) {
      throw const ValidationException(
        'A reason is required for goal withdrawals or adjustments.',
      );
    }
    return _mutateSavedAmount(
      workspaceId: workspaceId,
      goalId: goalId,
      deltaPaisa: deltaPaisa,
      action: deltaPaisa < 0 ? 'withdraw' : 'adjust',
      reason: reason.trim(),
    );
  }

  Future<SavingsGoalEntity> _mutateSavedAmount({
    required String workspaceId,
    required String goalId,
    required int deltaPaisa,
    required String action,
    required String reason,
  }) async {
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final existing = await (_db.select(_db.savingsGoals)
            ..where(
              (t) =>
                  t.id.equals(goalId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (existing == null) {
        throw NotFoundException('Savings goal $goalId not found.');
      }

      final nextSaved = existing.savedAmountPaisa + deltaPaisa;
      if (nextSaved < 0) {
        throw const ValidationException(
          'Cannot withdraw more than the currently saved goal amount.',
        );
      }
      final nextRev = existing.revision + 1;

      await (_db.update(_db.savingsGoals)..where((t) => t.id.equals(goalId)))
          .write(
        SavingsGoalsCompanion(
          savedAmountPaisa: Value(nextSaved),
          updatedAt: Value(now),
          revision: Value(nextRev),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      final prevJson = jsonEncode({
        'saved_amount_paisa': existing.savedAmountPaisa,
        'revision': existing.revision,
      });
      final newJson = jsonEncode({
        'saved_amount_paisa': nextSaved,
        'delta_paisa': deltaPaisa,
        'reason': reason,
        'revision': nextRev,
      });

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'savings_goal',
              entityId: goalId,
              action: action,
              previousSummary: Value(prevJson),
              newSummary: newJson,
              createdAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'savings_goal',
              entityId: goalId,
              operation: 'update',
              payloadJson: newJson,
              idempotencyKey: 'goal-$action-$goalId-r$nextRev',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.savingsGoals)
          ..where((t) => t.id.equals(goalId)))
        .getSingle();
    return _mapGoal(row);
  }

  @override
  Future<List<AuditLogEntity>> listGoalAuditHistory({
    required String workspaceId,
    required String goalId,
  }) async {
    final rows = await (_db.select(_db.auditLogs)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.entityType.equals('savings_goal') &
                t.entityId.equals(goalId),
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

  SavingsGoalEntity _mapGoal(SavingsGoalRow r) => SavingsGoalEntity(
        id: r.id,
        workspaceId: r.workspaceId,
        name: r.name,
        targetAmountPaisa: r.targetAmountPaisa,
        savedAmountPaisa: r.savedAmountPaisa,
        targetDate: r.targetDate,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
      );
}
