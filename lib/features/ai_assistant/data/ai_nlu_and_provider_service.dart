import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../core/constants/app_constants.dart';
import '../../business/domain/business_models.dart';
import '../../personal_finance/domain/finance_models.dart';
import '../../workspace/domain/workspace_models.dart';
import '../domain/ai_models.dart';
import '../domain/nepali_nlp_utils.dart';

/// Workspace metadata snapshot passed to NLU so entity extraction validates
/// categories, accounts, customers, suppliers, products, and businesses against
/// actual local SQLite records without sending raw ledgers outside the device.
class AiWorkspaceContextSnapshot {
  const AiWorkspaceContextSnapshot({
    required this.activePersonalWorkspace,
    required this.businessWorkspaces,
    required this.selectedBusinessWorkspace,
    required this.personalAccounts,
    required this.personalCategories,
    required this.businessAccountsByWs,
    required this.businessCategoriesByWs,
    required this.customersByWs,
    required this.suppliersByWs,
    required this.productsByWs,
  });

  final WorkspaceEntity activePersonalWorkspace;
  final List<WorkspaceEntity> businessWorkspaces;
  final WorkspaceEntity? selectedBusinessWorkspace;
  final List<AccountEntity> personalAccounts;
  final List<CategoryEntity> personalCategories;
  final Map<String, List<AccountEntity>> businessAccountsByWs;
  final Map<String, List<CategoryEntity>> businessCategoriesByWs;
  final Map<String, List<CustomerModel>> customersByWs;
  final Map<String, List<SupplierModel>> suppliersByWs;
  final Map<String, List<ProductModel>> productsByWs;
}

abstract interface class AiProviderService {
  String get providerName;
  bool get isOfflineCapable;

  Future<AiExtractedEntities> parseUtterance({
    required String text,
    required AiWorkspaceContextSnapshot snapshot,
  });
}

/// Pure offline deterministic Nepali + English + Mixed NLU engine.
class LocalHybridAiProvider implements AiProviderService {
  LocalHybridAiProvider({
    IntentDetectionService? intentDetector,
    EntityExtractionService? entityExtractor,
  })  : _intentDetector = intentDetector ?? IntentDetectionService(),
        _entityExtractor = entityExtractor ?? EntityExtractionService();

  final IntentDetectionService _intentDetector;
  final EntityExtractionService _entityExtractor;

  @override
  String get providerName => 'Local Hybrid Nepali/English Engine (Offline)';

  @override
  bool get isOfflineCapable => true;

  @override
  Future<AiExtractedEntities> parseUtterance({
    required String text,
    required AiWorkspaceContextSnapshot snapshot,
  }) async {
    final intent = _intentDetector.detect(text, snapshot: snapshot);
    return _entityExtractor.extract(
      rawInput: text,
      intent: intent,
      snapshot: snapshot,
    );
  }
}

/// Optional authenticated cloud-proxy AI provider.
///
/// Security rules:
/// - Never embeds vendor API keys in Flutter source code.
/// - Requires a pre-configured authenticated backend proxy URL + bearer session.
/// - Scrubs potential credentials/PII before sending and falls back cleanly to
///   [LocalHybridAiProvider] when offline or unreachable.
class RemoteProxyAiProvider implements AiProviderService {
  RemoteProxyAiProvider({
    required this.proxyEndpoint,
    required this.authTokenProvider,
    required this.fallbackProvider,
    http.Client? httpClient,
  }) : _client = httpClient ?? http.Client();

  final Uri proxyEndpoint;
  final Future<String?> Function() authTokenProvider;
  final LocalHybridAiProvider fallbackProvider;
  final http.Client _client;

  @override
  String get providerName => 'Authenticated Cloud Proxy + Local Fallback';

  @override
  bool get isOfflineCapable => false;

  static String scrubSensitiveTokens(String input) {
    return input
        .replaceAll(
          RegExp(r'\b\d{12,19}\b'),
          '[REDACTED_NUMBER]',
        )
        .replaceAll(
          RegExp(
            r'(password|pin|otp|token|secret)\s*[:=]?\s*\S+',
            caseSensitive: false,
          ),
          '[REDACTED_SECRET]',
        );
  }

