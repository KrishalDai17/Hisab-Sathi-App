import 'dart:convert';
import 'package:drift/drift.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/id_generator.dart';
import '../../../core/utils/npr_formatter.dart';
import '../../business/domain/business_models.dart';
import '../../business/domain/business_repositories.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../personal_finance/domain/finance_repositories.dart';
import '../../workspace/domain/workspace_repository.dart';
import '../domain/ai_models.dart';
import 'ai_nlu_and_provider_service.dart';
import 'financial_action_engine.dart';
import 'financial_query_service.dart';

class AiAssistantService {
  AiAssistantService({
    required AppDatabase database,
    required WorkspaceRepository workspaceRepository,
    required AccountRepository accountRepository,
    required CategoryRepository categoryRepository,
    required CustomerRepository customerRepository,
    required SupplierRepository supplierRepository,
    required InventoryRepository inventoryRepository,
    required FinancialActionExecutor actionExecutor,
    required FinancialQueryService queryService,
    AiProviderService? provider,
    FinancialActionParser? parser,
    FinancialActionValidator? validator,
    ConversationContextService? contextService,
  })  : _db = database,
        _wsRepo = workspaceRepository,
        _acctRepo = accountRepository,
        _catRepo = categoryRepository,
        _custRepo = customerRepository,
        _supRepo = supplierRepository,
        _invRepo = inventoryRepository,
        _executor = actionExecutor,
        _queryService = queryService,
        _provider = provider ?? LocalHybridAiProvider(),
        _parser = parser ?? FinancialActionParser(),
        _validator = validator ?? FinancialActionValidator(),
        _contextService = contextService ?? ConversationContextService();

  final AppDatabase _db;
  final WorkspaceRepository _wsRepo;
  final AccountRepository _acctRepo;
  final CategoryRepository _catRepo;
  final CustomerRepository _custRepo;
  final SupplierRepository _supRepo;
  final InventoryRepository _invRepo;
  final FinancialActionExecutor _executor;
  final FinancialQueryService _queryService;
  final AiProviderService _provider;
  final FinancialActionParser _parser;
  final FinancialActionValidator _validator;
  final ConversationContextService _contextService;

  String get providerName => _provider.providerName;

