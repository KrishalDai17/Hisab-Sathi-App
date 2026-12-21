# Nepali Language Support & Limitations (`NepaliNlpUtils`)

## 1. Devanagari Numerals, Number Words & Mixed Expressions
Implemented in `lib/features/ai_assistant/domain/nepali_nlp_utils.dart` using exact integer scaling (zero IEEE-754 floating-point drift for standard NPR amounts):
- **Devanagari Numerals:** `०१२३४५६७८९` normalized to ASCII `0123456789`.
- **Nepali Words & Multipliers:** Recognizes units/tens (`एक`..`नब्बे`), Romanized Nepali (`ek`..`nabbe`, `hajar`, `saya`, `lakh`, `karod`), English words (`five hundred`, `5k`, `2.5 lakh`), and multi-word compounds (`"दुई हजार पाँच सय"`, `"पचास हजार"`, `"१ लाख"`).
- **Date Disambiguation Guard:** Strips explicit date tokens (e.g., `"माघ ५ गते"`, `"last 30 days"`, `"2083-09-05"`) before extracting monetary amounts so date numbers are not mistaken for NPR currency.

## 2. Relative Dates & Bikram Sambat (BS) Calendar
- **Supported Natural Dates:** `आज` / `today`, `हिजो` / `yesterday`, `अस्ति` / `day before yesterday`, `भोलि` / `tomorrow`, `यो हप्ता`, `गएको हप्ता`, `यो महिना`, `गएको/गत महिना`, `यो वर्ष`, `last N days` / `पछिल्लो N दिन`.
- **BS <-> AD Lookup Table:** Verified month-day calendar lengths covering **2070 BS – 2086 BS** (~2013–2030 AD), anchored at `2070-01-01 BS == 2013-04-14 AD`.
- **Uncertainty Policy:** When a BS date omits the year (e.g., `"माघ ५ गते"`), `isDateUncertain` is set to `true` and displayed prominently on the confirmation card so the user verifies or edits the resolved date before posting. BS dates outside `2070–2086` are never guessed silently.

## 3. Honest NLU Limitations
- Local offline parsing uses deterministic keyword/pattern extraction and local SQLite entity matching. Complex multi-clause or poetic Nepali phrasings outside standard accounting/expense patterns return an `unknown` prompt with examples or clarification options rather than guessing an incorrect financial write.
- Real-device Nepali voice recognition accuracy depends on the device's installed Google/Apple ASR engine and ambient noise (documented separately in [SPEECH_TO_TEXT.md](file:///d:/HIsab%20Sathi%20App/SPEECH_TO_TEXT.md)).
