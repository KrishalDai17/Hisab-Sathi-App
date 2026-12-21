import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/utils/npr_formatter.dart';
import '../../business/domain/business_models.dart';
import '../../business/domain/business_repositories.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../personal_finance/domain/finance_repositories.dart';
import '../domain/ai_models.dart';
import '../domain/nepali_nlp_utils.dart';
import 'ai_nlu_and_provider_service.dart';

class FinancialActionParser {
  static final DateFormat _adFmt = DateFormat('yyyy-MM-dd');

  /// Builds an unposted [AiActionDraft] with clear preview rows and
  /// high-impact threshold flagging (>= NPR 50,000 or credit sales/purchases).
  AiActionDraft buildDraft({
    required String draftId,
    required String requestId,
    required AiExtractedEntities entities,
    required AiWorkspaceContextSnapshot snapshot,
    String? idempotencyKey,
  }) {
    final wsId = entities.workspaceId ?? snapshot.activePersonalWorkspace.id;
    final rows = <AiDraftPreviewRow>[
      AiDraftPreviewRow(label: 'Action', value: entities.intent.label),
      AiDraftPreviewRow(
        label: 'Workspace',
        value: entities.workspaceName ??
            (entities.intent.isBusinessIntent ? 'Business' : 'Personal'),
      ),
      if (entities.amountPaisa != null)
        AiDraftPreviewRow(
          label: 'Amount',
          value: NprFormatter.format(entities.amountPaisa!),
        ),
      if (entities.categoryName != null)
        AiDraftPreviewRow(label: 'Category', value: entities.categoryName!),
      if (entities.customerName != null)
        AiDraftPreviewRow(label: 'Customer', value: entities.customerName!),
      if (entities.supplierName != null)
        AiDraftPreviewRow(label: 'Supplier', value: entities.supplierName!),
      if (entities.productName != null)
        AiDraftPreviewRow(
          label: 'Item',
          value: '${entities.productName} x ${entities.quantity}',
        ),
      if (entities.accountName != null)
        AiDraftPreviewRow(
          label: entities.intent == AiIntentType.personalTransfer
              ? 'From Account'
              : 'Account',
          value: entities.accountName!,
        ),
      if (entities.destinationAccountName != null)
        AiDraftPreviewRow(
          label: 'To Account',
          value: entities.destinationAccountName!,
        ),
      if (entities.intent == AiIntentType.createSalesInvoice ||
          entities.intent == AiIntentType.recordPurchase)
        AiDraftPreviewRow(
          label: 'Settlement',
          value: entities.isCredit ? 'Credit (Udhaar)' : 'Cash / Immediate',
        ),
      AiDraftPreviewRow(
        label: 'Date',
        value: entities.bsDateLabel != null && entities.bsDateLabel!.isNotEmpty
            ? '${_adFmt.format(entities.date)} (${entities.bsDateLabel})'
            : _adFmt.format(entities.date),
      ),
    ];

    final isHighImpact = (entities.amountPaisa ?? 0) >= 5000000 ||
        (entities.isCredit &&
            (entities.intent == AiIntentType.createSalesInvoice ||
                entities.intent == AiIntentType.recordPurchase));

    return AiActionDraft(
      id: draftId,
      requestId: requestId,
      workspaceId: wsId,
      entities: entities,
      previewTitle: entities.intent.label,
      previewRows: rows,
      status: AiDraftStatus.pendingConfirmation,
      idempotencyKey: idempotencyKey ?? IdGenerator.idempotencyKey('ai-act'),
      isHighImpact: isHighImpact,
      createdAt: DateTime.now().toUtc(),
    );
  }
}