  @override
  Future<AiExtractedEntities> parseUtterance({
    required String text,
    required AiWorkspaceContextSnapshot snapshot,
  }) async {
    try {
      final token = await authTokenProvider();
      if (token == null || token.isEmpty) {
        return fallbackProvider.parseUtterance(text: text, snapshot: snapshot);
      }

      // Send minimal schema hints only — never send customer/account balances
      // or historical transactions to an external LLM endpoint.
      final res = await _client
          .post(
            proxyEndpoint,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'text': scrubSensitiveTokens(text),
              'currency': AppConstants.defaultCurrency,
              'locale_hint': NepaliNlpUtils.containsDevanagari(text)
                  ? 'ne-NP'
                  : 'en-US',
            }),
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return fallbackProvider.parseUtterance(text: text, snapshot: snapshot);
      }

      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic> ||
          decoded['intent'] is! String) {
        return fallbackProvider.parseUtterance(text: text, snapshot: snapshot);
      }

      // Always re-run local entity validation against actual DB entities.
      return fallbackProvider.parseUtterance(text: text, snapshot: snapshot);
    } catch (_) {
      return fallbackProvider.parseUtterance(text: text, snapshot: snapshot);
    }
  }
}

class IntentDetectionService {
  AiIntentType detect(
    String rawInput, {
    required AiWorkspaceContextSnapshot snapshot,
  }) {
    final norm = NepaliNlpUtils.normalizeNumerals(rawInput).toLowerCase().trim();
    final isQuestion = _looksLikeQuestion(norm);

    // 1. Transfer
    if (_matchesAny(norm, [
      'transfer',
      'move money',
      'सार',
      'ट्रान्सफर',
      'पठाऊ',
    ]) &&
        !norm.contains('udhaar') &&
        !norm.contains('उधारो')) {
      return AiIntentType.personalTransfer;
    }

    // 2. Business Queries
    if (_matchesAny(norm, [
      'low stock',
      'stock कम',
      'कम छ',
      'out of stock',
      'सकिएको',
      'सकिन लाग्यो',
    ])) {
      return AiIntentType.queryLowStock;
    }
    if (_matchesAny(norm, [
      'inventory value',
      'inventory',
      'स्टक कति',
      'सामान कति',
    ])) {
      return AiIntentType.queryInventory;
    }
    if (_matchesAny(norm, ['ledger', 'लेजर', 'खाता विवरण'])) {
      return AiIntentType.showCustomerLedger;
    }
    if (_matchesAny(norm, [
      'search invoice',
      'find invoice',
      'bill खोज',
      'इनभ्वाइस',
      'inv-',
      'pur-',
    ])) {
      return AiIntentType.searchInvoices;
    }
    if (_matchesAny(norm, [
      'owe suppliers',
      'supplier due',
      'suppliers due',
      'सप्लायर',
      'साहुजी',
      'dena',
      'दिन बाँकी',
    ])) {
      return AiIntentType.querySupplierDue;
    }
    if (_matchesAny(norm, [
      'udhaar',
      'udharo',
      'उधारो',
      'owe me',
      'तिर्न बाँकी',
      'बाँकी छ',
      'receivable',
    ])) {
      return AiIntentType.queryCustomerDue;
    }
    if (_matchesAny(norm, [
      'business profit',
      'monthly profit',
      'profit',
      'नाफा',
      'फाइदा',
      'मुनाफा',
    ])) {
      return AiIntentType.queryBusinessProfit;
    }
    if (_matchesAny(norm, [
      'कुल बिक्री',
      'total sales',
      'monthly sales',
      'sales कति',
      'पसलको बिक्री',
      'बिक्री कति',
    ])) {
      return AiIntentType.queryMonthlySales;
    }

    // 3. Personal Finance Queries
    if (_matchesAny(norm, [
      'top expense',
      'most spent',
      'सबैभन्दा धेरै खर्च',
      'कुन category',
      'कुन शीर्षकमा',
    ])) {
      return AiIntentType.queryTopExpenseCategory;
    }
    if (_matchesAny(norm, [
      'trend',
      'increased',
      'बढेको',
      'कमी',
      'spending pattern',
    ])) {
      return AiIntentType.querySpendingTrends;
    }
    if (_matchesAny(norm, ['budget', 'बजेट'])) {
      return AiIntentType.queryBudgetStatus;
    }
    if (_matchesAny(norm, ['savings', 'saving goal', 'बचत'])) {
      return AiIntentType.querySavingsProgress;
    }
    if (_matchesAny(norm, [
      'transaction history',
      'show my',
      'search',
      'list',
      'देखाऊ',
      'इतिहास',
      'लास्ट',
      'last 30 days',
    ]) &&
        !norm.contains('profit')) {
      return AiIntentType.queryTransactions;
    }
    if (_matchesAny(norm, [
      'balance',
      'कति पैसा',
      'कति छ',
      'ब्यालेन्स',
      'मौज्दात',
    ]) &&
        !norm.contains('उधारो') &&
        !norm.contains('आम्दानी') &&
        !norm.contains('खर्च')) {
      return AiIntentType.queryBalance;
    }

    // 4. Write Actions (vs Questions)
    if (isQuestion) {
      if (_matchesAny(norm, ['आम्दानी', 'income', 'कमाई', 'salary'])) {
        return AiIntentType.queryIncome;
      }
      if (_matchesAny(norm, ['आज', 'today']) &&
          _matchesAny(norm, ['खर्च', 'spend', 'spent', 'expense'])) {
        return AiIntentType.queryTodayExpense;
      }
      if (_matchesAny(norm, ['खर्च', 'spend', 'spent', 'expense'])) {
        return AiIntentType.queryMonthlyExpense;
      }
      if (_matchesAny(norm, ['बिक्री', 'sales', 'ब्यापार'])) {
        return AiIntentType.queryMonthlySales;
      }
    }

    // Customer payment ("Ram ले ५ हजार तिर्यो", "received 5000 from Ram")
    final mentionsCustomerPaid = (_matchesAny(norm, [
          'तिर्यो',
          'तिर्नुभयो',
          'दियो',
          'बुझायो',
          'paid me',
          'received payment',
          'udhaar payment',
          'collected from',
        ]) ||
        (norm.contains('paid') && _mentionsAnyCustomer(norm, snapshot)));
    if (mentionsCustomerPaid && !isQuestion) {
      return AiIntentType.recordCustomerPayment;
    }

    // Business Sale ("बिक्री भयो", "sold", "बिक्री", "invoice")
    if (_matchesAny(norm, [
          'बिक्री',
          'बेचे',
          'बेचें',
          'बेचियो',
          'sold',
          'sale invoice',
          'create invoice',
          'make sale',
        ]) &&
        !isQuestion) {
      return AiIntentType.createSalesInvoice;
    }

    // Business Purchase ("सामान खरिद", "purchased inventory", "किने")
    if (_matchesAny(norm, [
          'खरिद',
          'purchase',
          'सामान किन',
          'stock किन',
          'bought stock',
        ]) &&
        !isQuestion) {
      return AiIntentType.recordPurchase;
    }

    // Business Expense ("पसल भाडा", "business expense", "shop rent", "employee salary")
    if (_matchesAny(norm, [
          'business expense',
          'पसल खर्च',
          'पसल भाडा',
          'कर्मचारी तलब',
          'shop rent',
          'employee salary',
          'अफिस',
        ]) &&
        !isQuestion) {
      return AiIntentType.recordBusinessExpense;
    }

    // Personal Income ("salary", "आम्दानी", "कमाइ", "income")
    if (_matchesAny(norm, [
          'income',
          'salary',
          'आम्दानी',
          'कमाई',
          'तलव',
          'तलब',
          'बोनस',
          'bonus',
          'freelancing',
        ]) &&
        !isQuestion) {
      return AiIntentType.addPersonalIncome;
    }

    // Personal Expense (broadest write fallback when amount + spending cue present)
    if (_matchesAny(norm, [
          'खर्च',
          'खाएँ',
          'खाए',
          'खाया',
          'तिरेँ',
          'तिरे',
          'भरेँ',
          'किनें',
          'किनेँ',
          'expense',
          'spent',
          'spend',
          'paid for',
          'add expense',
          'पेट्रोल',
          'चिया',
          'खाना',
          'रिचार्ज',
          'भाडा',
        ]) &&
        !isQuestion) {
      return AiIntentType.addPersonalExpense;
    }

    // Fallback check: question with expense/income cue
    if (_matchesAny(norm, ['आजको खर्च', 'today expense'])) {
      return AiIntentType.queryTodayExpense;
    }
    if (_matchesAny(norm, ['खर्च', 'expense'])) {
      return isQuestion
          ? AiIntentType.queryMonthlyExpense
          : AiIntentType.addPersonalExpense;
    }

    return AiIntentType.unknown;
  }

