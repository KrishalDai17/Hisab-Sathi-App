import 'dart:convert';
import 'dart:io';
import 'package:drift/drift.dart' hide DatabaseOpener;
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_opener.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/security/backup_restore_service.dart';
import '../../../core/utils/id_generator.dart';
import '../domain/finance_models.dart';
import '../domain/finance_repositories.dart';
import 'drift_account_repository.dart';
import 'drift_budget_repository.dart';

class DriftDocumentRepository implements DocumentRepository {
  DriftDocumentRepository(
    this._db, {
    BackupRestoreService backupService = const BackupRestoreService(),
  }) : _backupService = backupService;

  final AppDatabase _db;
  final BackupRestoreService _backupService;

  @override
  Future<ReceiptDocumentEntity> attachReceiptToTransaction({
    required String workspaceId,
    required String transactionId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
    Directory? overrideReceiptsDirectory,
  }) async {
    if (bytes.isEmpty) {
      throw const ValidationException('Receipt file cannot be empty.');
    }

    final tx = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.id.equals(transactionId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (tx == null) {
      throw const WorkspaceIsolationException(
        'Cannot attach receipt: transaction not found in this workspace.',
      );
    }

    final receiptsDir = await DatabaseOpener.resolvePrivateReceiptsDirectory(
      overrideDirectory: overrideReceiptsDirectory,
    );
    final saved = await _backupService.savePrivateReceipt(
      privateReceiptsDir: receiptsDir,
      workspaceId: workspaceId,
      fileName: fileName,
      bytes: bytes,
    );

    final now = DateTime.now().toUtc();
    final docId = IdGenerator.nextUuid();

    await _db.transaction(() async {
      await _db.into(_db.documents).insert(
            DocumentsCompanion.insert(
              id: docId,
              workspaceId: workspaceId,
              linkedEntityType: 'transaction',
              linkedEntityId: transactionId,
              fileName: fileName,
              mimeType: mimeType,
              localPrivatePath: saved.path,
              sha256Checksum: saved.sha256Hex,
              sizeBytes: saved.sizeBytes,
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.syncQueue).insert(
            SyncQueueCompanion.insert(
              id: IdGenerator.nextUuid(),
              workspaceId: workspaceId,
              entityType: 'document',
              entityId: docId,
              operation: 'insert',
              payloadJson: jsonEncode({
                'id': docId,
                'transaction_id': transactionId,
                'file_name': fileName,
                'mime_type': mimeType,
                'sha256': saved.sha256Hex,
              }),
              idempotencyKey: 'doc-attach-$docId',
              createdAt: now,
              updatedAt: now,
            ),
          );
    });

    final row = await (_db.select(_db.documents)
          ..where((t) => t.id.equals(docId)))
        .getSingle();
    return _mapDoc(row);
  }

  @override
  Future<List<ReceiptDocumentEntity>> listReceiptsForTransaction({
    required String workspaceId,
    required String transactionId,
  }) async {
    final rows = await (_db.select(_db.documents)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.linkedEntityType.equals('transaction') &
                t.linkedEntityId.equals(transactionId) &
                t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    return rows.map(_mapDoc).toList();
  }

  @override
  Future<void> removeReceipt({
    required String workspaceId,
    required String documentId,
  }) async {
    final existing = await (_db.select(_db.documents)
          ..where(
            (t) =>
                t.id.equals(documentId) &
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (existing == null) return;

    final now = DateTime.now().toUtc();
    await (_db.update(_db.documents)..where((t) => t.id.equals(documentId)))
        .write(
      DocumentsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        revision: Value(existing.revision + 1),
        syncStatus: Value(SyncStatus.pending.value),
      ),
    );
  }

  ReceiptDocumentEntity _mapDoc(DocumentRow r) {
    var exists = false;
    try {
      exists = File(r.localPrivatePath).existsSync();
    } catch (_) {
      exists = false;
    }
    return ReceiptDocumentEntity(
      id: r.id,
      workspaceId: r.workspaceId,
      linkedEntityType: r.linkedEntityType,
      linkedEntityId: r.linkedEntityId,
      fileName: r.fileName,
      mimeType: r.mimeType,
      localPrivatePath: r.localPrivatePath,
      sha256Checksum: r.sha256Checksum,
      sizeBytes: r.sizeBytes,
      createdAt: r.createdAt,
      fileExists: exists,
    );
  }
}

class DriftReportRepository implements ReportRepository {
  DriftReportRepository(this._db);

  final AppDatabase _db;

  @override
  Future<PersonalReportData> buildPersonalReport({
    required String workspaceId,
    required DateRangeFilter dateRange,
  }) async {
    final txs = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.workspaceId.equals(workspaceId) &
                t.deletedAt.isNull() &
                t.status.equals(FinancialRecordStatus.posted.value) &
                t.reversedTransactionId.isNull() &
                t.transactionDate
                    .isBiggerOrEqualValue(dateRange.startInclusive) &
                t.transactionDate.isSmallerThanValue(dateRange.endExclusive),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.transactionDate)]))
        .get();

    final categories = await (_db.select(_db.categories)
          ..where((t) => t.workspaceId.equals(workspaceId)))
        .get();
    final catMap = {for (final c in categories) c.id: c};

    var totalIncome = 0;
    var totalExpense = 0;
    final expenseTotals = <String?, int>{};
    final incomeTotals = <String?, int>{};
    final bucketTotals = <String, ({int inc, int exp})>{};

    for (final tx in txs) {
      if (tx.transactionType == TransactionType.transfer.value) {
        continue; // Transfers never count as income or expense
      }
      final local = tx.transactionDate.toLocal();
      final bucketKey = switch (dateRange.preset) {
        DatePeriodPreset.today => '${local.hour.toString().padLeft(2, '0')}:00',
        DatePeriodPreset.thisWeek => _weekdayShort(local.weekday),
        DatePeriodPreset.thisMonth => '${local.day}',
        DatePeriodPreset.thisYear => _monthShort(local.month),
        DatePeriodPreset.custom => '${_monthShort(local.month)} ${local.day}',
      };
      final cur = bucketTotals[bucketKey] ?? (inc: 0, exp: 0);

      if (tx.transactionType == TransactionType.income.value) {
        totalIncome += tx.amountPaisa;
        incomeTotals[tx.categoryId] =
            (incomeTotals[tx.categoryId] ?? 0) + tx.amountPaisa;
        bucketTotals[bucketKey] = (inc: cur.inc + tx.amountPaisa, exp: cur.exp);
      } else if (tx.transactionType == TransactionType.expense.value) {
        totalExpense += tx.amountPaisa;
        expenseTotals[tx.categoryId] =
            (expenseTotals[tx.categoryId] ?? 0) + tx.amountPaisa;
        bucketTotals[bucketKey] = (inc: cur.inc, exp: cur.exp + tx.amountPaisa);
      }
    }

    List<CategoryBreakdownItem> buildBreakdown(
      Map<String?, int> totals,
      int grandTotal,
      String fallbackColor,
    ) {
      final list = totals.entries.map((entry) {
        final cat = entry.key == null ? null : catMap[entry.key];
        final pct = grandTotal > 0 ? (entry.value * 100) ~/ grandTotal : 0;
        return CategoryBreakdownItem(
          categoryId: entry.key,
          categoryName: cat?.name ?? 'Uncategorized',
          colorHex: cat?.colorHex ?? fallbackColor,
          iconName: cat?.iconName ?? 'category',
          totalPaisa: entry.value,
          percentage: pct,
        );
      }).toList()
        ..sort((a, b) => b.totalPaisa.compareTo(a.totalPaisa));
      return list;
    }

    final accounts = await DriftAccountRepository(_db).listAccounts(workspaceId);
    final refLocal = dateRange.startInclusive.toLocal();
    final budgets = await DriftBudgetRepository(_db).listBudgetsForPeriod(
      workspaceId: workspaceId,
      year: refLocal.year,
      month: refLocal.month,
    );

    final trend = bucketTotals.entries
        .map(
          (e) => PeriodTrendPoint(
            label: e.key,
            incomePaisa: e.value.inc,
            expensePaisa: e.value.exp,
          ),
        )
        .toList();

    return PersonalReportData(
      workspaceId: workspaceId,
      dateRange: dateRange,
      totalIncomePaisa: totalIncome,
      totalExpensePaisa: totalExpense,
      netSavingsPaisa: totalIncome - totalExpense,
      expenseByCategory: buildBreakdown(expenseTotals, totalExpense, '#CF3131'),
      incomeByCategory: buildBreakdown(incomeTotals, totalIncome, '#187A4E'),
      accounts: accounts,
      trendPoints: trend,
      budgets: budgets,
    );
  }

  static String _weekdayShort(int weekday) => const [
        'Mon',
        'Tue',
        'Wed',
        'Thu',
        'Fri',
        'Sat',
        'Sun',
      ][weekday - 1];

  static String _monthShort(int month) => const [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ][month - 1];
}