class FinancialActionValidator {
  String? validateDraft(
    AiActionDraft draft,
    AiWorkspaceContextSnapshot snapshot,
  ) {
    final e = draft.entities;
    if (!e.intent.isWriteAction) {
      return 'This message is not a writable financial action.';
    }
    if (e.ambiguityType != null) {
      return 'Please resolve the highlighted ambiguity before confirming.';
    }
    if (e.missingFields.isNotEmpty) {
      return 'Missing required fields: ${e.missingFields.join(', ')}.';
    }
    if (e.amountPaisa == null || e.amountPaisa! <= 0) {
      return 'Amount must be greater than NPR 0.';
    }

    if (e.intent.isBusinessIntent) {
      final wsExists =
          snapshot.businessWorkspaces.any((w) => w.id == draft.workspaceId);
      if (!wsExists) {
        return 'Target business workspace not found.';
      }
      final accts = snapshot.businessAccountsByWs[draft.workspaceId] ?? const [];
      if (!e.isCredit &&
          e.accountId != null &&
          !accts.any((a) => a.id == e.accountId)) {
        return 'Selected payment account does not belong to this business workspace.';
      }
      if (e.customerId != null) {
        final custs = snapshot.customersByWs[draft.workspaceId] ?? const [];
        if (!custs.any((c) => c.id == e.customerId)) {
          return 'Customer does not belong to this business workspace.';
        }
      }
      if (e.supplierId != null) {
        final sups = snapshot.suppliersByWs[draft.workspaceId] ?? const [];
        if (!sups.any((s) => s.id == e.supplierId)) {
          return 'Supplier does not belong to this business workspace.';
        }
      }
      if (e.intent == AiIntentType.createSalesInvoice &&
          e.isCredit &&
          e.customerId == null) {
        return 'Credit sale requires selecting a customer.';
      }
      if (e.intent == AiIntentType.recordCustomerPayment &&
          e.customerId == null) {
        return 'Customer payment requires selecting a customer.';
      }
    } else {
      if (draft.workspaceId != snapshot.activePersonalWorkspace.id) {
        return 'Personal transactions must remain inside the Personal workspace.';
      }
      if (e.accountId == null ||
          !snapshot.personalAccounts.any((a) => a.id == e.accountId)) {
        return 'Selected personal account was not found.';
      }
      if (e.intent == AiIntentType.personalTransfer) {
        if (e.destinationAccountId == null ||
            e.destinationAccountId == e.accountId) {
          return 'Select two different personal accounts for a transfer.';
        }
      }
    }
    return null;
  }
}

/// Executes ONLY explicitly confirmed [AiActionDraft]s using existing Phase 3
/// and Phase 4 repositories. Never writes unconfirmed AI transactions.
class FinancialActionExecutor {
  FinancialActionExecutor({
    required AppDatabase database,
    required TransactionRepository transactionRepository,
    required AccountRepository accountRepository,
    required InvoiceAndPaymentRepository invoiceAndPaymentRepository,
  })  : _db = database,
        _txRepo = transactionRepository,
        _acctRepo = accountRepository,
        _invPayRepo = invoiceAndPaymentRepository;

  final AppDatabase _db;
  final TransactionRepository _txRepo;
  final AccountRepository _acctRepo;
  final InvoiceAndPaymentRepository _invPayRepo;

