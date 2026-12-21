import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/utils/npr_formatter.dart';
import '../../../../shared/widgets/hisab_buttons.dart';
import '../../../accounting/domain/journal_models.dart';
import '../../domain/finance_models.dart';
import '../widgets/category_icon_helper.dart';
import 'transaction_form_screen.dart';

/// Displays complete details, receipt attachments, audit history, and
/// draft edit/delete or posted reversal controls for a single transaction.
class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({
    super.key,
    required this.workspaceId,
    required this.transactionId,
  });

  final String workspaceId;
  final String transactionId;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  Future<void> _confirmReversal(TransactionEntity tx) async {
    final reasonController = TextEditingController(text: 'Correction reversal');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceWhite,
        title: const Text('Record Reversal'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Posted transactions are immutable. Recording a reversal preserves history and restores the account balance.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonController,
              decoration: const InputDecoration(labelText: 'Reversal Reason'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.expenseRed,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reverse'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final reason = reasonController.text.trim();
    if (reason.isEmpty) return;

    await ref.read(transactionRepositoryProvider).reversePostedTransaction(
          workspaceId: widget.workspaceId,
          transactionId: tx.id,
          reason: reason,
        );
    ref.read(dashboardRefreshTickProvider.notifier).state++;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final txFuture = ref.watch(transactionRepositoryProvider).getTransactionById(
          workspaceId: widget.workspaceId,
          transactionId: widget.transactionId,
        );
    final receiptsFuture = ref
        .watch(documentRepositoryProvider)
        .listReceiptsForTransaction(
          workspaceId: widget.workspaceId,
          transactionId: widget.transactionId,
        );
    final auditFuture = ref
        .watch(transactionRepositoryProvider)
        .listEntityAuditLogs(
          workspaceId: widget.workspaceId,
          entityId: widget.transactionId,
        );

    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      appBar: AppBar(title: const Text('Transaction Details')),
      body: FutureBuilder<
          ({
            TransactionEntity? tx,
            List<ReceiptDocumentEntity> receipts,
            List<AuditLogEntity> audits,
          })>(
        future: Future.wait<Object?>([txFuture, receiptsFuture, auditFuture])
            .then(
          (r) => (
            tx: r[0] as TransactionEntity?,
            receipts: r[1] as List<ReceiptDocumentEntity>,
            audits: r[2] as List<AuditLogEntity>,
          ),
        ),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final tx = snapshot.data!.tx;
          if (tx == null) {
            return const Center(child: Text('Transaction not found.'));
          }

          final receipts = snapshot.data!.receipts;
          final audits = snapshot.data!.audits;
          final isExpense = tx.transactionType == TransactionType.expense;
          final isTransfer = tx.transactionType == TransactionType.transfer;
          final signedAmount = isExpense ? -tx.amountPaisa : tx.amountPaisa;
          final amountColor = isTransfer
              ? AppColors.infoBlue
              : (isExpense ? AppColors.expenseRed : AppColors.incomeGreen);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.pagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                    border: Border.all(color: AppColors.divider),
                    boxShadow: AppSpacing.cardShadow,
                  ),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: amountColor.withValues(alpha: 0.12),
                        child: Icon(
                          isTransfer
                              ? Icons.swap_horiz_rounded
                              : CategoryVisualHelper.iconFor(
                                  tx.categoryIconName,
                                ),
                          color: amountColor,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        tx.description,
                        textAlign: TextAlign.center,
                        style: AppTypography.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isTransfer
                            ? NprFormatter.format(tx.amountPaisa)
                            : NprFormatter.format(signedAmount, showSign: true),
                        style: AppTypography.displayLarge.copyWith(
                          color: amountColor,
                          fontSize: 28,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Chip(
                        label: Text(
                          '${tx.transactionType.value.toUpperCase()} • ${tx.status.value.toUpperCase()}',
                          style: AppTypography.labelSmall.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        backgroundColor: AppColors.surfaceSubtle,
                        side: BorderSide.none,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Metadata Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceWhite,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    children: [
                      _DetailRow(
                        label: isTransfer ? 'From Account' : 'Account',
                        value: tx.accountName ?? tx.accountId,
                      ),
                      if (isTransfer && tx.destinationAccountName != null)
                        _DetailRow(
                          label: 'To Account',
                          value: tx.destinationAccountName!,
                        ),
                      if (!isTransfer)
                        _DetailRow(
                          label: 'Category',
                          value: tx.categoryName ?? 'Uncategorized',
                        ),
                      _DetailRow(
                        label: 'Date',
                        value: tx.transactionDate
                            .toLocal()
                            .toString()
                            .substring(0, 16),
                      ),
                      if (tx.notes != null && tx.notes!.isNotEmpty)
                        _DetailRow(label: 'Notes', value: tx.notes!),
                      _DetailRow(
                        label: 'Revision',
                        value: 'v${tx.revision} (${tx.syncStatus.value})',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // Receipts
                Text('Receipt Attachments', style: AppTypography.titleMedium),
                const SizedBox(height: 8),
                if (receipts.isEmpty)
                  Text(
                    'No receipts attached.',
                    style: AppTypography.bodySmall,
                  )
                else
                  ...receipts.map(
                    (doc) => Card(
                      color: AppColors.surfaceWhite,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.divider),
                      ),
                      child: Column(
                        children: [
                          ListTile(
                            leading: Icon(
                              doc.mimeType.contains('pdf')
                                  ? Icons.picture_as_pdf_outlined
                                  : Icons.image_outlined,
                              color: AppColors.forestGreen,
                            ),
                            title: Text(doc.fileName),
                            subtitle: Text(
                              doc.fileExists
                                  ? '${(doc.sizeBytes / 1024).ceil()} KB • SHA256 ${doc.sha256Checksum.substring(0, 8)}...'
                                  : 'File missing from private storage',
                            ),
                          ),
                          if (doc.fileExists &&
                              doc.mimeType.startsWith('image/'))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.file(
                                  File(doc.localPrivatePath),
                                  height: 160,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Text(
                                    'Unable to preview image receipt.',
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 18),

                // Audit History
                Text('Audit History', style: AppTypography.titleMedium),
                const SizedBox(height: 8),
                if (audits.isEmpty)
                  Text(
                    'Created at ${tx.createdAt.toLocal().toString().substring(0, 16)}',
                    style: AppTypography.bodySmall,
                  )
                else
                  ...audits.map(
                    (a) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• ${a.action.toUpperCase()} at ${a.createdAt.toLocal().toString().substring(0, 16)}',
                        style: AppTypography.bodySmall,
                      ),
                    ),
                  ),
                const SizedBox(height: 22),

                // Permitted Actions
                if (tx.status == FinancialRecordStatus.draft) ...[
                  HisabPrimaryButton(
                    label: 'Edit or Post Draft',
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TransactionFormScreen(
                            transactionType: tx.transactionType,
                            existingDraft: tx,
                          ),
                        ),
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await ref
                            .read(transactionRepositoryProvider)
                            .deleteDraftTransaction(
                              workspaceId: widget.workspaceId,
                              transactionId: tx.id,
                            );
                        ref.read(dashboardRefreshTickProvider.notifier).state++;
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      child: Text(
                        'Delete Draft',
                        style: AppTypography.titleSmall.copyWith(
                          color: AppColors.expenseRed,
                        ),
                      ),
                    ),
                  ),
                ] else if (tx.status == FinancialRecordStatus.posted &&
                    tx.reversedTransactionId == null) ...[
                  HisabPrimaryButton(
                    label: 'Record Reversal (Preserve Audit Trail)',
                    backgroundColor: AppColors.expenseRed,
                    onPressed: () => _confirmReversal(tx),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: AppTypography.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppTypography.titleSmall,
            ),
          ),
        ],
      ),
    );
  }
}