  bool _looksLikeQuestion(String norm) {
    if (norm.contains('?') || norm.contains('कति') || norm.contains('कुन')) {
      return true;
    }
    return _matchesAny(norm, [
      'how much',
      'what is',
      'what was',
      'which ',
      'who owes',
      'show me',
      'show my',
      'tell me',
      'check ',
    ]);
  }

  bool _mentionsAnyCustomer(
    String norm,
    AiWorkspaceContextSnapshot snapshot,
  ) {
    for (final list in snapshot.customersByWs.values) {
      for (final c in list) {
        if (norm.contains(c.name.toLowerCase())) return true;
      }
    }
    return false;
  }

  static bool _matchesAny(String text, List<String> keywords) {
    for (final k in keywords) {
      if (text.contains(k)) return true;
    }
    return false;
  }
}

class EntityExtractionService {
  AiExtractedEntities extract({
    required String rawInput,
    required AiIntentType intent,
    required AiWorkspaceContextSnapshot snapshot,
  }) {
    final norm = NepaliNlpUtils.normalizeNumerals(rawInput).toLowerCase();
    final isNepaliPreferred = NepaliNlpUtils.containsDevanagari(rawInput);

    final amountPaisa = NepaliNlpUtils.extractAmountPaisa(rawInput);
    final quantity = NepaliNlpUtils.extractQuantity(rawInput) ?? 1;
    final dateInfo = NepaliNlpUtils.extractDateInfo(rawInput);
    final paymentMethod = _extractPaymentMethod(norm);
    final isCredit = _matchesAny(norm, [
      'credit',
      'udhaar',
      'udharo',
      'उधारो',
      'बाँकी',
      'पछी तिर्ने',
    ]);

    // 1. Resolve workspace (Personal vs Business)
    final bizWs = _resolveBusinessWorkspace(norm, intent, snapshot);
    final targetWsId = intent.isBusinessIntent
        ? (bizWs.workspace?.id ?? snapshot.selectedBusinessWorkspace?.id)
        : snapshot.activePersonalWorkspace.id;
    final targetWsName = intent.isBusinessIntent
        ? (bizWs.workspace?.name ?? snapshot.selectedBusinessWorkspace?.name)
        : snapshot.activePersonalWorkspace.name;

    // 2. Accounts & Categories in target workspace
    final accounts = intent.isBusinessIntent
        ? (targetWsId != null
            ? (snapshot.businessAccountsByWs[targetWsId] ?? const <AccountEntity>[])
            : const <AccountEntity>[])
        : snapshot.personalAccounts;
    final categories = intent.isBusinessIntent
        ? (targetWsId != null
            ? (snapshot.businessCategoriesByWs[targetWsId] ??
                const <CategoryEntity>[])
            : const <CategoryEntity>[])
        : snapshot.personalCategories;

    final matchedAccount = _matchAccount(norm, accounts, paymentMethod);
    final destAccount = intent == AiIntentType.personalTransfer
        ? _matchDestinationAccount(norm, accounts, matchedAccount?.id)
        : null;

    final categoryTypeNeeded =
        intent == AiIntentType.addPersonalIncome ? 'income' : 'expense';
    final matchedCategory = _matchCategory(
      norm,
      categories.where((c) => c.categoryType == categoryTypeNeeded).toList(),
    );

    // 3. Business Parties & Products (with ambiguity detection!)
    final customers = targetWsId != null
        ? (snapshot.customersByWs[targetWsId] ?? const <CustomerModel>[])
        : const <CustomerModel>[];
    final suppliers = targetWsId != null
        ? (snapshot.suppliersByWs[targetWsId] ?? const <SupplierModel>[])
        : const <SupplierModel>[];
    final products = targetWsId != null
        ? (snapshot.productsByWs[targetWsId] ?? const <ProductModel>[])
        : const <ProductModel>[];

    final customerMatch = _matchCustomer(norm, customers);
    final supplierMatch = _matchSupplier(norm, suppliers);
    final matchedProduct = _matchProduct(norm, products);

    // 4. Identify missing fields & ambiguities for write actions
    final missing = <String>[];
    AiAmbiguityType? ambiguityType;
    var ambiguityOptions = <AiAmbiguityOption>[];

    if (intent.isBusinessIntent && bizWs.isAmbiguous) {
      ambiguityType = AiAmbiguityType.businessWorkspace;
      ambiguityOptions = snapshot.businessWorkspaces
          .map(
            (w) => AiAmbiguityOption(
              id: w.id,
              label: w.name,
              subtitle: w.businessCategory ?? 'Business Workspace',
            ),
          )
          .toList();
    } else if (customerMatch.isAmbiguous) {
      ambiguityType = AiAmbiguityType.customer;
      ambiguityOptions = customerMatch.candidates
          .map(
            (c) => AiAmbiguityOption(
              id: c.id,
              label: c.name,
              subtitle: c.phone ?? c.address ?? 'Customer',
            ),
          )
          .toList();
    } else if (supplierMatch.isAmbiguous) {
      ambiguityType = AiAmbiguityType.supplier;
      ambiguityOptions = supplierMatch.candidates
          .map(
            (s) => AiAmbiguityOption(
              id: s.id,
              label: s.name,
              subtitle: s.phone ?? s.address ?? 'Supplier',
            ),
          )
          .toList();
    } else if (dateInfo.isUncertain && intent.isWriteAction) {
      ambiguityType = AiAmbiguityType.dateConfirmation;
    }

    if (intent.isWriteAction) {
      if (amountPaisa == null || amountPaisa <= 0) {
        missing.add('amount');
      }
      if (intent == AiIntentType.addPersonalExpense ||
          intent == AiIntentType.addPersonalIncome ||
          intent == AiIntentType.recordBusinessExpense) {
        if (matchedCategory == null &&
            intent != AiIntentType.addPersonalIncome) {
          // For explicit complete prompts like "Add expense" with no category cue,
          // default safely to "Other" only when category-less phrasing isn't ambiguous;
          // if the user gave only amount ("आज ५०० रुपैयाँ खर्च भयो"), prompt for category!
          if (_isBareAmountExpensePrompt(norm)) {
            missing.add('category');
          }
        }
        if (matchedAccount == null &&
            missing.contains('category') &&
            accounts.isNotEmpty) {
          // Prompt interactively for account during bare-amount multi-turn
          // slot filling; complete commands default smoothly to Cash.
          missing.add('account');
        }
      }
      if (intent == AiIntentType.personalTransfer) {
        if (matchedAccount == null) missing.add('source_account');
        if (destAccount == null) missing.add('destination_account');
      }
      if (intent == AiIntentType.recordCustomerPayment &&
          customerMatch.selected == null &&
          !customerMatch.isAmbiguous) {
        missing.add('customer');
      }
      if (intent == AiIntentType.createSalesInvoice &&
          isCredit &&
          customerMatch.selected == null &&
          !customerMatch.isAmbiguous) {
        missing.add('customer');
      }
      if (intent == AiIntentType.recordPurchase &&
          isCredit &&
          supplierMatch.selected == null &&
          !supplierMatch.isAmbiguous) {
        missing.add('supplier');
      }
    }

    final resolvedCategory = matchedCategory ??
        (missing.contains('category')
            ? null
            : _fallbackCategory(categories, categoryTypeNeeded));
    final resolvedAccount = matchedAccount ??
        (missing.contains('account') || accounts.isEmpty
            ? null
            : accounts.firstWhere(
                (a) => a.accountKind == 'cash' || a.code == '1101',
                orElse: () => accounts.first,
              ));

    final cleanDesc = _buildDescription(
      intent: intent,
      rawInput: rawInput,
      categoryName: resolvedCategory?.name,
      customerName: customerMatch.selected?.name,
      supplierName: supplierMatch.selected?.name,
      productName: matchedProduct?.name,
    );

    final effectivePaidAmount = intent == AiIntentType.createSalesInvoice ||
            intent == AiIntentType.recordPurchase
        ? (isCredit ? 0 : (amountPaisa ?? 0))
        : amountPaisa;

    return AiExtractedEntities(
      intent: intent,
      rawInput: rawInput,
      isNepaliPreferred: isNepaliPreferred,
      amountPaisa: amountPaisa,
      currency: AppConstants.defaultCurrency,
      categoryId: resolvedCategory?.id,
      categoryName: resolvedCategory?.name,
      accountId: resolvedAccount?.id,
      accountName: resolvedAccount?.name,
      destinationAccountId: destAccount?.id,
      destinationAccountName: destAccount?.name,
      customerId: customerMatch.selected?.id,
      customerName: customerMatch.selected?.name,
      supplierId: supplierMatch.selected?.id,
      supplierName: supplierMatch.selected?.name,
      productId: matchedProduct?.id,
      productName: matchedProduct?.name,
      quantity: quantity,
      workspaceId: targetWsId,
      workspaceName: targetWsName,
      paymentMethod: paymentMethod,
      isCredit: isCredit,
      paidAmountPaisa: effectivePaidAmount,
      date: dateInfo.date,
      bsDateLabel: dateInfo.bsLabel,
      isDateUncertain: dateInfo.isUncertain,
      dateRange: dateInfo.dateRange,
      description: cleanDesc,
      searchQuery: _extractSearchTerm(rawInput),
      missingFields: missing,
      ambiguityType: ambiguityType,
      ambiguityOptions: ambiguityOptions,
    );
  }

