import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/accounting_repository.dart';
import '../domain/journal_models.dart';

class DriftAccountingRepository implements AccountingRepository {
  DriftAccountingRepository(this._db);

  final AppDatabase _db;

  @override
  Future<JournalEntryEntity> postJournalEntry(
    PostJournalEntryInput input,
  ) async {
    final trimmedDesc = input.description.trim();
    if (trimmedDesc.isEmpty) {
      throw const ValidationException('Journal description cannot be empty.');
    }

    _validateLines(input.lines);

    final idempotencyKey =
        input.idempotencyKey ?? 'je-${IdGenerator.nextUuid()}';
    final entryId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      // Duplicate posting check
      final duplicate = await (_db.select(_db.journalEntries)
            ..where(
              (t) =>
                  t.workspaceId.equals(input.workspaceId) &
                  t.idempotencyKey.equals(idempotencyKey),
            ))
          .getSingleOrNull();
      if (duplicate != null) {
        throw DuplicateOperationException(
          'Journal entry with idempotency key "$idempotencyKey" already exists.',
        );
      }

      // Verify all accounts belong to the same workspace (strict isolation)
      for (final line in input.lines) {
        final account = await (_db.select(_db.accounts)
              ..where((t) => t.id.equals(line.accountId)))
            .getSingleOrNull();
        if (account == null) {
          throw NotFoundException('Account ${line.accountId} not found.');
        }
        if (account.workspaceId != input.workspaceId) {
          throw const WorkspaceIsolationException(
            'Journal line references an account outside the active workspace.',
          );
        }
      }

      await _db.into(_db.journalEntries).insert(
            JournalEntriesCompanion.insert(
              id: entryId,
              workspaceId: input.workspaceId,
              description: trimmedDesc,
              transactionDate: input.transactionDate.toUtc(),
              status: Value(FinancialRecordStatus.posted.value),
              idempotencyKey: idempotencyKey,
              sourceEntityType: Value(input.sourceEntityType),
              sourceEntityId: Value(input.sourceEntityId),
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (final line in input.lines) {
        await _db.into(_db.journalLines).insert(
              JournalLinesCompanion.insert(
                id: IdGenerator.nextUuid(),
                journalEntryId: entryId,
                workspaceId: input.workspaceId,
                accountId: line.accountId,
                debitAmountPaisa: Value(line.debitAmountPaisa),
                creditAmountPaisa: Value(line.creditAmountPaisa),
                lineMemo: Value(line.lineMemo),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      final payload = {
        'id': entryId,
        'workspace_id': input.workspaceId,
        'description': trimmedDesc,
        'status': 'posted',
        'line_count': input.lines.length,
        'total_paisa':
            input.lines.fold<int>(0, (s, l) => s + l.debitAmountPaisa),
      };
      final payloadJson = jsonEncode(payload);

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'journal_entry',
              entityId: entryId,
              action: 'post',
              newSummary: payloadJson,
              createdAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: input.workspaceId,
              entityType: 'journal_entry',
              entityId: entryId,
              operation: 'insert',
              payloadJson: payloadJson,
              idempotencyKey: 'outbox-$idempotencyKey',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    return (await getJournalEntry(
      workspaceId: input.workspaceId,
      entryId: entryId,
    ))!;
  }

  @override
  Future<JournalEntryEntity?> getJournalEntry({
    required String workspaceId,
    required String entryId,
  }) async {
    final row = await (_db.select(_db.journalEntries)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.id.equals(entryId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (row == null) return null;

    final lines = await (_db.select(_db.journalLines)
          ..where((t) => t.journalEntryId.equals(row.id)))
        .get();
    return _mapEntry(row, lines);
  }

  @override
  Future<List<JournalEntryEntity>> listJournalEntries(String workspaceId) async {
    final rows = await (_db.select(_db.journalEntries)
          ..where(
            (t) => t.workspaceId.equals(workspaceId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.transactionDate)]))
        .get();

    final result = <JournalEntryEntity>[];
    for (final row in rows) {
      final lines = await (_db.select(_db.journalLines)
            ..where((t) => t.journalEntryId.equals(row.id)))
          .get();
      result.add(_mapEntry(row, lines));
    }
    return result;
  }

  @override
  Future<JournalEntryEntity> reverseJournalEntry({
    required String workspaceId,
    required String entryId,
    required String reason,
    String? idempotencyKey,
  }) async {
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw const ValidationException('Journal reversal reason is required.');
    }

    final reversalKey = idempotencyKey ?? 'je-rev-${IdGenerator.nextUuid()}';
    final reversalId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();

    await _db.transaction(() async {
      final duplicate = await (_db.select(_db.journalEntries)
            ..where(
              (t) =>
                  t.workspaceId.equals(workspaceId) &
                  t.idempotencyKey.equals(reversalKey),
            ))
          .getSingleOrNull();
      if (duplicate != null) {
        throw DuplicateOperationException(
          'Journal reversal "$reversalKey" already exists.',
        );
      }

      final original = await (_db.select(_db.journalEntries)
            ..where(
              (t) =>
                  t.id.equals(entryId) &
                  t.workspaceId.equals(workspaceId) &
                  t.deletedAt.isNull(),
            ))
          .getSingleOrNull();
      if (original == null) {
        throw NotFoundException('Journal entry $entryId not found.');
      }
      if (original.status != FinancialRecordStatus.posted.value) {
        throw const ImmutableRecordException(
          'Only posted journal entries can be reversed.',
        );
      }

      final origLines = await (_db.select(_db.journalLines)
            ..where((t) => t.journalEntryId.equals(original.id)))
          .get();

      await (_db.update(_db.journalEntries)
            ..where((t) => t.id.equals(original.id)))
          .write(
        JournalEntriesCompanion(
          status: Value(FinancialRecordStatus.reversed.value),
          updatedAt: Value(now),
          revision: Value(original.revision + 1),
          syncStatus: Value(SyncStatus.pending.value),
        ),
      );

      await _db.into(_db.journalEntries).insert(
            JournalEntriesCompanion.insert(
              id: reversalId,
              workspaceId: workspaceId,
              description: 'Reversal (${original.description}): $trimmedReason',
              transactionDate: now,
              status: Value(FinancialRecordStatus.posted.value),
              idempotencyKey: reversalKey,
              reversedEntryId: Value(original.id),
              sourceEntityType: const Value('journal_reversal'),
              sourceEntityId: Value(original.id),
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (final line in origLines) {
        await _db.into(_db.journalLines).insert(
              JournalLinesCompanion.insert(
                id: IdGenerator.nextUuid(),
                journalEntryId: reversalId,
                workspaceId: workspaceId,
                accountId: line.accountId,
                // Swap debits and credits to cancel the original entry atomically
                debitAmountPaisa: Value(line.creditAmountPaisa),
                creditAmountPaisa: Value(line.debitAmountPaisa),
                lineMemo: Value('Reversal: ${line.lineMemo ?? ''}'),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      final auditJson = jsonEncode({
        'reversal_entry_id': reversalId,
        'reversed_entry_id': original.id,
        'reason': trimmedReason,
      });

      await _db.into(_db.auditLogs).insert(
            AuditLogsCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'journal_entry',
              entityId: reversalId,
              action: 'reverse',
              previousSummary: Value(
                jsonEncode({'original_entry_id': original.id}),
              ),
              newSummary: auditJson,
              createdAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'journal_entry',
              entityId: reversalId,
              operation: 'reverse',
              payloadJson: auditJson,
              idempotencyKey: 'outbox-$reversalKey',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    return (await getJournalEntry(
      workspaceId: workspaceId,
      entryId: reversalId,
    ))!;
  }

  @override
  Future<List<AuditLogEntity>> listAuditLogs(String workspaceId) async {
    final rows = await (_db.select(_db.auditLogs)
          ..where((t) => t.workspaceId.equals(workspaceId))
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

  void _validateLines(List<JournalLineInput> lines) {
    if (lines.length < 2) {
      throw const AccountingInvariantException(
        'A double-entry journal entry requires at least two lines.',
      );
    }

    var totalDebit = 0;
    var totalCredit = 0;

    for (final line in lines) {
      if (line.debitAmountPaisa < 0 || line.creditAmountPaisa < 0) {
        throw const AccountingInvariantException(
          'Journal debit and credit amounts cannot be negative.',
        );
      }
      final hasDebit = line.debitAmountPaisa > 0;
      final hasCredit = line.creditAmountPaisa > 0;
      if (hasDebit == hasCredit) {
        throw const AccountingInvariantException(
          'Each journal line must have either a positive debit or a positive credit, not both or zero.',
        );
      }
      totalDebit += line.debitAmountPaisa;
      totalCredit += line.creditAmountPaisa;
    }

    if (totalDebit == 0 || totalDebit != totalCredit) {
      throw AccountingInvariantException(
        'Unbalanced journal entry: debits ($totalDebit paisa) != credits ($totalCredit paisa).',
      );
    }
  }

  JournalEntryEntity _mapEntry(
    JournalEntryRow row,
    List<JournalLineRow> lines,
  ) {
    return JournalEntryEntity(
      id: row.id,
      workspaceId: row.workspaceId,
      description: row.description,
      transactionDate: row.transactionDate,
      status: FinancialRecordStatus.fromValue(row.status),
      idempotencyKey: row.idempotencyKey,
      reversedEntryId: row.reversedEntryId,
      lines: lines
          .map(
            (l) => JournalLineEntity(
              id: l.id,
              journalEntryId: l.journalEntryId,
              workspaceId: l.workspaceId,
              accountId: l.accountId,
              debitAmountPaisa: l.debitAmountPaisa,
              creditAmountPaisa: l.creditAmountPaisa,
              lineMemo: l.lineMemo,
            ),
          )
          .toList(),
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      revision: row.revision,
      syncStatus: SyncStatus.fromValue(row.syncStatus),
    );
  }
}
