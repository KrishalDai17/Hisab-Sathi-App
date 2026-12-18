import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import '../constants/app_constants.dart';
import '../errors/app_exception.dart';
import 'encryption_key_service.dart';

/// Local app-lock PIN service storing only a salted SHA-256 hash in secure storage.
///
/// Passwords and PINs are never persisted in plain text.
class AppLockService {
  AppLockService({required KeyValueSecretStore secretStore})
      : _secretStore = secretStore;

  final KeyValueSecretStore _secretStore;

  Future<bool> isAppLockEnabled() async {
    final hash = await _secretStore.read(AppConstants.appLockPinHashKey);
    return hash != null && hash.isNotEmpty;
  }

  Future<void> setPin(String pin) async {
    final trimmed = pin.trim();
    if (trimmed.length < 4 || trimmed.length > 8) {
      throw const ValidationException('App Lock PIN must be 4 to 8 digits.');
    }
    final salt = _generateSalt();
    final digest = _hashPin(trimmed, salt);
    await _secretStore.write(AppConstants.appLockSaltKey, salt);
    await _secretStore.write(AppConstants.appLockPinHashKey, digest);
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _secretStore.read(AppConstants.appLockSaltKey);
    final storedHash = await _secretStore.read(AppConstants.appLockPinHashKey);
    if (salt == null || storedHash == null) return false;
    final candidateHash = _hashPin(pin.trim(), salt);
    return _constantTimeEquals(storedHash, candidateHash);
  }

  Future<void> disablePin() async {
    await _secretStore.delete(AppConstants.appLockPinHashKey);
    await _secretStore.delete(AppConstants.appLockSaltKey);
  }

  String _generateSalt() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes);
  }

  String _hashPin(String pin, String salt) {
    final payload = utf8.encode('$salt:$pin');
    return sha256.convert(payload).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