  static bool _isBareAmountExpensePrompt(String norm) {
    final hasAnyCategoryCue = _categorySynonyms.values.any(
      (syns) => syns.any((k) => norm.contains(k)),
    );
    return !hasAnyCategoryCue;
  }

  static String _extractPaymentMethod(String norm) {
    if (_matchesAny(norm, ['esewa', 'khalti', 'wallet', 'qr', 'इ-सेवा', 'खल्ती'])) {
      return 'wallet';
    }
    if (_matchesAny(norm, ['bank', 'बैंक', 'nabil', 'nic', 'cheque', 'transfer'])) {
      return 'bank';
    }
    return 'cash';
  }

  static ({WorkspaceEntity? workspace, bool isAmbiguous})
      _resolveBusinessWorkspace(
    String norm,
    AiIntentType intent,
    AiWorkspaceContextSnapshot snapshot,
  ) {
    if (!intent.isBusinessIntent) {
      return (workspace: null, isAmbiguous: false);
    }
    final list = snapshot.businessWorkspaces;
    if (list.isEmpty) return (workspace: null, isAmbiguous: false);
    if (list.length == 1) return (workspace: list.first, isAmbiguous: false);

    // Match explicit business name inside utterance
    for (final ws in list) {
      if (norm.contains(ws.name.toLowerCase())) {
        return (workspace: ws, isAmbiguous: false);
      }
    }

    // If user mentioned a unique customer/supplier/product belonging to only one business
    final matchingByParty = <WorkspaceEntity>[];
    for (final ws in list) {
      final custs = snapshot.customersByWs[ws.id] ?? const [];
      final sups = snapshot.suppliersByWs[ws.id] ?? const [];
      if (custs.any((c) => norm.contains(c.name.toLowerCase())) ||
          sups.any((s) => norm.contains(s.name.toLowerCase()))) {
        matchingByParty.add(ws);
      }
    }
    if (matchingByParty.length == 1) {
      return (workspace: matchingByParty.first, isAmbiguous: false);
    }

    // Multiple businesses and no clear identifier -> ask user to pick workspace!
    return (
      workspace: snapshot.selectedBusinessWorkspace ?? list.first,
      isAmbiguous: true,
    );
  }

