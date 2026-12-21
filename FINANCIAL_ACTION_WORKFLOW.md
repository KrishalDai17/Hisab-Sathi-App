# Financial Action Workflow & Confirmation Safety

## 1. End-to-End 11-Step Pipeline
1. **Input Capture:** User speaks via microphone (`SpeechToTextService`) or types text manually in `HisabAiScreen`.
2. **Transcription Review:** Spoken text appears in an editable **Transcription Preview** bar before processing.
3. **Context Check (`ConversationContextService`):** Checks whether the input fills a missing slot or adjusts an existing pending draft (`"त्यसमा २०० थप"`, `"त्यो आजको होइन, हिजोको हो"`, `"अर्को account बाट राख"`).
4. **Intent Detection (`IntentDetectionService`):** Classifies across Personal Finance actions/queries, Business Accounting actions/queries, or `unknown`.
5. **Entity Extraction (`EntityExtractionService` & `NepaliNlpUtils`):** Extracts integer paisa amount, currency (`NPR`), date + Bikram Sambat conversion, account, category, customer, supplier, product, quantity, and business workspace against live local SQLite entities.
6. **Validation & Ambiguity Check (`FinancialActionValidator`):** Flags missing fields, invalid amounts, cross-workspace mismatches, uncertain BS dates without year, multiple matching customers/suppliers, or multiple business workspaces.
7. **Draft Persistence (`AiActionDrafts`):** Saves an unposted `AiActionDraft` with `confirmation_status = 'pending_confirmation'` and deterministic `idempotency_key`.
8. **Preview Card UI:** Displays exact Action, Workspace, Amount, Category/Party, Account, and Date (`AD + BS`), along with **Confirm**, **Edit**, and **Cancel** controls.
9. **High-Impact Guardrail:** Transactions `>= NPR 50,000` or credit sales/purchases prompt a second confirmation modal before execution.
10. **Service Execution (`FinancialActionExecutor`):** Executes **only after explicit confirmation**, delegating exclusively to Phase 3 (`TransactionRepository`, `AccountRepository`) and Phase 4 (`InvoiceAndPaymentRepository`) services—zero duplicated accounting logic.
11. **Result & Audit Trail:** Marks draft `confirmed` + `confirmed_at`, inserts an `AuditLogs` entry, and displays the actual posted summary/balance impact.