  Future<String> executeConfirmedDraft({
    required AiActionDraft draft,
    required bool highImpactAcknowledged,
  }) async {
    if (draft.status == AiDraftStatus.confirmed) {
      throw const DuplicateOperationException(
        'This AI draft was already confirmed and executed.',
      );
    }
    if (draft.status != AiDraftStatus.pendingConfirmation) {
      throw const ImmutableRecordException(
        'Cancelled or superseded drafts cannot be executed.',
      );
    }
    if (draft.isHighImpact && !highImpactAcknowledged) {
      throw const ValidationException(
        'Explicit high-impact confirmation is required before posting.',
      );
    }

    final e = draft.entities;
    final amount = e.amountPaisa;
    if (amount == null || amount <= 0) {
      throw const ValidationException('Invalid amount.');
    }

    late String resultSummary;

    switch (e.intent) {
      case AiIntentType.addPersonalExpense:
        final tx = await _txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: draft.workspaceId,
            accountId: e.accountId!,
            categoryId: e.categoryId,
            transactionType: TransactionType.expense,
            amountPaisa: amount,
            description: e.description ?? 'Expense (Hisab AI)',
            notes: 'Confirmed via Hisab AI',
            transactionDate: e.date,
            status: FinancialRecordStatus.posted,
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? 'सफलतापूर्वक रेकर्ड गरियो: ${NprFormatter.format(tx.amountPaisa)} (${tx.categoryName ?? "खर्च"})।'
            : 'Recorded expense ${NprFormatter.format(tx.amountPaisa)} under ${tx.categoryName ?? "Expense"}.';

      case AiIntentType.addPersonalIncome:
        final tx = await _txRepo.createTransaction(
          CreateTransactionInput(
            workspaceId: draft.workspaceId,
            accountId: e.accountId!,
            categoryId: e.categoryId,
            transactionType: TransactionType.income,
            amountPaisa: amount,
            description: e.description ?? 'Income (Hisab AI)',
            notes: 'Confirmed via Hisab AI',
            transactionDate: e.date,
            status: FinancialRecordStatus.posted,
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? 'सफलतापूर्वक आम्दानी रेकर्ड गरियो: ${NprFormatter.format(tx.amountPaisa)}।'
            : 'Recorded income ${NprFormatter.format(tx.amountPaisa)} into ${tx.accountName ?? "account"}.';

      case AiIntentType.personalTransfer:
        await _acctRepo.transferBetweenAccounts(
          TransferInput(
            workspaceId: draft.workspaceId,
            sourceAccountId: e.accountId!,
            destinationAccountId: e.destinationAccountId!,
            amountPaisa: amount,
            description: e.description ?? 'Transfer via Hisab AI',
            transactionDate: e.date,
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? '${NprFormatter.format(amount)} ${e.accountName} बाट ${e.destinationAccountName} मा ट्रान्सफर भयो।'
            : 'Transferred ${NprFormatter.format(amount)} from ${e.accountName} to ${e.destinationAccountName}.';

      case AiIntentType.createSalesInvoice:
        final inv = await _invPayRepo.createAndPostInvoice(
          CreateInvoiceInput(
            workspaceId: draft.workspaceId,
            invoiceType: InvoiceType.sale,
            customerId: e.customerId,
            items: [
              InvoiceLineInput(
                productId: e.productId,
                itemName: e.productName ?? 'Goods Sold (Hisab AI)',
                quantity: e.quantity,
                unitPricePaisa:
                    e.quantity > 1 ? amount ~/ e.quantity : amount,
              ),
            ],
            amountPaidPaisa: e.isCredit ? 0 : amount,
            paymentAccountId: e.accountId,
            paymentMethod: e.paymentMethod,
            issuedAt: e.date,
            notes: 'Confirmed via Hisab AI',
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? 'बिक्री बिल ${inv.invoiceNumber} (${NprFormatter.format(inv.totalAmountPaisa)}) पोस्ट भयो।'
            : 'Posted sales invoice ${inv.invoiceNumber} for ${NprFormatter.format(inv.totalAmountPaisa)}.';

      case AiIntentType.recordCustomerPayment:
        final pay = await _invPayRepo.recordPayment(
          RecordBusinessPaymentInput(
            workspaceId: draft.workspaceId,
            customerId: e.customerId,
            accountId: e.accountId!,
            paymentDirection: 'inbound',
            paymentMethod: e.paymentMethod,
            paymentCategory: 'customer_receipt',
            amountPaisa: amount,
            paidAt: e.date,
            notes: e.description ?? 'Customer receipt via Hisab AI',
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? '${pay.customerName ?? "ग्राहक"} बाट ${NprFormatter.format(pay.amountPaisa)} प्राप्त रेकर्ड भयो।'
            : 'Recorded customer payment of ${NprFormatter.format(pay.amountPaisa)} from ${pay.customerName ?? "customer"}.';

      case AiIntentType.recordPurchase:
        final pur = await _invPayRepo.createAndPostInvoice(
          CreateInvoiceInput(
            workspaceId: draft.workspaceId,
            invoiceType: InvoiceType.purchase,
            supplierId: e.supplierId,
            items: [
              InvoiceLineInput(
                productId: e.productId,
                itemName: e.productName ?? 'Stock Purchase (Hisab AI)',
                quantity: e.quantity,
                unitPricePaisa:
                    e.quantity > 1 ? amount ~/ e.quantity : amount,
              ),
            ],
            amountPaidPaisa: e.isCredit ? 0 : amount,
            paymentAccountId: e.accountId,
            paymentMethod: e.paymentMethod,
            issuedAt: e.date,
            notes: 'Confirmed via Hisab AI',
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? 'खरिद बिल ${pur.invoiceNumber} (${NprFormatter.format(pur.totalAmountPaisa)}) पोस्ट भयो।'
            : 'Posted purchase ${pur.invoiceNumber} for ${NprFormatter.format(pur.totalAmountPaisa)}.';

      case AiIntentType.recordBusinessExpense:
        final tx = await _invPayRepo.recordBusinessExpense(
          RecordBusinessExpenseInput(
            workspaceId: draft.workspaceId,
            accountId: e.accountId!,
            categoryId: e.categoryId!,
            amountPaisa: amount,
            description: e.description ?? 'Business Expense (Hisab AI)',
            date: e.date,
            notes: 'Confirmed via Hisab AI',
            paymentMethod: e.paymentMethod,
            idempotencyKey: draft.idempotencyKey,
          ),
        );
        resultSummary = e.isNepaliPreferred
            ? 'व्यवसाय खर्च ${NprFormatter.format(tx.amountPaisa)} रेकर्ड भयो।'
            : 'Recorded business expense ${NprFormatter.format(tx.amountPaisa)}.';

      default:
        throw const ValidationException('Unsupported action type.');
    }

    final now = DateTime.now().toUtc();
    await (_db.update(_db.aiActionDrafts)
          ..where((t) => t.id.equals(draft.id)))
        .write(
      AiActionDraftsCompanion(
        confirmationStatus: Value(AiDraftStatus.confirmed.value),
        confirmedAt: Value(now),
        updatedAt: Value(now),
        revision: const Value(2),
      ),
    );

    await _db.into(_db.auditLogs).insert(
          AuditLogsCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: draft.workspaceId,
            entityType: 'ai_action_draft',
            entityId: draft.id,
            action: 'confirm',
            newSummary: jsonEncode({
              'intent': e.intent.value,
              'amount_paisa': amount,
              'idempotency_key': draft.idempotencyKey,
            }),
            createdAt: now,
          ),
        );

    return resultSummary;
  }
}

/// Manages multi-turn conversational slot filling and follow-up modifications
/// on unconfirmed drafts, while never modifying confirmed transactions.
class ConversationContextService {
  /// Returns `null` if the message is a brand-new standalone command/question;
  /// otherwise returns an updated [AiExtractedEntities] bound to [pendingDraft].
  AiExtractedEntities? tryMergeWithPendingDraft({
    required String rawInput,
    required AiActionDraft? pendingDraft,
    required AiWorkspaceContextSnapshot snapshot,
  }) {
    if (pendingDraft == null ||
        pendingDraft.status != AiDraftStatus.pendingConfirmation) {
      return null;
    }

    final norm = NepaliNlpUtils.normalizeNumerals(rawInput).toLowerCase().trim();
    final base = pendingDraft.entities;

    // 1. Incremental amount adjustment ("त्यसमा २०० थप", "add 200 more")
    if (_matchesAny(norm, ['त्यसमा', 'थप', 'बढाउ', 'add more', 'increase by'])) {
      final delta = NepaliNlpUtils.extractAmountPaisa(rawInput);
      if (delta != null && delta > 0) {
        final newAmount = (base.amountPaisa ?? 0) + delta;
        return base.copyWith(
          amountPaisa: newAmount,
          paidAmountPaisa: base.isCredit ? 0 : newAmount,
          missingFields:
              base.missingFields.where((f) => f != 'amount').toList(),
        );
      }
    }

    // 2. Date correction ("त्यो आजको होइन, हिजोको हो", "make it yesterday")
    if (_matchesAny(norm, [
      'आजको होइन',
      'हिजोको',
      'अस्तिको',
      'not today',
      'make it yesterday',
      'change date',
    ])) {
      final dateInfo = NepaliNlpUtils.extractDateInfo(rawInput);
      return base.copyWith(
        date: dateInfo.date,
        bsDateLabel: dateInfo.bsLabel,
        isDateUncertain: dateInfo.isUncertain,
        clearAmbiguity: !dateInfo.isUncertain,
      );
    }

    // 3. Account change ("अर्को account बाट राख", "use bank instead")
    final accounts = base.intent.isBusinessIntent
        ? (snapshot.businessAccountsByWs[pendingDraft.workspaceId] ??
            const <AccountEntity>[])
        : snapshot.personalAccounts;

    if (_matchesAny(norm, ['अर्को account', 'अर्को खाता', 'other account', 'switch account'])) {
      final alt =
          accounts.where((a) => a.id != base.accountId).firstOrNull;
      if (alt != null) {
        return base.copyWith(
          accountId: alt.id,
          accountName: alt.name,
          missingFields:
              base.missingFields.where((f) => f != 'account').toList(),
        );
      }
    }

    // 4. Customer clarification ("Ram को कुरा गर्दैछु")
    if (_matchesAny(norm, ['कुरा गर्दैछु', 'talking about', 'i mean'])) {
      final custs = snapshot.customersByWs[pendingDraft.workspaceId] ?? const [];
      for (final c in custs) {
        if (norm.contains(c.name.toLowerCase())) {
          return base.copyWith(
            customerId: c.id,
            customerName: c.name,
            missingFields:
                base.missingFields.where((f) => f != 'customer').toList(),
            clearAmbiguity: true,
          );
        }
      }
    }

    // 5. Slot filling when pendingDraft explicitly asked for missing fields
    if (base.missingFields.isNotEmpty) {
      var updated = base;
      var matchedSlot = false;

      if (base.missingFields.contains('category')) {
        final cats = base.intent.isBusinessIntent
            ? (snapshot.businessCategoriesByWs[pendingDraft.workspaceId] ??
                const <CategoryEntity>[])
            : snapshot.personalCategories;
        final typeNeed =
            base.intent == AiIntentType.addPersonalIncome ? 'income' : 'expense';
        final cat = cats.where((c) => c.categoryType == typeNeed).where((c) {
          return norm.contains(c.name.toLowerCase()) ||
              (c.nameNe != null && norm.contains(c.nameNe!.toLowerCase())) ||
              (norm.contains('खाना') && c.name == 'Food') ||
              (norm.contains('food') && c.name == 'Food') ||
              (norm.contains('चिया') &&
                  (c.name == 'Food' || c.name == 'Food and refreshments'));
        }).firstOrNull;
        if (cat != null) {
          updated = updated.copyWith(
            categoryId: cat.id,
            categoryName: cat.name,
            description: '${cat.name} (Voice AI)',
            missingFields:
                updated.missingFields.where((f) => f != 'category').toList(),
          );
          matchedSlot = true;
        }
      }

      if (base.missingFields.contains('account')) {
        final acct = accounts.where((a) {
          return norm.contains(a.name.toLowerCase()) ||
              ((norm.contains('cash') || norm.contains('नगद')) &&
                  a.accountKind == 'cash') ||
              ((norm.contains('bank') || norm.contains('बैंक')) &&
                  a.accountKind == 'bank');
        }).firstOrNull;
        if (acct != null) {
          updated = updated.copyWith(
            accountId: acct.id,
            accountName: acct.name,
            missingFields:
                updated.missingFields.where((f) => f != 'account').toList(),
          );
          matchedSlot = true;
        }
      }

      if (matchedSlot) return updated;
    }

    return null;
  }

  static bool _matchesAny(String text, List<String> keywords) {
    for (final k in keywords) {
      if (text.contains(k)) return true;
    }
    return false;
  }
}