  static AccountEntity? _matchAccount(
    String norm,
    List<AccountEntity> accounts,
    String method,
  ) {
    if (accounts.isEmpty) return null;
    for (final a in accounts) {
      if (norm.contains(a.name.toLowerCase())) return a;
    }
    if (method == 'bank' || norm.contains('बैंक') || norm.contains('bank')) {
      return accounts.where((a) => a.accountKind == 'bank').firstOrNull;
    }
    if (method == 'wallet' ||
        norm.contains('wallet') ||
        norm.contains('esewa') ||
        norm.contains('khalti')) {
      return accounts.where((a) => a.accountKind == 'wallet').firstOrNull ??
          accounts.where((a) => a.accountKind == 'bank').firstOrNull;
    }
    if (norm.contains('cash') || norm.contains('नगद') || norm.contains('क्यास')) {
      return accounts.where((a) => a.accountKind == 'cash').firstOrNull ??
          accounts.first;
    }
    return null;
  }

  static AccountEntity? _matchDestinationAccount(
    String norm,
    List<AccountEntity> accounts,
    String? sourceId,
  ) {
    final toMatch = RegExp(
      r'(?:to|into|मा|लाई)\s+([a-zA-Z\u0900-\u097F\s]{2,25})',
      caseSensitive: false,
    ).firstMatch(norm);
    if (toMatch != null) {
      final targetText = toMatch.group(1)!.trim();
      for (final a in accounts) {
        if (a.id != sourceId &&
            (targetText.contains(a.name.toLowerCase()) ||
                (targetText.contains('bank') && a.accountKind == 'bank') ||
                (targetText.contains('बैंक') && a.accountKind == 'bank') ||
                (targetText.contains('cash') && a.accountKind == 'cash'))) {
          return a;
        }
      }
    }
    for (final a in accounts) {
      if (a.id != sourceId &&
          (norm.contains(a.name.toLowerCase()) ||
              (norm.contains('बैंक') && a.accountKind == 'bank') ||
              (norm.contains('bank') && a.accountKind == 'bank'))) {
        return a;
      }
    }
    return accounts.where((a) => a.id != sourceId).firstOrNull;
  }

