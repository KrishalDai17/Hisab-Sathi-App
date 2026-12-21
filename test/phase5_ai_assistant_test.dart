import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_sathi/core/constants/app_constants.dart';
import 'package:hisab_sathi/core/database/app_database.dart';
import 'package:hisab_sathi/core/database/database_opener.dart';
import 'package:hisab_sathi/core/database/seed_data.dart';
import 'package:hisab_sathi/core/errors/app_exception.dart';
import 'package:hisab_sathi/core/providers/app_providers.dart';
import 'package:hisab_sathi/core/security/encryption_key_service.dart';
import 'package:hisab_sathi/core/theme/app_theme.dart';
import 'package:hisab_sathi/features/ai_assistant/data/ai_assistant_service.dart';
import 'package:hisab_sathi/features/ai_assistant/data/ai_nlu_and_provider_service.dart';
import 'package:hisab_sathi/features/ai_assistant/data/financial_action_engine.dart';
import 'package:hisab_sathi/features/ai_assistant/data/financial_query_service.dart';
import 'package:hisab_sathi/features/ai_assistant/data/speech_to_text_service.dart';
import 'package:hisab_sathi/features/ai_assistant/data/text_to_speech_service.dart';
import 'package:hisab_sathi/features/ai_assistant/domain/ai_models.dart';
import 'package:hisab_sathi/features/ai_assistant/domain/nepali_nlp_utils.dart';
import 'package:hisab_sathi/features/ai_assistant/presentation/hisab_ai_screen.dart';
import 'package:hisab_sathi/features/business/data/drift_business_report_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_customer_and_supplier_repositories.dart';
import 'package:hisab_sathi/features/business/data/drift_inventory_repository.dart';
import 'package:hisab_sathi/features/business/data/drift_invoice_and_payment_repository.dart';
import 'package:hisab_sathi/features/business/domain/business_models.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_account_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_budget_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_category_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_document_and_report_repositories.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_savings_goal_repository.dart';
import 'package:hisab_sathi/features/personal_finance/data/drift_transaction_repository.dart';
import 'package:hisab_sathi/features/workspace/data/drift_workspace_repository.dart';

class _MemSecretStore implements KeyValueSecretStore {
  final Map<String, String> _m = {};
  @override
  Future<void> delete(String key) async => _m.remove(key);
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
}

class _MockSttService implements SpeechToTextService {
  _MockSttService({
    this.permission = SttPermissionState.granted,
    this.scriptedTranscript = 'आज मैले ५०० रुपैयाँको खाना खाएँ।',
  });

  SttPermissionState permission;
  String scriptedTranscript;
  bool cancelled = false;
  bool stopped = false;

  @override
  Future<SttPermissionState> requestMicrophonePermission() async => permission;

  @override
  Future<bool> openSystemSettings() async => true;

  @override
  Future<SttCapabilities> initialize() async => const SttCapabilities(
        isAvailable: true,
        nepaliLocaleId: 'ne-NP',
        englishLocaleId: 'en-US',
        availableLocaleIds: ['ne-NP', 'en-US'],
      );

  @override
  Future<void> startListening({
    required String localeId,
    required void Function(SttResultEvent event) onResult,
    required void Function(String message) onError,
    void Function(double level)? onSoundLevel,
    void Function(String status)? onStatus,
  }) async {
    onSoundLevel?.call(12.0);
    onResult(
      SttResultEvent(
        recognizedWords: scriptedTranscript,
        isFinal: true,
        confidence: 0.94,
      ),
    );
  }

  @override
  Future<void> stopListening() async => stopped = true;

  @override
  Future<void> cancelListening() async => cancelled = true;
}

class _MockTtsService implements TextToSpeechService {
  bool _enabled = true;
  double _rate = 0.95;
  final List<String> spokenTexts = [];
  bool nepaliSupported = false;

  @override
  bool get isEnabled => _enabled;

  @override
  double get speechRate => _rate;

  @override
  void setEnabled(bool enabled) => _enabled = enabled;

  @override
  Future<void> setSpeechRate(double rate) async => _rate = rate;

  @override
  Future<TtsCapabilities> checkVoiceSupport() async => TtsCapabilities(
        ready: true,
        nepaliSupported: nepaliSupported,
        englishSupported: true,
        availableLocales: nepaliSupported ? ['ne-NP', 'en-US'] : ['en-US'],
      );

  @override
  Future<TtsSpeakResult> speak(String text, {required bool isNepali}) async {
    spokenTexts.add(text);
    if (isNepali && !nepaliSupported) {
      return const TtsSpeakResult(
        spoken: false,
        reason: 'nepali_voice_unavailable',
      );
    }
    return TtsSpeakResult(
      spoken: true,
      locale: isNepali ? 'ne-NP' : 'en-US',
    );
  }

