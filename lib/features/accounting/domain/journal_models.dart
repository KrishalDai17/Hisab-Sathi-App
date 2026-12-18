import '../../../core/constants/app_constants.dart';

class JournalLineInput {
  const JournalLineInput({
    required this.accountId,
    this.debitAmountPaisa = 0,
    this.creditAmountPaisa = 0,
    this.lineMemo,
  });

  final String accountId;
  final int debitAmountPaisa;
  final int creditAmountPaisa;
  final String? lineMemo;
}

class PostJournalEntryInput {
  const PostJournalEntryInput({
    required this.workspaceId,
    required this.description,
    required this.transactionDate,
    required this.lines,
    this.idempotencyKey,
    this.sourceEntityType,
    this.sourceEntityId,
  });

  final String workspaceId;
  final String description;
  final DateTime transactionDate;
  final List<JournalLineInput> lines;
  final String? idempotencyKey;
  final String? sourceEntityType;
  final String? sourceEntityId;
}

class JournalLineEntity {
  const JournalLineEntity({
    required this.id,
    required this.journalEntryId,
    required this.workspaceId,
    required this.accountId,
    required this.debitAmountPaisa,
    required this.creditAmountPaisa,
    this.lineMemo,
  });

  final String id;
  final String journalEntryId;
  final String workspaceId;
  final String accountId;
  final int debitAmountPaisa;
  final int creditAmountPaisa;
  final String? lineMemo;
}

class JournalEntryEntity {
  const JournalEntryEntity({
    required this.id,
    required this.workspaceId,
    required this.description,
    required this.transactionDate,
    required this.status,
    required this.idempotencyKey,
    this.reversedEntryId,
    required this.lines,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
  });

  final String id;
  final String workspaceId;
  final String description;
  final DateTime transactionDate;
  final FinancialRecordStatus status;
  final String idempotencyKey;
  final String? reversedEntryId;
  final List<JournalLineEntity> lines;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final SyncStatus syncStatus;

  int get totalDebitsPaisa =>
      lines.fold(0, (sum, l) => sum + l.debitAmountPaisa);

  int get totalCreditsPaisa =>
      lines.fold(0, (sum, l) => sum + l.creditAmountPaisa);

  bool get isBalanced => totalDebitsPaisa == totalCreditsPaisa;
}

class AuditLogEntity {
  const AuditLogEntity({
    required this.id,
    required this.workspaceId,
    required this.entityType,
    required this.entityId,
    required this.action,
    this.previousSummary,
    required this.newSummary,
    required this.createdAt,
  });

  final String id;
  final String workspaceId;
  final String entityType;
  final String entityId;
  final String action;
  final String? previousSummary;
  final String newSummary;
  final DateTime createdAt;
}