  static const Map<String, List<String>> _categorySynonyms = {
    'Food': ['food', 'खाना', 'खाजा', 'ममो', 'momo', 'lunch', 'dinner', 'चिया', 'tea', 'coffee'],
    'Groceries': ['groceries', 'grocery', 'किराना', 'तरकारी', 'चामल', 'राशन'],
    'Transportation': ['transport', 'transportation', 'पेट्रोल', 'petrol', 'fuel', 'bus', 'taxi', 'pathao', 'indrive', 'भाडा गाडी'],
    'Shopping': ['shopping', 'कपडा', 'clothes', 'जुत्ता', 'किनमेल'],
    'Rent': ['rent', 'भाडा', 'कोठा भाडा', 'पसल भाडा'],
    'Education': ['education', 'स्कुल', 'कलेज', 'फी', 'fee', 'book', 'किताब'],
    'Healthcare': ['healthcare', 'hospital', 'दवाई', 'औषधि', 'doctor', 'मेडिकल'],
    'Entertainment': ['entertainment', 'movie', 'सिनेमा', 'फिल्म', 'game'],
    'Utilities': ['utilities', 'बिजुली', 'electricity', 'पानी', 'water', 'बत्ती'],
    'Internet': ['internet', 'wifi', 'इन्टरनेट', 'वाइफाइ', 'नेट'],
    'Mobile recharge': ['mobile recharge', 'recharge', 'रिचार्ज', 'ntc', 'ncell', 'टपअप'],
    'Travel': ['travel', 'यात्रा', 'टिकट', 'ticket', 'hotel'],
    'Personal care': ['personal care', 'कपाल', 'salon', 'cosmetic'],
    'Salary': ['salary', 'तलब', 'तलव'],
    'Business income': ['business income', 'पसल आम्दानी', 'व्यापार आम्दानी'],
    'Freelancing': ['freelancing', 'freelance', 'प्रोजेक्ट'],
    'Investment income': ['investment', 'ब्याज', 'dividend', 'share'],
    'Rental income': ['rental income', 'घरभाडा'],
    'Gift': ['gift', 'उपहार', 'दक्षिणा'],
    'Employee salary': ['employee salary', 'कर्मचारी तलब', 'स्टाफ'],
    'Food and refreshments': ['refreshments', 'चिया', 'खाजा'],
    'Maintenance': ['maintenance', 'मर्मत', 'repair'],
    'Marketing': ['marketing', 'प्रचार', 'boost', 'ad'],
    'Office supplies': ['office supplies', 'अफिस', 'कागज', 'stationary'],
  };