  @override
  Future<void> stop() async {}
}

AiAssistantService _buildAiService(AppDatabase db) {
  final store = _MemSecretStore();
  final wsRepo = DriftWorkspaceRepository(database: db, secretStore: store);
  final acctRepo = DriftAccountRepository(db);
  final catRepo = DriftCategoryRepository(db);
  final txRepo = DriftTransactionRepository(db);
  final budgetRepo = DriftBudgetRepository(db);
  final goalRepo = DriftSavingsGoalRepository(db);
  final reportRepo = DriftReportRepository(db);
  final custRepo = DriftCustomerRepository(db);
  final supRepo = DriftSupplierRepository(db);
  final invRepo = DriftInventoryRepository(db);
  final invPayRepo = DriftInvoiceAndPaymentRepository(db);
  final bizReportRepo = DriftBusinessReportRepository(db);

  return AiAssistantService(
    database: db,
    workspaceRepository: wsRepo,
    accountRepository: acctRepo,
    categoryRepository: catRepo,
    customerRepository: custRepo,
    supplierRepository: supRepo,
    inventoryRepository: invRepo,
    actionExecutor: FinancialActionExecutor(
      database: db,
      transactionRepository: txRepo,
      accountRepository: acctRepo,
      invoiceAndPaymentRepository: invPayRepo,
    ),
    queryService: FinancialQueryService(
      accountRepository: acctRepo,
      transactionRepository: txRepo,
      budgetRepository: budgetRepo,
      savingsGoalRepository: goalRepo,
      reportRepository: reportRepo,
      customerRepository: custRepo,
      supplierRepository: supRepo,
      inventoryRepository: invRepo,
      invoiceAndPaymentRepository: invPayRepo,
      businessReportRepository: bizReportRepo,
    ),
  );
}

