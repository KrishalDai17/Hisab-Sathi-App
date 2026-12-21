import 'package:flutter/services.dart';

class TtsCapabilities {
  const TtsCapabilities({
    required this.ready,
    required this.nepaliSupported,
    required this.englishSupported,
    required this.availableLocales,
  });

  final bool ready;
  final bool nepaliSupported;
  final bool englishSupported;
  final List<String> availableLocales;
}

class TtsSpeakResult {
  const TtsSpeakResult({required this.spoken, this.reason, this.locale});

  final bool spoken;
  final String? reason;
  final String? locale;
}

/// Provider abstraction for Text-to-Speech so native Android/iOS TTS or
/// future cloud neural TTS can be swapped without modifying callers.
abstract interface class TextToSpeechService {
  bool get isEnabled;
  double get speechRate;

  void setEnabled(bool enabled);

  Future<void> setSpeechRate(double rate);

  Future<TtsCapabilities> checkVoiceSupport();

  Future<TtsSpeakResult> speak(
    String text, {
    required bool isNepali,
  });

  Future<void> stop();
}

/// Native platform-channel TTS bridge (`com.hisabsathi.hisab_sathi/tts`).
/// Accurately inspects device TTS voice packs for `ne-NP` vs `en-US` and fails
/// gracefully without claiming Nepali speech is supported if the device lacks it.
class MethodChannelTextToSpeechService implements TextToSpeechService {
  MethodChannelTextToSpeechService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.hisabsathi.hisab_sathi/tts');

  final MethodChannel _channel;
  bool _enabled = true;
  double _speechRate = 0.95;

  @override
  bool get isEnabled => _enabled;

  @override
  double get speechRate => _speechRate;

  @override
  void setEnabled(bool enabled) {
    _enabled = enabled;
    if (!enabled) {
      stop();
    }
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    _speechRate = rate.clamp(0.5, 1.5);
    try {
      await _channel.invokeMethod('setSpeechRate', {'rate': _speechRate});
    } on MissingPluginException {
      // Headless / desktop / test runtime: silently ignored.
    } catch (_) {}
  }

  @override
  Future<TtsCapabilities> checkVoiceSupport() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getVoicesInfo');
      if (raw == null) {
        return const TtsCapabilities(
          ready: false,
          nepaliSupported: false,
          englishSupported: false,
          availableLocales: [],
        );
      }
      final localesRaw = (raw['locales'] as List<dynamic>?) ?? const [];
      return TtsCapabilities(
        ready: raw['ready'] == true,
        nepaliSupported: raw['nepaliSupported'] == true,
        englishSupported: raw['englishSupported'] == true,
        availableLocales: localesRaw.map((e) => e.toString()).toList(),
      );
    } on MissingPluginException {
      return const TtsCapabilities(
        ready: false,
        nepaliSupported: false,
        englishSupported: false,
        availableLocales: [],
      );
    } catch (_) {
      return const TtsCapabilities(
        ready: false,
        nepaliSupported: false,
        englishSupported: false,
        availableLocales: [],
      );
    }
  }

  @override
  Future<TtsSpeakResult> speak(
    String text, {
    required bool isNepali,
  }) async {
    if (!_enabled || text.trim().isEmpty) {
      return const TtsSpeakResult(spoken: false, reason: 'disabled');
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('speak', {
        'text': text,
        'language': isNepali ? 'ne-NP' : 'en-US',
      });
      if (raw == null) {
        return const TtsSpeakResult(spoken: false, reason: 'unavailable');
      }
      return TtsSpeakResult(
        spoken: raw['spoken'] == true,
        reason: raw['reason']?.toString(),
        locale: raw['locale']?.toString(),
      );
    } on MissingPluginException {
      return const TtsSpeakResult(
        spoken: false,
        reason: 'platform_tts_unavailable',
      );
    } catch (e) {
      return TtsSpeakResult(spoken: false, reason: e.toString());
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } on MissingPluginException {
      // Ignore in test/headless runtimes.
    } catch (_) {}
  }
}
