# Hisab AI — Assistant Architecture (Phase 5)

## 1. Modular Pipeline
Phase 5 implements **Hisab AI** inside `lib/features/ai_assistant/` cleanly separated from UI, database tables, and Phase 3/4 accounting engines:

1. **Voice & Text Capture (`SpeechToTextService` / `HisabAiScreen`)**
   - `DeviceSpeechToTextService` (`speech_to_text: ^7.3.0` + `permission_handler: ^11.4.0`) handles runtime microphone permissions, live sound levels, partial transcription, editable transcription preview, and cancellation.
   - Manual text input and suggested prompt chips are always available offline.
2. **Provider Abstraction (`AiProviderService`)**
   - `LocalHybridAiProvider` runs 100% offline using `IntentDetectionService` + `EntityExtractionService` + `NepaliNlpUtils`.
   - `RemoteProxyAiProvider` supports an optional authenticated backend proxy endpoint via HTTPS (`http: ^1.6.0`), never storing raw LLM keys in Flutter, scrubbing credentials/long numbers, and falling back transparently to `LocalHybridAiProvider` when offline.
3. **Contextual Memory (`ConversationContextService`)**
   - Resolves multi-turn slot filling (missing category/account/customer) and draft follow-up edits (`"त्यसमा २०० थप"`, `"त्यो आजको होइन, हिजोको हो"`, `"अर्को account बाट राख"`, `"Ram को कुरा गर्दैछु"`), always resetting confirmation state rather than altering confirmed records.
4. **Structured Draft & Validation (`FinancialActionParser`, `FinancialActionValidator`)**
   - Detects ambiguities (`customer`, `supplier`, `businessWorkspace`, `dateConfirmation`), flags high-impact actions (`>= NPR 50,000` or credit sales/purchases), and builds `AiActionDraft` persisted in Drift's `ai_action_drafts` table.
5. **Execution & Querying (`FinancialActionExecutor`, `FinancialQueryService`)**
   - **Writes** occur *only* after explicit confirmation (`Confirm`) and execute exclusively through Phase 3 (`TransactionRepository`, `AccountRepository`) and Phase 4 (`InvoiceAndPaymentRepository`) services with idempotency keys (`ai-act-*`).
   - **Reads** query real local SQLite repositories (`TransactionRepository`, `BudgetRepository`, `SavingsGoalRepository`, `ReportRepository`, `CustomerRepository`, `SupplierRepository`, `InventoryRepository`, `BusinessReportRepository`), strictly isolated by workspace.
6. **Voice Output (`TextToSpeechService`)**
   - `MethodChannelTextToSpeechService` bridges to Android `android.speech.tts.TextToSpeech` and iOS `AVSpeechSynthesizer` over `com.hisabsathi.hisab_sathi/tts`.
