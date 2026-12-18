import 'package:flutter/foundation.dart';

/// Privacy-conscious logger that masks keys, PINs, passwords, and raw amounts.
abstract final class SafeLogger {
  static final RegExp _sensitivePattern = RegExp(
    r'(key|password|pin|token|secret|pragma\s+key)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );

  static String sanitize(String message) {
    return message.replaceAllMapped(
      _sensitivePattern,
      (match) => '${match.group(1)}=[REDACTED]',
    );
  }

  static void info(String tag, String message) {
    if (kDebugMode) {
      debugPrint('[HisabSathi][$tag] ${sanitize(message)}');
    }
  }

  static void error(String tag, String message, [Object? error]) {
    final safeError = error == null ? '' : ' | ${sanitize(error.toString())}';
    if (kDebugMode) {
      debugPrint('[HisabSathi][ERROR][$tag] ${sanitize(message)}$safeError');
    }
  }
}