  Future<String> startOrEnsureSession({
    required String workspaceId,
    String languageCode = 'ne',
  }) async {
    final sessionId = IdGenerator.nextUuid();
    final now = DateTime.now().toUtc();
    await _db.into(_db.voiceSessions).insert(
          VoiceSessionsCompanion.insert(
            id: sessionId,
            workspaceId: workspaceId,
            languageCode: Value(languageCode),
            startedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return sessionId;
  }

  Future<AiWorkspaceContextSnapshot> loadSnapshot({
    String? selectedBusinessWorkspaceId,
  }) async {
    final allWs = await _wsRepo.listWorkspaces();
    final personalWs = allWs.firstWhere(
      (w) => w.workspaceType == WorkspaceType.personal,
      orElse: () => allWs.first,
    );
    final businesses = allWs
        .where((w) => w.workspaceType == WorkspaceType.business)
        .toList();
    final selectedBiz = selectedBusinessWorkspaceId != null
        ? businesses
            .where((b) => b.id == selectedBusinessWorkspaceId)
            .firstOrNull
        : (businesses.isNotEmpty ? businesses.first : null);

    final personalAccounts = await _acctRepo.listAccounts(personalWs.id);
    final personalCategories = await _catRepo.listCategories(personalWs.id);

    final bizAccts = <String, List<AccountEntity>>{};
    final bizCats = <String, List<CategoryEntity>>{};
    final bizCusts = <String, List<CustomerModel>>{};
    final bizSups = <String, List<SupplierModel>>{};
    final bizProds = <String, List<ProductModel>>{};

    for (final b in businesses) {
      final accts = await _acctRepo.listAccounts(b.id);
      bizAccts[b.id] = accts.where((a) => !a.isSystemAccount).toList();
      bizCats[b.id] = await _catRepo.listCategories(b.id);
      bizCusts[b.id] = await _custRepo.listCustomers(b.id);
      bizSups[b.id] = await _supRepo.listSuppliers(b.id);
      bizProds[b.id] = await _invRepo.listProducts(b.id);
    }

    return AiWorkspaceContextSnapshot(
      activePersonalWorkspace: personalWs,
      businessWorkspaces: businesses,
      selectedBusinessWorkspace: selectedBiz,
      personalAccounts: personalAccounts,
      personalCategories: personalCategories,
      businessAccountsByWs: bizAccts,
      businessCategoriesByWs: bizCats,
      customersByWs: bizCusts,
      suppliersByWs: bizSups,
      productsByWs: bizProds,
    );
  }

  Future<AiConversationMessage> processUserMessage({
    required String sessionId,
    required String userInput,
    required AiLanguageMode languageMode,
    AiActionDraft? pendingDraft,
    String? selectedBusinessWorkspaceId,
  }) async {
    final trimmed = userInput.trim();
    if (trimmed.isEmpty) {
      return AiConversationMessage(
        id: IdGenerator.nextUuid(),
        isUser: false,
        text: 'Please speak or type a command.',
        timestamp: DateTime.now(),
      );
    }

    final snapshot = await loadSnapshot(
      selectedBusinessWorkspaceId: selectedBusinessWorkspaceId,
    );
    final now = DateTime.now().toUtc();
    final requestId = IdGenerator.nextUuid();

    // Check if this message continues or modifies the active unconfirmed draft.
    final mergedEntities = _contextService.tryMergeWithPendingDraft(
      rawInput: trimmed,
      pendingDraft: pendingDraft,
      snapshot: snapshot,
    );

    final entities = mergedEntities ??
        await _provider.parseUtterance(
          text: trimmed,
          snapshot: snapshot,
        );

    final wsForRequest =
        entities.workspaceId ?? snapshot.activePersonalWorkspace.id;

    await _db.into(_db.aiRequests).insert(
          AiRequestsCompanion.insert(
            id: requestId,
            workspaceId: wsForRequest,
            sessionId: sessionId,
            transcriptText: trimmed,
            intentType: entities.intent.value,
            createdAt: now,
            updatedAt: now,
          ),
        );

    final ne = languageMode == AiLanguageMode.nepali ||
        (languageMode == AiLanguageMode.mixed && entities.isNepaliPreferred);

    // Handle write intents & draft preview generation (never directly posting!)
    if (entities.intent.isWriteAction) {
      if (mergedEntities != null && pendingDraft != null) {
        // Supersede previous unconfirmed draft id cleanly before issuing updated draft
        await (_db.update(_db.aiActionDrafts)
              ..where((t) => t.id.equals(pendingDraft.id)))
            .write(
          AiActionDraftsCompanion(
            confirmationStatus: Value(AiDraftStatus.superseded.value),
            updatedAt: Value(now),
          ),
        );
      }

      final draftId = IdGenerator.nextUuid();
      var draft = _parser.buildDraft(
        draftId: draftId,
        requestId: requestId,
        entities: entities,
        snapshot: snapshot,
      );

      final validationErr = _validator.validateDraft(draft, snapshot);
      if (validationErr != null &&
          entities.missingFields.isEmpty &&
          entities.ambiguityType == null) {
        draft = draft.copyWith(validationError: validationErr);
      }

      await _db.into(_db.aiActionDrafts).insert(
            AiActionDraftsCompanion.insert(
              id: draftId,
              workspaceId: draft.workspaceId,
              requestId: requestId,
              actionType: entities.intent.value,
              structuredPayloadJson: jsonEncode({
                'intent': entities.intent.value,
                'amount_paisa': entities.amountPaisa,
                'workspace_id': draft.workspaceId,
                'account_id': entities.accountId,
                'category_id': entities.categoryId,
                'customer_id': entities.customerId,
                'supplier_id': entities.supplierId,
                'date': entities.date.toIso8601String(),
                'idempotency_key': draft.idempotencyKey,
              }),
              confirmationStatus: Value(AiDraftStatus.pendingConfirmation.value),
              createdAt: now,
              updatedAt: now,
            ),
          );

      final reply = _buildDraftPromptMessage(draft, isNepali: ne);
      await (_db.update(_db.aiRequests)..where((t) => t.id.equals(requestId)))
          .write(AiRequestsCompanion(responseSummary: Value(reply)));

      return AiConversationMessage(
        id: IdGenerator.nextUuid(),
        isUser: false,
        text: reply,
        timestamp: DateTime.now(),
        isNepali: ne,
        draft: draft,
      );
    }

    // Handle Ambiguity on a Query (e.g. multiple customers named Ram or multiple businesses)
    if (entities.ambiguityType != null &&
        entities.ambiguityOptions.isNotEmpty) {
      final draft = _parser.buildDraft(
        draftId: IdGenerator.nextUuid(),
        requestId: requestId,
        entities: entities,
        snapshot: snapshot,
      );
      final clarifyText = _buildAmbiguityMessage(entities, isNepali: ne);
      return AiConversationMessage(
        id: IdGenerator.nextUuid(),
        isUser: false,
        text: clarifyText,
        timestamp: DateTime.now(),
        isNepali: ne,
        draft: draft,
      );
    }

    // Read-only Financial Question Answering from actual SQLite records
    final qRes = await _queryService.answerQuery(
      entities: entities,
      personalWorkspaceId: snapshot.activePersonalWorkspace.id,
    );

    await (_db.update(_db.aiRequests)..where((t) => t.id.equals(requestId)))
        .write(AiRequestsCompanion(responseSummary: Value(qRes.replyText)));

    return AiConversationMessage(
      id: IdGenerator.nextUuid(),
      isUser: false,
      text: qRes.replyText,
      timestamp: DateTime.now(),
      isNepali: qRes.isNepali,
      queryHighlight: qRes.highlight,
    );
  }

  /// Resolves an ambiguous Customer, Supplier, Business Workspace, or BS Date
  /// selected by the user from clarification chips.
  Future<AiConversationMessage> resolveDraftSelection({
    required AiActionDraft draft,
    required AiAmbiguityOption selectedOption,
    required AiLanguageMode languageMode,
  }) async {
    final snapshot = await loadSnapshot(
      selectedBusinessWorkspaceId:
          draft.entities.ambiguityType == AiAmbiguityType.businessWorkspace
              ? selectedOption.id
              : draft.workspaceId,
    );
    final ne = languageMode == AiLanguageMode.nepali ||
        (languageMode == AiLanguageMode.mixed &&
            draft.entities.isNepaliPreferred);

    var e = draft.entities;
    switch (e.ambiguityType) {
      case AiAmbiguityType.customer:
        final cust = (snapshot.customersByWs[draft.workspaceId] ?? const [])
            .where((c) => c.id == selectedOption.id)
            .firstOrNull;
        e = e.copyWith(
          customerId: selectedOption.id,
          customerName: cust?.name ?? selectedOption.label,
          missingFields: e.missingFields.where((f) => f != 'customer').toList(),
          clearAmbiguity: true,
        );
      case AiAmbiguityType.supplier:
        final sup = (snapshot.suppliersByWs[draft.workspaceId] ?? const [])
            .where((s) => s.id == selectedOption.id)
            .firstOrNull;
        e = e.copyWith(
          supplierId: selectedOption.id,
          supplierName: sup?.name ?? selectedOption.label,
          missingFields: e.missingFields.where((f) => f != 'supplier').toList(),
          clearAmbiguity: true,
        );
      case AiAmbiguityType.businessWorkspace:
        final wsAccts = snapshot.businessAccountsByWs[selectedOption.id] ?? const [];
        final defaultCash = wsAccts
            .where((a) => a.accountKind == 'cash' || a.code == '1101')
            .firstOrNull ??
            wsAccts.firstOrNull;
        e = e.copyWith(
          workspaceId: selectedOption.id,
          workspaceName: selectedOption.label,
          accountId: defaultCash?.id,
          accountName: defaultCash?.name,
          clearAmbiguity: true,
        );
      case AiAmbiguityType.dateConfirmation:
        e = e.copyWith(isDateUncertain: false, clearAmbiguity: true);
      default:
        e = e.copyWith(clearAmbiguity: true);
    }

    if (!e.intent.isWriteAction) {
      final qRes = await _queryService.answerQuery(
        entities: e,
        personalWorkspaceId: snapshot.activePersonalWorkspace.id,
      );
      return AiConversationMessage(
        id: IdGenerator.nextUuid(),
        isUser: false,
        text: qRes.replyText,
        timestamp: DateTime.now(),
        isNepali: qRes.isNepali,
        queryHighlight: qRes.highlight,
      );
    }

    var updatedDraft = _parser.buildDraft(
      draftId: draft.id,
      requestId: draft.requestId,
      entities: e,
      snapshot: snapshot,
      idempotencyKey: draft.idempotencyKey,
    );
    final err = _validator.validateDraft(updatedDraft, snapshot);
    if (err != null && e.missingFields.isEmpty) {
      updatedDraft = updatedDraft.copyWith(validationError: err);
    }

    return AiConversationMessage(
      id: IdGenerator.nextUuid(),
      isUser: false,
      text: _buildDraftPromptMessage(updatedDraft, isNepali: ne),
      timestamp: DateTime.now(),
      isNepali: ne,
      draft: updatedDraft,
    );
  }

  Future<AiActionDraft> rebuildUpdatedDraft({
    required AiActionDraft draft,
    required AiExtractedEntities updatedEntities,
  }) async {
    final snapshot = await loadSnapshot(
      selectedBusinessWorkspaceId:
          updatedEntities.workspaceId ?? draft.workspaceId,
    );
    var rebuilt = _parser.buildDraft(
      draftId: draft.id,
      requestId: draft.requestId,
      entities: updatedEntities.copyWith(clearAmbiguity: true),
      snapshot: snapshot,
      idempotencyKey: draft.idempotencyKey,
    );
    final err = _validator.validateDraft(rebuilt, snapshot);
    if (err != null && updatedEntities.missingFields.isEmpty) {
      rebuilt = rebuilt.copyWith(validationError: err);
    }
    return rebuilt;
  }

  Future<String> confirmAndExecuteDraft(
    AiActionDraft draft, {
    bool highImpactAcknowledged = false,
  }) async {
    final snapshot = await loadSnapshot(
      selectedBusinessWorkspaceId: draft.workspaceId,
    );
    final err = _validator.validateDraft(draft, snapshot);
    if (err != null) {
      throw FormatException(err);
    }
    return _executor.executeConfirmedDraft(
      draft: draft,
      highImpactAcknowledged: highImpactAcknowledged,
    );
  }

  Future<void> cancelDraft(AiActionDraft draft) async {
    final now = DateTime.now().toUtc();
    await (_db.update(_db.aiActionDrafts)
          ..where((t) => t.id.equals(draft.id)))
        .write(
      AiActionDraftsCompanion(
        confirmationStatus: Value(AiDraftStatus.cancelled.value),
        updatedAt: Value(now),
      ),
    );
    await _db.into(_db.auditLogs).insert(
          AuditLogsCompanion.insert(
            id: IdGenerator.nextUuid(),
            workspaceId: draft.workspaceId,
            entityType: 'ai_action_draft',
            entityId: draft.id,
            action: 'cancel',
            newSummary: jsonEncode({'intent': draft.entities.intent.value}),
            createdAt: now,
          ),
        );
  }

  String _buildAmbiguityMessage(
    AiExtractedEntities e, {
    required bool isNepali,
  }) {
    switch (e.ambiguityType) {
      case AiAmbiguityType.customer:
        return isNepali
            ? 'यस नाममा धेरै ग्राहक भेटिए। कृपया सही ग्राहक छान्नुहोस्:'
            : 'Multiple customers match that name. Please choose the right customer:';
      case AiAmbiguityType.supplier:
        return isNepali
            ? 'यस नाममा धेरै सप्लायर भेटिए। कृपया छान्नुहोस्:'
            : 'Multiple suppliers match that name. Please select one:';
      case AiAmbiguityType.businessWorkspace:
        return isNepali
            ? 'तपाईंसँग धेरै व्यवसाय छन्। कुन पसल/व्यवसायको लागि हो छान्नुहोस्:'
            : 'You have multiple business workspaces. Which business do you mean?';
      case AiAmbiguityType.dateConfirmation:
        return isNepali
            ? 'नेपाली मिति वर्ष बिना उल्लेख छ (${e.bsDateLabel ?? ""})। कृपया मिति ठीक छ कि जाँच गर्नुहोस्:'
            : 'Year was omitted for this Bikram Sambat date (${e.bsDateLabel ?? ""}). Please verify the date below:';
      default:
        return isNepali
            ? 'कृपया तलको विवरण छान्नुहोस्:'
            : 'Please clarify the selection below:';
    }
  }

  String _buildDraftPromptMessage(
    AiActionDraft draft, {
    required bool isNepali,
  }) {
    final e = draft.entities;
    if (e.ambiguityType != null) {
      return _buildAmbiguityMessage(e, isNepali: isNepali);
    }
    if (e.missingFields.contains('amount')) {
      return isNepali
          ? 'कृपया रकम (NPR) कति हो खुलाउनुहोस्।'
          : 'Please specify the amount in NPR.';
    }
    if (e.missingFields.contains('category')) {
      return isNepali
          ? 'कुन शीर्षकमा खर्च भयो?'
          : 'Which category is this expense for?';
    }
    if (e.missingFields.contains('account')) {
      return isNepali
          ? 'कुन खाताबाट?'
          : 'Which account should I use (e.g. Cash or Bank)?';
    }
    if (e.missingFields.contains('customer')) {
      return isNepali
          ? 'कुन ग्राहकको नाममा राख्ने हो?'
          : 'Which customer is this for?';
    }

    final amtStr = e.amountPaisa != null
        ? NprFormatter.format(e.amountPaisa!, symbol: 'NPR')
        : 'NPR 0';

    if (isNepali) {
      switch (e.intent) {
        case AiIntentType.addPersonalExpense:
          return 'तपाईंको व्यक्तिगत खातामा $amtStr को ${e.categoryName ?? "खर्च"} रेकर्ड गर्न तयार छु। कृपया तल जाँच गरी Confirm गर्नुहोस्।';
        case AiIntentType.addPersonalIncome:
          return '$amtStr आम्दानी (${e.categoryName ?? "Income"}) रेकर्ड गर्न तयार छु। कृपया Confirm गर्नुहोस्।';
        case AiIntentType.personalTransfer:
          return '${e.accountName ?? ""} बाट ${e.destinationAccountName ?? ""} मा $amtStr ट्रान्सफर गर्न तयार छु। कृपया Confirm गर्नुहोस्।';
        case AiIntentType.createSalesInvoice:
          return '${e.workspaceName ?? "व्यवसाय"} मा $amtStr को बिक्री बिल तयार छ। कृपया Confirm गर्नुहोस्।';
        case AiIntentType.recordCustomerPayment:
          return '${e.customerName ?? "ग्राहक"} बाट $amtStr प्राप्त भएको रेकर्ड गर्न तयार छु। कृपया Confirm गर्नुहोस्।';
        case AiIntentType.recordPurchase:
          return '${e.workspaceName ?? "व्यवसाय"} मा $amtStr को खरिद रेकर्ड गर्न तयार छु। कृपया Confirm गर्नुहोस्।';
        case AiIntentType.recordBusinessExpense:
          return '${e.workspaceName ?? "व्यवसाय"} मा $amtStr व्यवसाय खर्च रेकर्ड गर्न तयार छु। कृपया Confirm गर्नुहोस्।';
        default:
          return 'कृपया तलको विवरण जाँच गरी Confirm गर्नुहोस्।';
      }
    }

    return 'Ready to ${e.intent.label.toLowerCase()} ($amtStr). Review the details below and tap Confirm to save.';
  }
}
