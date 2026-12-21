/// Exact integer-paisa currency formatting for Nepalese Rupees (NPR).
///
/// Money is always represented as integer `paisa` (1 NPR = 100 paisa) so
/// calculations never suffer from IEEE-754 floating-point rounding drift.
abstract final class NprFormatter {
  /// Formats [amountPaisa] using South Asian / Nepali lakh-crore grouping.
  ///
  /// Example: `12545000` paisa -> `"रू 1,25,450"`.
  /// When [includePaisaIfZero] is true or when paisa != 0, decimals are shown.
  static String format(
    int amountPaisa, {
    String symbol = 'रू',
    bool showSymbol = true,
    bool showSign = false,
    bool includePaisaIfZero = false,
  }) {
    final isNegative = amountPaisa < 0;
    final absPaisa = amountPaisa.abs();
    final rupees = absPaisa ~/ 100;
    final paisa = absPaisa % 100;

    final groupedRupees = _groupNepaliDigits(rupees.toString());
    final paisaPart = (paisa != 0 || includePaisaIfZero)
        ? '.${paisa.toString().padLeft(2, '0')}'
        : '';

    final signPrefix = isNegative
        ? '- '
        : (showSign && amountPaisa > 0 ? '+ ' : '');
    final symbolPrefix = showSymbol ? '$symbol ' : '';

    return '$signPrefix$symbolPrefix$groupedRupees$paisaPart';
  }

  static String _groupNepaliDigits(String digits) {
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    var remaining = digits.substring(0, digits.length - 3);
    final groups = <String>[];

    while (remaining.length > 2) {
      groups.insert(0, remaining.substring(remaining.length - 2));
      remaining = remaining.substring(0, remaining.length - 2);
    }
    if (remaining.isNotEmpty) {
      groups.insert(0, remaining);
    }
    return '${groups.join(',')},$lastThree';
  }

  /// Parses a user-entered NPR string (e.g. `"1,250.50"` or `"5000"`) into
  /// exact integer paisa without IEEE-754 floating-point arithmetic.
  static int? parsePaisa(String raw) {
    final cleaned = raw.trim().replaceAll(',', '').replaceAll(' ', '');
    if (cleaned.isEmpty) return null;
    if (cleaned.startsWith('-')) return null;
    final parts = cleaned.split('.');
    if (parts.length > 2) return null;
    final rupeesPart = parts[0].isEmpty ? '0' : parts[0];
    final rupees = int.tryParse(rupeesPart);
    if (rupees == null) return null;
    var paisa = 0;
    if (parts.length == 2) {
      final frac = parts[1];
      if (!RegExp(r'^\d*$').hasMatch(frac)) return null;
      final padded = '${frac}00'.substring(0, 2);
      paisa = int.parse(padded);
    }
    return rupees * 100 + paisa;
  }
}