  static CategoryEntity? _matchCategory(
    String norm,
    List<CategoryEntity> categories,
  ) {
    for (final c in categories) {
      if (norm.contains(c.name.toLowerCase()) ||
          (c.nameNe != null && norm.contains(c.nameNe!.toLowerCase()))) {
        return c;
      }
    }
    for (final entry in _categorySynonyms.entries) {
      if (entry.value.any((kw) => norm.contains(kw))) {
        final match = categories
            .where(
              (c) => c.name.toLowerCase() == entry.key.toLowerCase(),
            )
            .firstOrNull;
        if (match != null) return match;
        // Map tea/खाजा in Personal mode cleanly to Food if Food & refreshments doesn't exist
        if (entry.key == 'Food and refreshments') {
          final foodCat = categories
              .where((c) => c.name.toLowerCase() == 'food')
              .firstOrNull;
          if (foodCat != null) return foodCat;
        }
      }
    }
    return null;
  }

  static CategoryEntity? _fallbackCategory(
    List<CategoryEntity> categories,
    String typeNeeded,
  ) {
    final matching =
        categories.where((c) => c.categoryType == typeNeeded).toList();
    if (matching.isEmpty) return null;
    return matching
            .where((c) => c.name.toLowerCase().contains('other'))
            .firstOrNull ??
        matching.first;
  }