void main() {
  group('Phase 5: Nepali Numerals, Words, Dates & Bikram Sambat', () {
    test('normalizes Nepali digits and extracts Nepali + English + mixed NPR amounts',
        () {
      expect(NepaliNlpUtils.normalizeNumerals('०१२३४५६७८९'), '0123456789');
      expect(
        NepaliNlpUtils.extractAmountPaisa('आज मैले ५०० रुपैयाँको खाना खाएँ।'),
        50000,
      );
      expect(NepaliNlpUtils.extractAmountPaisa('Ram ले ५ हजार तिर्यो।'), 500000);
      expect(
        NepaliNlpUtils.extractAmountPaisa('पचास हजार रुपैयाँ बिक्री भयो'),
        5000000,
      );
      expect(NepaliNlpUtils.extractAmountPaisa('१ लाख आयो'), 10000000);
      expect(
        NepaliNlpUtils.extractAmountPaisa('दुई हजार पाँच सय खर्च भयो'),
        250000,
      );
      expect(
        NepaliNlpUtils.extractAmountPaisa('Add NPR 5,000 as salary income.'),
        500000,
      );
      expect(
        NepaliNlpUtils.extractAmountPaisa('Spent 2.5k on petrol today'),
        250000,
      );
      // Avoid confusing BS day numbers ("माघ ५ गते") with money
      expect(
        NepaliNlpUtils.extractAmountPaisa('माघ ५ गते १२०० रुपैयाँ खर्च भयो'),
        120000,
      );
    });

    test('converts Bikram Sambat (BS) and parses natural Nepali & English dates',
        () {
      // Verified anchor & Nepali New Year dates
      expect(NepaliNlpUtils.bsToAd(2083, 1, 1), DateTime(2026, 4, 14));
      expect(NepaliNlpUtils.bsToAd(2082, 1, 1), DateTime(2025, 4, 14));
      expect(NepaliNlpUtils.bsToAd(2081, 1, 1), DateTime(2024, 4, 13));

      final ref = DateTime(2026, 12, 21, 10);
      final todayInfo = NepaliNlpUtils.extractDateInfo('आज खर्च भयो', now: ref);
      expect(todayInfo.date.day, 21);

      final yestInfo = NepaliNlpUtils.extractDateInfo('हिजो खर्च भयो', now: ref);
      expect(yestInfo.date.day, 20);

      final tomInfo = NepaliNlpUtils.extractDateInfo('भोलि', now: ref);
      expect(tomInfo.date.day, 22);

      // BS date without explicit year flags isUncertain = true so user confirms!
      final maghNoYear =
          NepaliNlpUtils.extractDateInfo('माघ ५ गते ५०० खर्च', now: ref);
      expect(maghNoYear.isUncertain, isTrue);

      // BS date with explicit year has isUncertain = false
      final maghWithYear =
          NepaliNlpUtils.extractDateInfo('२०८३ माघ ५ ५०० खर्च', now: ref);
      expect(maghWithYear.isUncertain, isFalse);
      expect(maghWithYear.date, DateTime(2027, 1, 19, 12));
    });
  });

  group('Phase 5: Intent, Extraction, Confirmation Workflow & Context', () {
    test('extracts Nepali expense, requires confirmation, prevents unconfirmed/duplicate writes',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final ai = _buildAiService(db);
      final txRepo = DriftTransactionRepository(db);
      final beforeCount = (await txRepo.listTransactions(
        workspaceId: LocalSeedData.personalWorkspaceId,
      ))
          .length;

      final sid = await ai.startOrEnsureSession(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );

      // Step 1: Parse Nepali food expense
      final msg = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'आज मैले ५०० रुपैयाँको खाना खाएँ।',
        languageMode: AiLanguageMode.nepali,
      );
      expect(msg.draft, isNotNull);
      final draft = msg.draft!;
      expect(draft.entities.intent, AiIntentType.addPersonalExpense);
      expect(draft.entities.amountPaisa, 50000);
      expect(draft.entities.categoryName, 'Food');
      expect(draft.status, AiDraftStatus.pendingConfirmation);

      // No transaction posted before explicit confirmation!
      final midCount = (await txRepo.listTransactions(
        workspaceId: LocalSeedData.personalWorkspaceId,
      ))
          .length;
      expect(midCount, beforeCount);

      // Step 2: Confirm draft -> persists via Phase 3 TransactionRepository
      final summary = await ai.confirmAndExecuteDraft(draft);
      expect(summary, contains('500'));
      final afterCount = (await txRepo.listTransactions(
        workspaceId: LocalSeedData.personalWorkspaceId,
      ))
          .length;
      expect(afterCount, beforeCount + 1);

      // Step 3: Duplicate execution prevented via idempotency key!
      await expectLater(
        () => ai.confirmAndExecuteDraft(draft),
        throwsA(isA<DuplicateOperationException>()),
      );
    });

    test('supports cancellation workflow without touching database balances',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final ai = _buildAiService(db);
      final acctRepo = DriftAccountRepository(db);
      final beforeAccts =
          await acctRepo.listAccounts(LocalSeedData.personalWorkspaceId);
      final beforeTotal =
          beforeAccts.fold<int>(0, (s, a) => s + a.currentBalancePaisa);

      final sid = await ai.startOrEnsureSession(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );
      final msg = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Add NPR 5,000 as salary income.',
        languageMode: AiLanguageMode.english,
      );
      expect(msg.draft!.entities.intent, AiIntentType.addPersonalIncome);
      await ai.cancelDraft(msg.draft!);

      final afterAccts =
          await acctRepo.listAccounts(LocalSeedData.personalWorkspaceId);
      final afterTotal =
          afterAccts.fold<int>(0, (s, a) => s + a.currentBalancePaisa);
      expect(afterTotal, beforeTotal);
    });

    test('supports multi-turn slot filling and contextual follow-up modifications',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final ai = _buildAiService(db);
      final sid = await ai.startOrEnsureSession(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );

      // Turn 1: Missing category and account
      final r1 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'आज ५०० रुपैयाँ खर्च भयो।',
        languageMode: AiLanguageMode.nepali,
      );
      expect(r1.draft!.entities.missingFields, contains('category'));
      expect(r1.draft!.isReadyToConfirm, isFalse);

      // Turn 2: Provide category -> asks for account
      final r2 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'खाना।',
        languageMode: AiLanguageMode.nepali,
        pendingDraft: r1.draft,
      );
      expect(r2.draft!.entities.categoryName, 'Food');
      expect(r2.draft!.entities.missingFields, contains('account'));

      // Turn 3: Provide account -> ready to confirm
      final r3 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Cash.',
        languageMode: AiLanguageMode.mixed,
        pendingDraft: r2.draft,
      );
      expect(r3.draft!.isReadyToConfirm, isTrue);
      expect(r3.draft!.entities.amountPaisa, 50000);

      // Turn 4: Follow-up "त्यसमा २०० थप" -> 700, still pending confirmation!
      final r4 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'त्यसमा २०० थप।',
        languageMode: AiLanguageMode.nepali,
        pendingDraft: r3.draft,
      );
      expect(r4.draft!.entities.amountPaisa, 70000);
      expect(r4.draft!.status, AiDraftStatus.pendingConfirmation);

      // Turn 5: Follow-up "त्यो आजको होइन, हिजोको हो" -> updates date to yesterday
      final r5 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'त्यो आजको होइन, हिजोको हो।',
        languageMode: AiLanguageMode.nepali,
        pendingDraft: r4.draft,
      );
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      expect(r5.draft!.entities.date.day, yesterday.day);

      // Turn 6: Follow-up "अर्को account बाट राख" -> switches from Cash to Bank!
      final r6 = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'अर्को account बाट राख।',
        languageMode: AiLanguageMode.mixed,
        pendingDraft: r5.draft,
      );
      expect(r6.draft!.entities.accountName, isNot(r3.draft!.entities.accountName));
    });

    test('handles ambiguous customer names and multiple business workspaces cleanly',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final store = _MemSecretStore();
      final wsRepo = DriftWorkspaceRepository(database: db, secretStore: store);
      final biz2 = await wsRepo.createWorkspace(
        ownerUserId: LocalSeedData.localUserId,
        name: 'Pokhara Wholesale',
        type: WorkspaceType.business,
      );
      final custRepo = DriftCustomerRepository(db);
      final ram1 = await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: LocalSeedData.businessWorkspaceId,
          name: 'Ram',
          openingBalancePaisa: 800000,
        ),
      );
      await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: LocalSeedData.businessWorkspaceId,
          name: 'Ram Sharma',
          openingBalancePaisa: 300000,
        ),
      );
      await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: biz2.id,
          name: 'Ram',
          openingBalancePaisa: 100000,
        ),
      );

      final ai = _buildAiService(db);
      final sid = await ai.startOrEnsureSession(
        workspaceId: LocalSeedData.businessWorkspaceId,
      );

      // Multiple businesses -> asks user to pick workspace first
      final wsAsk = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Ram ले ५ हजार तिर्यो।',
        languageMode: AiLanguageMode.nepali,
      );
      expect(wsAsk.draft!.entities.ambiguityType, AiAmbiguityType.businessWorkspace);
      expect(
        wsAsk.draft!.entities.ambiguityOptions.length,
        greaterThanOrEqualTo(2),
      );

      // Pick Small Shop -> verify resolution clears business workspace ambiguity!
      final custAsk = await ai.resolveDraftSelection(
        draft: wsAsk.draft!,
        selectedOption: const AiAmbiguityOption(
          id: LocalSeedData.businessWorkspaceId,
          label: 'Small Shop',
        ),
        languageMode: AiLanguageMode.nepali,
      );
      expect(custAsk.draft!.workspaceId, LocalSeedData.businessWorkspaceId);
      // After resolving business workspace, re-check customer ambiguity via parser
      final resolvedWithCust = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Small Shop मा Ram ले ५ हजार तिर्यो।',
        languageMode: AiLanguageMode.nepali,
      );
      expect(
        resolvedWithCust.draft!.entities.ambiguityType,
        AiAmbiguityType.customer,
      );
      expect(resolvedWithCust.draft!.entities.ambiguityOptions.length, 2);

      // Pick Ram -> confirms and reduces Ram receivable from 8,000 to 3,000!
      final finalDraftMsg = await ai.resolveDraftSelection(
        draft: resolvedWithCust.draft!,
        selectedOption: AiAmbiguityOption(id: ram1.id, label: ram1.name),
        languageMode: AiLanguageMode.nepali,
      );
      expect(finalDraftMsg.draft!.isReadyToConfirm, isTrue);
      await ai.confirmAndExecuteDraft(finalDraftMsg.draft!);

      final ramAfter = await custRepo.getCustomer(
        LocalSeedData.businessWorkspaceId,
        ram1.id,
      );
      expect(ramAfter!.receivableBalancePaisa, 300000);
      expect(biz2.name, 'Pokhara Wholesale');
    });

    test('answers Personal & Business financial queries accurately and enforces isolation',
        () async {
      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final custRepo = DriftCustomerRepository(db);
      final invRepo = DriftInventoryRepository(db);
      await custRepo.saveCustomer(
        SaveCustomerInput(
          workspaceId: LocalSeedData.businessWorkspaceId,
          name: 'Ram',
          openingBalancePaisa: 600000, // NPR 6,000
        ),
      );
      await invRepo.saveProduct(
        SaveProductInput(
          workspaceId: LocalSeedData.businessWorkspaceId,
          name: 'WaiWai Carton',
          costPricePaisa: 40000,
          sellingPricePaisa: 50000,
          openingStock: 2,
          reorderLevel: 5, // Low stock!
        ),
      );

      final ai = _buildAiService(db);
      final sid = await ai.startOrEnsureSession(
        workspaceId: LocalSeedData.personalWorkspaceId,
      );

      // Personal Balance
      final balRes = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'मेरो बैंकमा कति पैसा छ?',
        languageMode: AiLanguageMode.nepali,
      );
      expect(balRes.queryHighlight, isNotNull);
      expect(balRes.queryHighlight!.primaryMetric, contains('86,000'));

      // Personal Today Expense
      final expRes = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'आजको खर्च कति भयो?',
        languageMode: AiLanguageMode.nepali,
      );
      expect(expRes.queryHighlight!.primaryMetric, contains('1,200'));

      // Business Customer Udhaar Due
      final ramDue = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Ram को बाँकी उधारो कति छ?',
        languageMode: AiLanguageMode.mixed,
        selectedBusinessWorkspaceId: LocalSeedData.businessWorkspaceId,
      );
      expect(ramDue.queryHighlight!.primaryMetric, contains('6,000'));

      // Low Stock Query
      final lowStock = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'मेरो पसलमा कुन सामानको stock कम छ?',
        languageMode: AiLanguageMode.nepali,
        selectedBusinessWorkspaceId: LocalSeedData.businessWorkspaceId,
      );
      expect(lowStock.text, contains('WaiWai Carton'));

      // Business Profit Query (distinguishes accrual profit vs cash)
      final profitRes = await ai.processUserMessage(
        sessionId: sid,
        userInput: 'Show my monthly profit.',
        languageMode: AiLanguageMode.english,
        selectedBusinessWorkspaceId: LocalSeedData.businessWorkspaceId,
      );
      expect(profitRes.queryHighlight!.title, contains('Accrual'));
    });

    test('privacy scrubber redacts tokens & RemoteProxyAiProvider falls back offline',
        () async {
      final scrubbed = RemoteProxyAiProvider.scrubSensitiveTokens(
        'password=secret123 pin:4321 card 1234567890123456',
      );
      expect(scrubbed, isNot(contains('secret123')));
      expect(scrubbed, isNot(contains('4321')));
      expect(scrubbed, isNot(contains('1234567890123456')));

      final db = DatabaseOpener.openInMemoryDatabase();
      addTearDown(db.close);
      await LocalSeedData.seedIfEmpty(db);

      final proxy = RemoteProxyAiProvider(
        proxyEndpoint: Uri.parse('https://offline.invalid/ai'),
        authTokenProvider: () async => null,
        fallbackProvider: LocalHybridAiProvider(),
      );
      final ai = _buildAiService(db);
      final snap = await ai.loadSnapshot();
      final parsed = await proxy.parseUtterance(
        text: 'Add NPR 200 petrol expense',
        snapshot: snap,
      );
      expect(parsed.intent, AiIntentType.addPersonalExpense);
      expect(parsed.amountPaisa, 20000);
    });
  });

  group('Phase 5: Voice Permissions, STT/TTS & HisabAiScreen Widget', () {
    testWidgets('HisabAiScreen handles voice mic transcription, preview confirmation, and permission denial',
        (tester) async {
      final db = DatabaseOpener.openInMemoryDatabase();
      await LocalSeedData.seedIfEmpty(db);

      final mockStt = _MockSttService(
        permission: SttPermissionState.granted,
        scriptedTranscript: 'आज २०० रुपैयाँ चिया खर्च भयो।',
      );
      final mockTts = _MockTtsService()..nepaliSupported = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            secretStoreProvider.overrideWithValue(_MemSecretStore()),
            speechToTextServiceProvider.overrideWithValue(mockStt),
            textToSpeechServiceProvider.overrideWithValue(mockTts),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const HisabAiScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hisab AI'), findsOneWidget);
      expect(find.text('आजको खर्च कति भयो?'), findsOneWidget);

      // Tap microphone -> shows editable Transcription Preview card
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pumpAndSettle();
      expect(
        find.text('Review or Edit Transcription Before Sending'),
        findsOneWidget,
      );

      // Tap Process Command -> shows Transaction Preview & Confirm button
      await tester.tap(find.text('Process Command'));
      await tester.pumpAndSettle();
      expect(find.text('Preview • Confirmation Required'), findsOneWidget);
      expect(find.text('Confirm'), findsOneWidget);

      // Tap Confirm -> writes real NPR 200 expense to SQLite & shows Confirmed state!
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmed & Posted'), findsOneWidget);

      // Test microphone permission denial gracefully
      mockStt.permission = SttPermissionState.permanentlyDenied;
      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Microphone permission denied'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      await db.close();
    });
  });
}
