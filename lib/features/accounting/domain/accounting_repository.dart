import 'journal_models.dart';

abstract interface class AccountingRepository {
  /// Validates `SUM(debits) == SUM(credits)`, non-empty valid lines,
  /// workspace account ownership, and duplicate idempotency before atomically
  /// inserting journal entry, lines, audit log, and outbox event.
  Future<JournalEntryEntity> postJournalEntry(PostJournalEntryInput input);

  Future<JournalEntryEntity?> getJournalEntry({
    required String workspaceId,
    required String entryId,
  });

  Future<List<JournalEntryEntity>> listJournalEntries(String workspaceId);

  /// Records a balanced reversal entry swapping debits and credits while
  /// marking the original entry `reversed` and recording an audit trail.
  Future<JournalEntryEntity> reverseJournalEntry({
    required String workspaceId,
    required String entryId,
    required String reason,
    String? idempotencyKey,
  });

  Future<List<AuditLogEntity>> listAuditLogs(String workspaceId);
}
