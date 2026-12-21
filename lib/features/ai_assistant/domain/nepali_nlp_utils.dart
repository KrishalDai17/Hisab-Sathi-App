import '../../personal_finance/domain/finance_models.dart';

/// Pure Dart utilities for Nepali numerals, Nepali/English number words,
/// Bikram Sambat (BS) <-> Gregorian (AD) date conversion (2070–2086 BS),
/// and natural-language currency/date parsing.
abstract final class NepaliNlpUtils {
  static const Map<String, String> _devanagariDigits = {
    '०': '0',
    '१': '1',
    '२': '2',
    '३': '3',
    '४': '4',
    '५': '5',
    '६': '6',
    '७': '7',
    '८': '8',
    '९': '9',
  };

  /// Converts Nepali digits (`०-९`) into ASCII digits (`0-9`).
  static String normalizeNumerals(String input) {
    final buf = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      buf.write(_devanagariDigits[ch] ?? ch);
    }
    return buf.toString();
  }

  static bool containsDevanagari(String input) =>
      RegExp(r'[\u0900-\u097F]').hasMatch(input);

  static const Map<String, int> _wordNumbers = {
    // Nepali Devanagari units & tens
    'शून्य': 0,
    'एक': 1,
    'दुई': 2,
    'दुइ': 2,
    'तीन': 3,
    'चार': 4,
    'पाँच': 5,
    'पाच': 5,
    'छ': 6,
    'सात': 7,
    'आठ': 8,
    'नौ': 9,
    'दश': 10,
    'दस': 10,
    'एघार': 11,
    'बाह्र': 12,
    'तेह्र': 13,
    'चौध': 14,
    'पन्ध्र': 15,
    'सोह्र': 16,
    'सत्र': 17,
    'अठार': 18,
    'उन्नाइस': 19,
    'बीस': 20,
    'बिस': 20,
    'पच्चीस': 25,
    'पच्चिस': 25,
    'तीस': 30,
    'तिस': 30,
    'चालीस': 40,
    'चालिस': 40,
    'पचास': 50,
    'साठी': 60,
    'सत्तरी': 70,
    'असी': 80,
    'अस्सी': 80,
    'नब्बे': 90,
    // Romanized Nepali + English units & tens
    'zero': 0,
    'one': 1,
    'ek': 1,
    'two': 2,
    'dui': 2,
    'three': 3,
    'tin': 3,
    'teen': 3,
    'four': 4,
    'char': 4,
    'five': 5,
    'panch': 5,
    'paanch': 5,
    'six': 6,
    'chha': 6,
    'seven': 7,
    'saat': 7,
    'sat': 7,
    'eight': 8,
    'aath': 8,
    'ath': 8,
    'nine': 9,
    'nau': 9,
    'ten': 10,
    'das': 10,
    'dash': 10,
    'eleven': 11,
    'twelve': 12,
    'fifteen': 15,
    'pandhra': 15,
    'twenty': 20,
    'bis': 20,
    'bees': 20,
    'twentyfive': 25,
    'pachhis': 25,
    'thirty': 30,
    'tis': 30,
    'forty': 40,
    'chalis': 40,
    'fifty': 50,
    'pachas': 50,
    'sixty': 60,
    'sathi': 60,
    'seventy': 70,
    'sattari': 70,
    'eighty': 80,
    'assi': 80,
    'ninety': 90,
    'nabbe': 90,
  };

  static const Map<String, int> _multipliers = {
    'सय': 100,
    'hundred': 100,
    'saya': 100,
    'say': 100,
    'हजार': 1000,
    'thousand': 1000,
    'hajar': 1000,
    'hajaar': 1000,
    'लाख': 100000,
    'lakh': 100000,
    'lac': 100000,
    'करोड': 10000000,
    'crore': 10000000,
    'karod': 10000000,
  };

  /// Extracts monetary NPR amount in integer `paisa` from Nepali, English, or
  /// mixed expressions (e.g. `५००`, `५ हजार`, `दुई हजार पाँच सय`, `१ लाख`,
  /// `NPR 5,000`, `5k`, `pachas hajar`), avoiding BS day numbers like `माघ ५ गते`.
  static int? extractAmountPaisa(String rawInput) {
    final normalized = normalizeNumerals(rawInput);

    // Strip explicit BS day/date expressions so e.g. "माघ ५ गते" or "2083-09-05"
    // does not get misread as NPR 5.
    var stripped = normalized.replaceAll(
      RegExp(r'\b20\d{2}[-/]\d{1,2}[-/]\d{1,2}\b'),
      ' ',
    );
    stripped = stripped.replaceAll(
      RegExp(
        r'(बैशाख|वैशाख|जेठ|असार|आषाढ|साउन|श्रावण|भदौ|भाद्र|असोज|आश्विन|कात्तिक|कार्तिक|मंसिर|मङ्सिर|पुष|पौष|माघ|फागुन|फाल्गुण|चैत|चैत्र|baisakh|baishakh|jestha|jeth|asar|ashar|shrawan|saun|bhadra|bhadau|ashwin|asoj|kartik|mangsir|poush|push|magh|falgun|fagun|chaitra)\s+\d{1,2}(\s*गते)?',
        caseSensitive: false,
      ),
      ' ',
    );
    stripped = stripped.replaceAll(
      RegExp(r'\b\d{1,2}\s*गते'),
      ' ',
    );
    stripped = stripped.replaceAll(
      RegExp(r'(last|पछिल्लो|अन्तिम)\s+\d+\s*(days|day|दिन)', caseSensitive: false),
      ' ',
    );

    // Strip Nepali postpositions attached to number words if any.
    final wordPaisa = _extractFromTokens(stripped);
    if (wordPaisa != null && wordPaisa > 0) {
      return wordPaisa;
    }

    // Fallback: standalone currency / numeric match (`5k`, `NPR 1,250.50`, `५००`).
    final kMatch = RegExp(
      r'(?:npr|rs\.?|रू|रु\.?)?\s*(\d+(?:\.\d{1,2})?)\s*k\b',
      caseSensitive: false,
    ).firstMatch(stripped);
    if (kMatch != null) {
      final parsed = _decimalStringToScaledInt(kMatch.group(1)!, 100000);
      if (parsed != null && parsed > 0) return parsed;
    }

    final currencyMatch = RegExp(
      r'(?:npr|rs\.?|रू|रु\.?)\s*([\d,]+(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(stripped);
    if (currencyMatch != null) {
      return _decimalStringToScaledInt(
        currencyMatch.group(1)!.replaceAll(',', ''),
        100,
      );
    }

    final numBeforeUnit = RegExp(
      r'([\d,]+(?:\.\d{1,2})?)\s*(?:रुपैयाँ|रुपैया|रूपैयाँ|rupees?|rupee)',
      caseSensitive: false,
    ).firstMatch(stripped);
    if (numBeforeUnit != null) {
      return _decimalStringToScaledInt(
        numBeforeUnit.group(1)!.replaceAll(',', ''),
        100,
      );
    }

    final anyNum = RegExp(r'\b([\d,]+(?:\.\d{1,2})?)\b').firstMatch(stripped);
    if (anyNum != null) {
      return _decimalStringToScaledInt(
        anyNum.group(1)!.replaceAll(',', ''),
        100,
      );
    }

    return null;
  }

  static int? _extractFromTokens(String input) {
    final cleaned = input
        .toLowerCase()
        .replaceAll(RegExp(r'[,।!?()]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return null;

    final tokens = cleaned.split(' ');
    var bestTotalPaisa = 0;
    var currentChunkPaisa = 0;
    var pendingPaisa = 0;
    var hasActive = false;
    var sawMultiplier = false;

    for (final rawTok in tokens) {
      // Strip trailing Nepali suffixes like "को", "मा", "ले" from tokens when needed.
      final tok = rawTok.replaceAll(RegExp(r'(को|मा|ले|लाई|बाट)$'), '');

      final numVal = _parseSimpleNumericOrWord(tok);
      if (numVal != null) {
        pendingPaisa = numVal;
        hasActive = true;
        continue;
      }

      final mult = _multipliers[tok];
      if (mult != null && hasActive) {
        sawMultiplier = true;
        final factor = pendingPaisa > 0 ? pendingPaisa : 100;
        // pendingPaisa is scaled by 100 already; multiplying by mult gives exact paisa for integer rupees!
        final productPaisa = (factor * mult) ~/ 100 * 100 +
            ((factor % 100) * mult);
        if (mult >= 1000) {
          currentChunkPaisa += ((currentChunkPaisa > 0 && pendingPaisa == 0)
                  ? 0
                  : productPaisa);
          if (pendingPaisa == 0 && currentChunkPaisa > 0 && mult >= 1000) {
            currentChunkPaisa = currentChunkPaisa * mult;
          }
          bestTotalPaisa += currentChunkPaisa;
          currentChunkPaisa = 0;
          pendingPaisa = 0;
        } else {
          // 100 (सय)
          currentChunkPaisa += productPaisa;
          pendingPaisa = 0;
        }
        continue;
      }

      if (hasActive) {
        final candidate = bestTotalPaisa + currentChunkPaisa + pendingPaisa;
        if (sawMultiplier && candidate > 0) {
          return candidate;
        }
        bestTotalPaisa = 0;
        currentChunkPaisa = 0;
        pendingPaisa = 0;
        hasActive = false;
        sawMultiplier = false;
      }
    }

    if (hasActive) {
      final candidate = bestTotalPaisa + currentChunkPaisa + pendingPaisa;
      if (sawMultiplier && candidate > 0) {
        return candidate;
      }
      if (candidate > 0 && _containsOnlyWordNumber(tokens)) {
        return candidate;
      }
    }
    if (sawMultiplier && bestTotalPaisa > 0) {
      return bestTotalPaisa;
    }
    return null;
  }

  static bool _containsOnlyWordNumber(List<String> tokens) =>
      tokens.any((t) => _wordNumbers.containsKey(t));

  /// Returns amount scaled by 100 (`paisa`), or null if not a plain number/word.
  static int? _parseSimpleNumericOrWord(String tok) {
    if (tok.isEmpty) return null;
    if (_wordNumbers.containsKey(tok)) {
      return _wordNumbers[tok]! * 100;
    }
    if (RegExp(r'^\d+(?:\.\d{1,2})?$').hasMatch(tok)) {
      return _decimalStringToScaledInt(tok, 100);
    }
    return null;
  }

  static int? _decimalStringToScaledInt(String digits, int scale) {
    final parts = digits.split('.');
    if (parts.length > 2) return null;
    final whole = int.tryParse(parts[0].isEmpty ? '0' : parts[0]);
    if (whole == null) return null;
    var fracNum = 0;
    if (parts.length == 2) {
      final f = parts[1];
      if (!RegExp(r'^\d+$').hasMatch(f)) return null;
      final padded = '${f}00'.substring(0, 2);
      fracNum = int.parse(padded);
      return whole * scale + (fracNum * scale) ~/ 100;
    }
    return whole * scale;
  }

  /// Extracts quantity for sales/purchase commands (e.g. `5 pcs`, `१० वटा`, `2 bags`).
  static int? extractQuantity(String rawInput) {
    final normalized = normalizeNumerals(rawInput);
    final match = RegExp(
      r'\b(\d+)\s*(?:pcs|pc|units?|unit|pieces?|bags?|kg|ltr|box|boxes|वटा|ओटा|पिस|थान|केजी)\b',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (match != null) {
      return int.tryParse(match.group(1)!);
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Bikram Sambat (BS) 2070–2086 <-> Gregorian (AD) Calendar Lookup
  // Anchor: BS 2070-01-01 == AD 2013-04-14
  // ---------------------------------------------------------------------------

  static final DateTime _bs2070StartAd = DateTime(2013, 4, 14);

  static const Map<int, List<int>> _bsMonthDays = {
    2070: [31, 31, 31, 32, 31, 31, 29, 30, 30, 29, 30, 30],
    2071: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
    2072: [31, 32, 31, 32, 31, 30, 30, 29, 30, 29, 30, 30],
    2073: [31, 32, 31, 32, 31, 30, 30, 30, 29, 29, 30, 31],
    2074: [31, 31, 31, 32, 31, 31, 30, 29, 30, 29, 30, 30],
    2075: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
    2076: [31, 32, 31, 32, 31, 30, 30, 30, 29, 29, 30, 30],
    2077: [31, 32, 31, 32, 31, 31, 29, 30, 29, 30, 29, 31],
    2078: [31, 31, 31, 32, 31, 31, 30, 29, 30, 29, 30, 30],
    2079: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
    2080: [31, 32, 31, 32, 31, 30, 30, 30, 29, 29, 30, 30],
    2081: [31, 31, 32, 32, 31, 30, 30, 30, 29, 30, 30, 30],
    2082: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
    2083: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
    2084: [31, 32, 31, 32, 31, 30, 30, 30, 29, 29, 30, 30],
    2085: [31, 32, 31, 32, 31, 31, 29, 30, 29, 30, 30, 30],
    2086: [31, 31, 32, 31, 31, 31, 30, 29, 30, 29, 30, 30],
  };

  static const List<String> bsMonthsEn = [
    'Baisakh',
    'Jestha',
    'Ashadh',
    'Shrawan',
    'Bhadra',
    'Ashwin',
    'Kartik',
    'Mangsir',
    'Poush',
    'Magh',
    'Falgun',
    'Chaitra',
  ];

  static const List<String> bsMonthsNe = [
    'बैशाख',
    'जेठ',
    'असार',
    'साउन',
    'भदौ',
    'असोज',
    'कात्तिक',
    'मंसिर',
    'पुष',
    'माघ',
    'फागुन',
    'चैत',
  ];

  static const Map<String, int> _bsMonthNameToIndex = {
    'बैशाख': 1,
    'वैशाख': 1,
    'baisakh': 1,
    'baishakh': 1,
    'जेठ': 2,
    'जेष्ठ': 2,
    'jestha': 2,
    'jeth': 2,
    'असार': 3,
    'आषाढ': 3,
    'asar': 3,
    'ashadh': 3,
    'ashar': 3,
    'साउन': 4,
    'श्रावण': 4,
    'saun': 4,
    'shrawan': 4,
    'भदौ': 5,
    'भाद्र': 5,
    'bhadau': 5,
    'bhadra': 5,
    'असोज': 6,
    'आश्विन': 6,
    'asoj': 6,
    'ashwin': 6,
    'कात्तिक': 7,
    'कार्तिक': 7,
    'kartik': 7,
    'मंसिर': 8,
    'मङ्सिर': 8,
    'मार्ग': 8,
    'mangsir': 8,
    'पुष': 9,
    'पौष': 9,
    'push': 9,
    'poush': 9,
    'माघ': 10,
    'magh': 10,
    'फागुन': 11,
    'फाल्गुण': 11,
    'falgun': 11,
    'fagun': 11,
    'चैत': 12,
    'चैत्र': 12,
    'chait': 12,
    'chaitra': 12,
  };

  static DateTime? bsToAd(int year, int month, int day) {
    final months = _bsMonthDays[year];
    if (months == null || month < 1 || month > 12) return null;
    if (day < 1 || day > months[month - 1]) return null;

    var offsetDays = 0;
    for (var y = 2070; y < year; y++) {
      final yMonths = _bsMonthDays[y];
      if (yMonths == null) return null;
      offsetDays += yMonths.fold<int>(0, (s, d) => s + d);
    }
    for (var m = 0; m < month - 1; m++) {
      offsetDays += months[m];
    }
    offsetDays += day - 1;

    return _bs2070StartAd.add(Duration(days: offsetDays));
  }

  static ({int year, int month, int day, String nameEn, String nameNe})? adToBs(
    DateTime ad,
  ) {
    final norm = DateTime(ad.year, ad.month, ad.day);
    var remaining = norm.difference(_bs2070StartAd).inDays;
    if (remaining < 0) return null;

    for (var y = 2070; y <= 2086; y++) {
      final months = _bsMonthDays[y]!;
      final yTotal = months.fold<int>(0, (s, d) => s + d);
      if (remaining < yTotal) {
        for (var m = 0; m < 12; m++) {
          if (remaining < months[m]) {
            return (
              year: y,
              month: m + 1,
              day: remaining + 1,
              nameEn: bsMonthsEn[m],
              nameNe: bsMonthsNe[m],
            );
          }
          remaining -= months[m];
        }
      }
      remaining -= yTotal;
    }
    return null;
  }

  static String formatBs(DateTime ad) {
    final bs = adToBs(ad);
    if (bs == null) return '';
    return '${bs.nameEn} ${bs.day}, ${bs.year} BS';
  }

  /// Extracts a single target transaction date or reporting [DateRangeFilter]
  /// from Nepali or English natural language.
  static ({
    DateTime date,
    DateRangeFilter? dateRange,
    bool isUncertain,
    String? bsLabel,
  }) extractDateInfo(String rawInput, {DateTime? now}) {
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day, 12);
    final norm = normalizeNumerals(rawInput).toLowerCase();

    // Explicit Bikram Sambat named month ("माघ ५ गते", "२०८३ माघ ५", "Magh 5")
    final bsMatch = RegExp(
      r'(?:(\d{4})\s+)?(बैशाख|वैशाख|जेठ|जेष्ठ|असार|आषाढ|साउन|श्रावण|भदौ|भाद्र|असोज|आश्विन|कात्तिक|कार्तिक|मंसिर|मङ्सिर|पुष|पौष|माघ|फागुन|फाल्गुण|चैत|चैत्र|baisakh|baishakh|jestha|jeth|asar|ashadh|ashar|saun|shrawan|bhadau|bhadra|asoj|ashwin|kartik|mangsir|push|poush|magh|falgun|fagun|chaitra|chait)\s+(\d{1,2})(?:\s*(?:गते|,\s*(\d{4})))?',
      caseSensitive: false,
    ).firstMatch(norm);

    if (bsMatch != null) {
      final yearBefore = int.tryParse(bsMatch.group(1) ?? '');
      final monthName = bsMatch.group(2)!;
      final day = int.tryParse(bsMatch.group(3) ?? '') ?? 0;
      final yearAfter = int.tryParse(bsMatch.group(4) ?? '');
      final currentBs = adToBs(today);
      final explicitYear = yearBefore ?? yearAfter;
      final targetYear = explicitYear ?? (currentBs?.year ?? 2083);
      final monthNum = _bsMonthNameToIndex[monthName];
      if (monthNum != null) {
        final ad = bsToAd(targetYear, monthNum, day);
        if (ad != null) {
          final bsLabel = formatBs(ad);
          return (
            date: DateTime(ad.year, ad.month, ad.day, 12),
            dateRange: DateRangeFilter.fromPreset(
              DatePeriodPreset.custom,
              customStart: ad,
              customEnd: ad,
            ),
            isUncertain: explicitYear == null,
            bsLabel: bsLabel,
          );
        }
      }
      return (
        date: today,
        dateRange: null,
        isUncertain: true,
        bsLabel: null,
      );
    }

    // Numeric ISO / BS-AD date like `2083-09-07` or `2026-12-21`
    final isoMatch =
        RegExp(r'\b(20\d{2})[-/](\d{1,2})[-/](\d{1,2})\b').firstMatch(norm);
    if (isoMatch != null) {
      final y = int.parse(isoMatch.group(1)!);
      final m = int.parse(isoMatch.group(2)!);
      final d = int.parse(isoMatch.group(3)!);
      if (y >= 2070) {
        final ad = bsToAd(y, m, d);
        if (ad != null) {
          return (
            date: DateTime(ad.year, ad.month, ad.day, 12),
            dateRange: DateRangeFilter.fromPreset(
              DatePeriodPreset.custom,
              customStart: ad,
              customEnd: ad,
            ),
            isUncertain: false,
            bsLabel: formatBs(ad),
          );
        }
        return (date: today, dateRange: null, isUncertain: true, bsLabel: null);
      } else {
        final ad = DateTime(y, m, d, 12);
        return (
          date: ad,
          dateRange: DateRangeFilter.fromPreset(
            DatePeriodPreset.custom,
            customStart: ad,
            customEnd: ad,
          ),
          isUncertain: false,
          bsLabel: formatBs(ad),
        );
      }
    }

    // Last N days ("last 30 days", "पछिल्लो ३० दिन")
    final lastDays = RegExp(
      r'(?:last|past|पछिल्लो|विगत)\s+(\d+)\s*(?:days|day|दिन)',
      caseSensitive: false,
    ).firstMatch(norm);
    if (lastDays != null) {
      final n = (int.tryParse(lastDays.group(1)!) ?? 30).clamp(1, 3650);
      final start = today.subtract(Duration(days: n - 1));
      return (
        date: today,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: start,
          customEnd: today,
        ),
        isUncertain: false,
        bsLabel: null,
      );
    }

    if (norm.contains('अस्ति') || norm.contains('day before yesterday')) {
      final d = today.subtract(const Duration(days: 2));
      return (
        date: d,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: d,
          customEnd: d,
        ),
        isUncertain: false,
        bsLabel: formatBs(d),
      );
    }

    if (norm.contains('हिजो') ||
        norm.contains('hijo') ||
        norm.contains('yesterday')) {
      final d = today.subtract(const Duration(days: 1));
      return (
        date: d,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: d,
          customEnd: d,
        ),
        isUncertain: false,
        bsLabel: formatBs(d),
      );
    }

    if (norm.contains('भोलि') ||
        norm.contains('bholi') ||
        norm.contains('tomorrow')) {
      final d = today.add(const Duration(days: 1));
      return (
        date: d,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: d,
          customEnd: d,
        ),
        isUncertain: false,
        bsLabel: formatBs(d),
      );
    }

    if (norm.contains('गएको हप्ता') || norm.contains('last week')) {
      final thisWeekStart = DateRangeFilter.fromPreset(
        DatePeriodPreset.thisWeek,
        now: ref,
      ).startInclusive.toLocal();
      final lastStart = thisWeekStart.subtract(const Duration(days: 7));
      final lastEnd = thisWeekStart.subtract(const Duration(days: 1));
      return (
        date: lastEnd,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: lastStart,
          customEnd: lastEnd,
        ),
        isUncertain: false,
        bsLabel: null,
      );
    }

    if (norm.contains('यो हप्ता') || norm.contains('this week')) {
      return (
        date: today,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.thisWeek,
          now: ref,
        ),
        isUncertain: false,
        bsLabel: null,
      );
    }

    if (norm.contains('गएको महिना') ||
        norm.contains('गत महिना') ||
        norm.contains('last month')) {
      final prevMonthEnd = DateTime(ref.year, ref.month, 0);
      final prevMonthStart = DateTime(prevMonthEnd.year, prevMonthEnd.month, 1);
      return (
        date: prevMonthEnd,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.custom,
          customStart: prevMonthStart,
          customEnd: prevMonthEnd,
        ),
        isUncertain: false,
        bsLabel: null,
      );
    }

    if (norm.contains('यो वर्ष') ||
        norm.contains('यो साल') ||
        norm.contains('this year')) {
      return (
        date: today,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.thisYear,
          now: ref,
        ),
        isUncertain: false,
        bsLabel: null,
      );
    }

    if (norm.contains('यो महिना') || norm.contains('this month')) {
      return (
        date: today,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.thisMonth,
          now: ref,
        ),
        isUncertain: false,
        bsLabel: formatBs(today),
      );
    }

    if (norm.contains('आज') || norm.contains('aaja') || norm.contains('today')) {
      return (
        date: today,
        dateRange: DateRangeFilter.fromPreset(
          DatePeriodPreset.today,
          now: ref,
        ),
        isUncertain: false,
        bsLabel: formatBs(today),
      );
    }

    // Default to today without forcing a dateRange filter unless query needs one.
    return (
      date: today,
      dateRange: null,
      isUncertain: false,
      bsLabel: formatBs(today),
    );
  }
}
