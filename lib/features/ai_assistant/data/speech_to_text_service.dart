import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

enum SttPermissionState {
  granted,
  denied,
  permanentlyDenied,
  unavailable,
}

class SttCapabilities {
  const SttCapabilities({
    required this.isAvailable,
    required this.nepaliLocaleId,
    required this.englishLocaleId,
    required this.availableLocaleIds,
    this.unavailableReason,
  });

  final bool isAvailable;
  final String? nepaliLocaleId;
  final String? englishLocaleId;
  final List<String> availableLocaleIds;
  final String? unavailableReason;

  bool get supportsNepali => nepaliLocaleId != null;
  bool get supportsEnglish => englishLocaleId != null;
}

class SttResultEvent {
  const SttResultEvent({
    required this.recognizedWords,
    required this.isFinal,
    required this.confidence,
  });

  final String recognizedWords;
  final bool isFinal;
  final double confidence;
}

/// Provider-agnostic speech recognition abstraction so device STT, Whisper, or
/// cloud ASR backends can be swapped without modifying UI or AI logic.
abstract interface class SpeechToTextService {
  Future<SttPermissionState> requestMicrophonePermission();

  Future<bool> openSystemSettings();

  Future<SttCapabilities> initialize();

  Future<void> startListening({
    required String localeId,
    required void Function(SttResultEvent event) onResult,
    required void Function(String message) onError,
    void Function(double level)? onSoundLevel,
    void Function(String status)? onStatus,
  });

  Future<void> stopListening();

  Future<void> cancelListening();
}

/// Device-native Speech-to-Text implementation using `speech_to_text` +
/// `permission_handler`. Raw audio is processed by the OS speech recognizer and
/// never retained by Hisab Sathi.
class DeviceSpeechToTextService implements SpeechToTextService {
  DeviceSpeechToTextService({stt.SpeechToText? engine})
      : _speech = engine ?? stt.SpeechToText();

  final stt.SpeechToText _speech;
  bool _initialized = false;
  void Function(String message)? _activeErrorCallback;
  void Function(String status)? _activeStatusCallback;

  @override
  Future<SttPermissionState> requestMicrophonePermission() async {
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (status.isGranted || status.isLimited) {
        return SttPermissionState.granted;
      }
      if (status.isPermanentlyDenied || status.isRestricted) {
        return SttPermissionState.permanentlyDenied;
      }
      return SttPermissionState.denied;
    } on MissingPluginException {
      return SttPermissionState.unavailable;
    } catch (_) {
      return SttPermissionState.unavailable;
    }
  }

  @override
  Future<bool> openSystemSettings() async {
    try {
      return await openAppSettings();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<SttCapabilities> initialize() async {
    try {
      final ok = await _speech.initialize(
        onError: (err) =>
            _activeErrorCallback?.call(_friendlyError(err.errorMsg)),
        onStatus: (status) => _activeStatusCallback?.call(status),
      );
      _initialized = ok;
      if (!ok) {
        return const SttCapabilities(
          isAvailable: false,
          nepaliLocaleId: null,
          englishLocaleId: null,
          availableLocaleIds: [],
          unavailableReason:
              'Speech recognition service is not available on this device. You can type commands instead.',
        );
      }

      final locales = await _speech.locales();
      final ids = locales.map((l) => l.localeId).toList();
      final nepali = _findMatchingLocale(ids, ['ne_NP', 'ne-NP', 'ne']);
      final english = _findMatchingLocale(
        ids,
        ['en_IN', 'en-IN', 'en_NP', 'en_US', 'en-US', 'en_GB', 'en'],
      );

      return SttCapabilities(
        isAvailable: true,
        nepaliLocaleId: nepali,
        englishLocaleId: english ?? 'en_US',
        availableLocaleIds: ids,
      );
    } on MissingPluginException {
      return const SttCapabilities(
        isAvailable: false,
        nepaliLocaleId: null,
        englishLocaleId: null,
        availableLocaleIds: [],
        unavailableReason:
            'Speech plugin unavailable on this platform/runtime. Type commands below.',
      );
    } catch (e) {
      return SttCapabilities(
        isAvailable: false,
        nepaliLocaleId: null,
        englishLocaleId: null,
        availableLocaleIds: const [],
        unavailableReason: 'Could not initialize speech recognizer: $e',
      );
    }
  }

  @override
  Future<void> startListening({
    required String localeId,
    required void Function(SttResultEvent event) onResult,
    required void Function(String message) onError,
    void Function(double level)? onSoundLevel,
    void Function(String status)? onStatus,
  }) async {
    _activeErrorCallback = onError;
    _activeStatusCallback = onStatus;

    if (!_initialized) {
      final caps = await initialize();
      if (!caps.isAvailable) {
        onError(
          caps.unavailableReason ??
              'Speech recognition is unavailable. Please type instead.',
        );
        return;
      }
    }

    try {
      await _speech.listen(
        localeId: localeId,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 4),
        onResult: (res) => onResult(
          SttResultEvent(
            recognizedWords: res.recognizedWords,
            isFinal: res.finalResult,
            confidence: res.hasConfidenceRating ? res.confidence : 0.85,
          ),
        ),
        onSoundLevelChange: onSoundLevel,
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: false,
        ),
      );
    } catch (e) {
      onError('Voice input failed to start: $e');
    }
  }

  @override
  Future<void> stopListening() async {
    try {
      if (_speech.isListening) {
        await _speech.stop();
      }
    } catch (_) {}
  }

  @override
  Future<void> cancelListening() async {
    try {
      await _speech.cancel();
    } catch (_) {}
  }

  static String? _findMatchingLocale(
    List<String> available,
    List<String> preferred,
  ) {
    final lowerMap = {for (final l in available) l.toLowerCase(): l};
    for (final p in preferred) {
      final exact = lowerMap[p.toLowerCase()];
      if (exact != null) return exact;
    }
    for (final p in preferred) {
      final prefix = p.split(RegExp('[-_]')).first.toLowerCase();
      for (final a in available) {
        if (a.toLowerCase().startsWith(prefix)) return a;
      }
    }
    return null;
  }

  static String _friendlyError(String raw) {
    final code = raw.toLowerCase();
    if (code.contains('network')) {
      return 'Network required for online speech recognition. Try offline typing or check connection.';
    }
    if (code.contains('language')) {
      return 'Selected voice language is not installed on this device. Switch language or type instead.';
    }
    if (code.contains('no_match') || code.contains('timeout')) {
      return 'Could not hear clearly. Please speak again closer to the mic or type your message.';
    }
    if (code.contains('permission')) {
      return 'Microphone permission denied. Enable microphone access in settings.';
    }
    if (code.contains('audio')) {
      return 'Microphone is busy or audio input failed. Please retry.';
    }
    return 'Speech recognition error ($raw). You can type manually anytime.';
  }
}
