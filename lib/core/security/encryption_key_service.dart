import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../constants/app_constants.dart';
import '../errors/app_exception.dart';

/// Abstraction over platform-backed secret storage so unit tests can inject
/// an isolated in-memory store without requiring native MethodChannels.
abstract interface class KeyValueSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Production secret store backed by Android Keystore / iOS Keychain.
class FlutterSecureSecretStore implements KeyValueSecretStore {
  FlutterSecureSecretStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory secret store strictly for automated tests.
class InMemorySecretStore implements KeyValueSecretStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}

/// Manages the 256-bit SQLCipher raw encryption key inside secure device storage.
///
/// Keys are generated with `Random.secure()` on first launch and are never
/// hardcoded or logged.
class EncryptionKeyService {
  EncryptionKeyService({required KeyValueSecretStore secretStore})
      : _secretStore = secretStore;

  final KeyValueSecretStore _secretStore;
  static final RegExp _hex64 = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Returns the existing 64-character hex key (32 bytes / 256 bits) or
  /// generates and persists a new cryptographically random key.
  Future<String> getOrCreateDatabaseKeyHex() async {
    try {
      final existing = await _secretStore.read(AppConstants.dbKeyStorageKey);
      if (existing != null && _hex64.hasMatch(existing)) {
        return existing;
      }
      final generated = generateRandom256BitHex();
      await _secretStore.write(AppConstants.dbKeyStorageKey, generated);
      return generated;
    } catch (e) {
      throw DatabaseSecurityException(
        'Failed to access secure storage for database key.',
        cause: e,
      );
    }
  }

  /// Replaces the stored key (used when restoring or rotating keys).
  Future<void> storeDatabaseKeyHex(String hexKey) async {
    if (!_hex64.hasMatch(hexKey)) {
      throw const DatabaseSecurityException(
        'Database key must be a 64-character hexadecimal 256-bit key.',
      );
    }
    await _secretStore.write(AppConstants.dbKeyStorageKey, hexKey);
  }

  /// Builds the SQLCipher PRAGMA raw key literal (`x'<64-hex>'`).
  static String formatRawPragmaKey(String hexKey) {
    if (!_hex64.hasMatch(hexKey)) {
      throw const DatabaseSecurityException('Invalid 256-bit hex key format.');
    }
    return "x'$hexKey'";
  }

  static String generateRandom256BitHex() {
    final rng = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 32; i++) {
      buffer.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