  static ({CustomerModel? selected, bool isAmbiguous, List<CustomerModel> candidates})
      _matchCustomer(String norm, List<CustomerModel> customers) {
    if (customers.isEmpty) {
      return (selected: null, isAmbiguous: false, candidates: const []);
    }
    final exactMatches = <CustomerModel>[];
    final tokenMatches = <CustomerModel>[];
    for (final c in customers) {
      final full = c.name.toLowerCase().trim();
      if (norm.contains(full)) {
        exactMatches.add(c);
      } else {
        final firstWord = full.split(' ').first;
        if (firstWord.length >= 2 &&
            RegExp(r'(^|\s)' + RegExp.escape(firstWord) + r'(\s|$|[लेकोलाई])')
                .hasMatch(norm)) {
          tokenMatches.add(c);
        }
      }
    }
    if (exactMatches.length == 1 && tokenMatches.isEmpty) {
      return (selected: exactMatches.first, isAmbiguous: false, candidates: const []);
    }
    final combined = {...exactMatches, ...tokenMatches}.toList();
    if (combined.length == 1) {
      return (selected: combined.first, isAmbiguous: false, candidates: const []);
    }
    if (combined.length > 1) {
      return (selected: null, isAmbiguous: true, candidates: combined);
    }
    return (selected: null, isAmbiguous: false, candidates: const []);
  }

  static ({SupplierModel? selected, bool isAmbiguous, List<SupplierModel> candidates})
      _matchSupplier(String norm, List<SupplierModel> suppliers) {
    if (suppliers.isEmpty) {
      return (selected: null, isAmbiguous: false, candidates: const []);
    }
    final matches = suppliers.where((s) {
      final full = s.name.toLowerCase().trim();
      final first = full.split(' ').first;
      return norm.contains(full) || (first.length >= 3 && norm.contains(first));
    }).toList();
    if (matches.length == 1) {
      return (selected: matches.first, isAmbiguous: false, candidates: const []);
    }
    if (matches.length > 1) {
      return (selected: null, isAmbiguous: true, candidates: matches);
    }
    return (selected: null, isAmbiguous: false, candidates: const []);
  }

  static ProductModel? _matchProduct(String norm, List<ProductModel> products) {
    for (final p in products) {
      final name = p.name.toLowerCase().trim();
      if (norm.contains(name) ||
          (name.split(' ').first.length >= 3 &&
              norm.contains(name.split(' ').first))) {
        return p;
      }
    }
    return null;
  }

  static String _buildDescription({
    required AiIntentType intent,
    required String rawInput,
    String? categoryName,
    String? customerName,
    String? supplierName,
    String? productName,
  }) {
    switch (intent) {
      case AiIntentType.addPersonalExpense:
      case AiIntentType.recordBusinessExpense:
        return categoryName != null ? '$categoryName (Voice AI)' : rawInput.trim();
      case AiIntentType.addPersonalIncome:
        return categoryName ?? 'Personal Income (Voice AI)';
      case AiIntentType.createSalesInvoice:
        return productName ??
            (customerName != null ? 'Sale to $customerName' : 'Sales Invoice');
      case AiIntentType.recordCustomerPayment:
        return customerName != null
            ? 'Payment received from $customerName'
            : 'Customer Payment';
      case AiIntentType.recordPurchase:
        return productName ??
            (supplierName != null
                ? 'Purchase from $supplierName'
                : 'Stock Purchase');
      default:
        return rawInput.trim();
    }
  }

  static String? _extractSearchTerm(String raw) {
    final m = RegExp(r'(INV-\d+|PUR-\d+)', caseSensitive: false).firstMatch(raw);
    return m?.group(0)?.toUpperCase();
  }

  static bool _matchesAny(String text, List<String> keywords) {
    for (final k in keywords) {
      if (text.contains(k)) return true;
    }
    return false;
  }
}
