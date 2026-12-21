# Hisab AI Testing Strategy & Results

## 1. Automated Verification (`test/phase5_ai_assistant_test.dart`)
Automated tests run offline against Drift + SQLCipher in-memory databases and mocked `SpeechToTextService` / `TextToSpeechService` drivers:
- **Nepali Numerals & Words:** `०१२३४५६७८९`, `५००`, `५ हजार`, `पचास हजार`, `१ लाख`, `दुई हजार पाँच सय`, `2.5k`, `NPR 5,000`, and BS date number isolation (`माघ ५ गते १२०० रुपैयाँ`).
- **Bikram Sambat & Relative Dates:** `bsToAd` anchors (`2081/1/1`, `2082/1/1`, `2083/1/1`), `आज`, `हिजो`, `भोलि`, and `isUncertain = true` flagging when year is omitted (`माघ ५ गते`).
- **Intent, Extraction & Preview Safety:** Confirms zero SQLite writes occur before `Confirm`, full execution occurs after `Confirm`, and re-confirmation throws `DuplicateOperationException`.
- **Cancellation & Context Follow-ups:** Draft cancellation preserves balances; multi-turn slot filling (`"आज ५०० रुपैयाँ खर्च भयो"` -> `"खाना"` -> `"Cash"`) and edits (`"त्यसमा २०० थप"`, `"त्यो आजको होइन, हिजोको हो"`, `"अर्को account बाट राख"`) update unconfirmed previews accurately.
- **Ambiguity & Isolation:** Disambiguates multiple business workspaces and multiple customers (`Ram` vs `Ram Sharma`).
- **Financial Query Accuracy:** Verifies `Personal Balance` (NPR 86,000 Bank), `Today's Expense` (NPR 1,200), `Customer Udhaar` (`Ram` = NPR 6,000), `Low Stock` (`WaiWai Carton`), and accrual vs cash profit distinctions against actual DB rows.
- **Widget Flow (`HisabAiScreen`):** Tests mic button -> editable transcription preview -> `Process Command` -> `Confirm` persistence -> microphone permission denial banner.

## 2. Real-Device Accuracy Testing (Manual Checklist — Separate from Automated Suite)
Because physical microphone noise, regional Nepali accents, and Google/Apple Nepali ASR/TTS voice packs vary across devices, the following must be tested directly on physical Android (e.g., Redmi Y2) and iOS hardware:
1. Live Nepali STT (`ne-NP`) accuracy in quiet vs shop-noise environments.
2. Mixed Nepali-English code-switching (`"Ram लाई १० हजारको sale भयो"`).
3. Availability and naturalness of `ne-NP` TTS voice output vs text-only fallback.
