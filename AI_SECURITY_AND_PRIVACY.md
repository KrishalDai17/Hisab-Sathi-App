# AI Security & Privacy Architecture

## 1. Mandatory Financial Integrity Rules Enforced
1. **Explicit Confirmation Required:** `FinancialActionExecutor.executeConfirmedDraft` rejects any draft not in `pendingConfirmation` status and enforces `highImpactAcknowledged` for `>= NPR 50,000` or credit sales/purchases.
2. **Idempotency & Duplicate Protection:** Each draft carries a unique `idempotencyKey` propagated to `Transactions`, `Invoices`, and `Payments`. Re-executing a confirmed draft throws `DuplicateOperationException`.
3. **No Raw AI SQL Execution:** AI parsers produce only typed `AiIntentType` + validated `AiExtractedEntities` executed via Phase 3/4 repositories (`DriftTransactionRepository`, `DriftAccountRepository`, `DriftInvoiceAndPaymentRepository`).
4. **Strict Workspace Isolation:** `FinancialActionValidator` verifies that accounts, categories, customers, suppliers, and products match the authorized workspace ID (`Personal` vs target `Business`). `FinancialQueryService` queries only the authorized workspace.
5. **Immutable Confirmed Records:** Conversational follow-ups can update only unconfirmed `pendingConfirmation` drafts (`superseded`); confirmed entries cannot be silently rewritten.

## 2. Privacy & Key Protection
- **No Raw Audio Stored:** Microphone audio is processed transiently by OS speech recognition; only text transcripts (`AiRequests.transcriptText`) and structured payloads (`AiActionDrafts`) are stored locally in SQLCipher-encrypted SQLite.
- **No Hardcoded Cloud Keys:** `LocalHybridAiProvider` runs 100% offline. Optional `RemoteProxyAiProvider` requires an authenticated backend HTTPS endpoint and short-lived bearer token.
- **Payload Minimization & Redaction:** `RemoteProxyAiProvider.scrubSensitiveTokens` strips password/PIN/OTP/token strings and 12–19 digit account/card numbers, and full transaction histories or customer balances are never sent externally.
- **Offline Availability:** Core Nepali/English transaction entry, queries, and all manual screens continue working cleanly without network connectivity.
