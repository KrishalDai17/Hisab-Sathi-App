import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../domain/cloud_sync_models.dart';

/// Environment configuration injected via `--dart-define`:
/// `--dart-define=SUPABASE_URL=https://your-project.supabase.co`
/// `--dart-define=SUPABASE_ANON_KEY=your-anon-key`
///
/// Service-role keys are NEVER embedded or permitted in mobile client code.
class SupabaseConfig {
  const SupabaseConfig({
    required this.url,
    required this.anonKey,
    this.isOAuthConfigured = false,
  });

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
        url: String.fromEnvironment('SUPABASE_URL'),
        anonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
        isOAuthConfigured:
            bool.fromEnvironment('SUPABASE_OAUTH_ENABLED', defaultValue: false),
      );

  final String url;
  final String anonKey;
  final bool isOAuthConfigured;

  bool get isConfigured =>
      url.trim().startsWith('https://') && anonKey.trim().isNotEmpty;

  Uri endpoint(String path, [Map<String, String>? query]) {
    final base = Uri.parse(url.trim().replaceAll(RegExp(r'/$'), ''));
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return base.replace(
      path: '${base.path}$normalizedPath',
      queryParameters: query,
    );
  }
}

/// Transport abstraction over Supabase Auth, PostgREST, RPC, and Private Storage.
/// Allows both production HTTPS calls (`HttpSupabaseGateway`) and deterministic
/// multi-user RLS tests without embedding live secrets.
abstract interface class SupabaseGateway {
  bool get isConfigured;
  bool get isOAuthConfigured;

  Future<CloudSessionModel> signUp({
    required String email,
    required String password,
    required String fullName,
    String? preferredLanguage,
  });

  Future<CloudSessionModel> signInWithPassword({
    required String email,
    required String password,
  });

  Future<CloudSessionModel> refreshSession({required String refreshToken});

  Future<void> resendVerificationEmail({required String email});

  Future<void> sendPasswordResetEmail({required String email});

  Future<void> updatePassword({
    required String accessToken,
    required String newPassword,
  });

  Future<void> signOut({required String accessToken});

  Future<List<Map<String, dynamic>>> selectRows({
    required String accessToken,
    required String table,
    required Map<String, String> filters,
    String? orderBy,
    int limit = 200,
    int offset = 0,
  });

  Future<Map<String, dynamic>> upsertRow({
    required String accessToken,
    required String table,
    required Map<String, dynamic> row,
    String? onConflict,
  });

  Future<Map<String, dynamic>?> updateRow({
    required String accessToken,
    required String table,
    required Map<String, String> matchFilters,
    required Map<String, dynamic> values,
  });

  Future<dynamic> callRpc({
    required String accessToken,
    required String functionName,
    required Map<String, dynamic> params,
  });

  Future<void> uploadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
    required Uint8List bytes,
    required String mimeType,
  });

  Future<Uint8List> downloadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  });

  Future<void> deletePrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  });
}

class HttpSupabaseGateway implements SupabaseGateway {
  HttpSupabaseGateway({
    required this.config,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final SupabaseConfig config;
  final http.Client _client;

  @override
  bool get isConfigured => config.isConfigured;

  @override
  bool get isOAuthConfigured => config.isOAuthConfigured;

  Map<String, String> _baseHeaders({String? accessToken}) => {
        'apikey': config.anonKey,
        'Content-Type': 'application/json',
        if (accessToken != null && accessToken.isNotEmpty)
          'Authorization': 'Bearer $accessToken',
      };

  void _ensureConfigured() {
    if (!isConfigured) {
      throw const SupabaseException(
        'Supabase cloud configuration is missing (set SUPABASE_URL and SUPABASE_ANON_KEY).',
        statusCode: 0,
      );
    }
  }

  @override
  Future<CloudSessionModel> signUp({
    required String email,
    required String password,
    required String fullName,
    String? preferredLanguage,
  }) async {
    _ensureConfigured();
    final res = await _postJson(
      config.endpoint('/auth/v1/signup'),
      headers: _baseHeaders(),
      body: {
        'email': email.trim(),
        'password': password,
        'data': {
          'full_name': fullName.trim(),
          'preferred_language': preferredLanguage ?? 'en',
        },
      },
    );
    return _parseAuthSession(res, fallbackEmail: email.trim(), fallbackName: fullName);
  }

  @override
  Future<CloudSessionModel> signInWithPassword({
    required String email,
    required String password,
  }) async {
    _ensureConfigured();
    final res = await _postJson(
      config.endpoint('/auth/v1/token', {'grant_type': 'password'}),
      headers: _baseHeaders(),
      body: {
        'email': email.trim(),
        'password': password,
      },
    );
    return _parseAuthSession(res, fallbackEmail: email.trim(), fallbackName: 'User');
  }

  @override
  Future<CloudSessionModel> refreshSession({required String refreshToken}) async {
    _ensureConfigured();
    final res = await _postJson(
      config.endpoint('/auth/v1/token', {'grant_type': 'refresh_token'}),
      headers: _baseHeaders(),
      body: {'refresh_token': refreshToken},
    );
    return _parseAuthSession(res, fallbackEmail: '', fallbackName: 'User');
  }

  @override
  Future<void> resendVerificationEmail({required String email}) async {
    _ensureConfigured();
    await _postJson(
      config.endpoint('/auth/v1/resend'),
      headers: _baseHeaders(),
      body: {'type': 'signup', 'email': email.trim()},
    );
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    _ensureConfigured();
    await _postJson(
      config.endpoint('/auth/v1/recover'),
      headers: _baseHeaders(),
      body: {'email': email.trim()},
    );
  }

  @override
  Future<void> updatePassword({
    required String accessToken,
    required String newPassword,
  }) async {
    _ensureConfigured();
    final res = await _client
        .put(
          config.endpoint('/auth/v1/user'),
          headers: _baseHeaders(accessToken: accessToken),
          body: jsonEncode({'password': newPassword}),
        )
        .timeout(const Duration(seconds: 12));
    _throwIfHttpError(res);
  }

  @override
  Future<void> signOut({required String accessToken}) async {
    if (!isConfigured || accessToken.isEmpty) return;
    try {
      await _client
          .post(
            config.endpoint('/auth/v1/logout'),
            headers: _baseHeaders(accessToken: accessToken),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Clear local session cleanly even if offline during logout.
    }
  }

  @override
  Future<List<Map<String, dynamic>>> selectRows({
    required String accessToken,
    required String table,
    required Map<String, String> filters,
    String? orderBy,
    int limit = 200,
    int offset = 0,
  }) async {
    _ensureConfigured();
    final qp = <String, String>{
      'select': '*',
      'limit': '$limit',
      'offset': '$offset',
      ...filters,
      if (orderBy != null) 'order': orderBy,
    };
    final res = await _client
        .get(
          config.endpoint('/rest/v1/$table', qp),
          headers: _baseHeaders(accessToken: accessToken),
        )
        .timeout(const Duration(seconds: 15));
    _throwIfHttpError(res);
    final decoded = jsonDecode(res.body);
    if (decoded is List) {
      return decoded.whereType<Map<String, dynamic>>().toList();
    }
    return const [];
  }

  @override
  Future<Map<String, dynamic>> upsertRow({
    required String accessToken,
    required String table,
    required Map<String, dynamic> row,
    String? onConflict,
  }) async {
    _ensureConfigured();
    final qp = onConflict != null ? {'on_conflict': onConflict} : null;
    final res = await _client
        .post(
          config.endpoint('/rest/v1/$table', qp),
          headers: {
            ..._baseHeaders(accessToken: accessToken),
            'Prefer': 'resolution=merge-duplicates,return=representation',
          },
          body: jsonEncode(row),
        )
        .timeout(const Duration(seconds: 15));
    _throwIfHttpError(res);
    final decoded = jsonDecode(res.body);
    if (decoded is List && decoded.isNotEmpty) {
      return Map<String, dynamic>.from(decoded.first as Map);
    }
    return row;
  }

  @override
  Future<Map<String, dynamic>?> updateRow({
    required String accessToken,
    required String table,
    required Map<String, String> matchFilters,
    required Map<String, dynamic> values,
  }) async {
    _ensureConfigured();
    final res = await _client
        .patch(
          config.endpoint('/rest/v1/$table', matchFilters),
          headers: {
            ..._baseHeaders(accessToken: accessToken),
            'Prefer': 'return=representation',
          },
          body: jsonEncode(values),
        )
        .timeout(const Duration(seconds: 15));
    _throwIfHttpError(res);
    final decoded = jsonDecode(res.body);
    if (decoded is List && decoded.isNotEmpty) {
      return Map<String, dynamic>.from(decoded.first as Map);
    }
    return null;
  }

  @override
  Future<dynamic> callRpc({
    required String accessToken,
    required String functionName,
    required Map<String, dynamic> params,
  }) async {
    _ensureConfigured();
    final res = await _client
        .post(
          config.endpoint('/rest/v1/rpc/$functionName'),
          headers: _baseHeaders(accessToken: accessToken),
          body: jsonEncode(params),
        )
        .timeout(const Duration(seconds: 15));
    _throwIfHttpError(res);
    return res.body.isEmpty ? null : jsonDecode(res.body);
  }

  @override
  Future<void> uploadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    _ensureConfigured();
    final res = await _client
        .post(
          config.endpoint('/storage/v1/object/$bucket/$objectPath'),
          headers: {
            'apikey': config.anonKey,
            'Authorization': 'Bearer $accessToken',
            'Content-Type': mimeType,
            'x-upsert': 'true',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    _throwIfHttpError(res);
  }

  @override
  Future<Uint8List> downloadPrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  }) async {
    _ensureConfigured();
    final res = await _client
        .get(
          config.endpoint('/storage/v1/object/$bucket/$objectPath'),
          headers: {
            'apikey': config.anonKey,
            'Authorization': 'Bearer $accessToken',
          },
        )
        .timeout(const Duration(seconds: 30));
    _throwIfHttpError(res);
    return res.bodyBytes;
  }

  @override
  Future<void> deletePrivateStorageObject({
    required String accessToken,
    required String bucket,
    required String objectPath,
  }) async {
    _ensureConfigured();
    final res = await _client
        .delete(
          config.endpoint('/storage/v1/object/$bucket/$objectPath'),
          headers: {
            'apikey': config.anonKey,
            'Authorization': 'Bearer $accessToken',
          },
        )
        .timeout(const Duration(seconds: 15));
    _throwIfHttpError(res);
  }

  Future<Map<String, dynamic>> _postJson(
    Uri uri, {
    required Map<String, String> headers,
    required Map<String, dynamic> body,
  }) async {
    final res = await _client
        .post(uri, headers: headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 12));
    _throwIfHttpError(res);
    if (res.body.isEmpty) return const {};
    return Map<String, dynamic>.from(jsonDecode(res.body) as Map);
  }

  void _throwIfHttpError(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    var msg = 'Cloud request failed (${res.statusCode})';
    String? code;
    try {
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      msg = (map['msg'] ??
              map['message'] ??
              map['error_description'] ??
              map['error'] ??
              msg)
          .toString();
      code = map['code']?.toString();
    } catch (_) {}
    throw SupabaseException(msg, statusCode: res.statusCode, code: code);
  }

  CloudSessionModel _parseAuthSession(
    Map<String, dynamic> res, {
    required String fallbackEmail,
    required String fallbackName,
  }) {
    final user = (res['user'] as Map?)?.cast<String, dynamic>() ?? const {};
    final meta = (user['user_metadata'] as Map?)?.cast<String, dynamic>() ??
        const {};
    final authId = (user['id'] as String?) ?? '';
    final accessToken = (res['access_token'] as String?) ?? '';
    final refreshToken = (res['refresh_token'] as String?) ?? '';
    final expiresIn = (res['expires_in'] as int?) ?? 3600;
    final confirmedAt = user['email_confirmed_at'];

    return CloudSessionModel(
      authUserId: authId,
      profileId: authId,
      email: (user['email'] as String?) ?? fallbackEmail,
      displayName: (meta['full_name'] as String?) ?? fallbackName,
      emailVerified: confirmedAt != null,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
      accountStatus: 'active',
      lastLoginAt: DateTime.now().toUtc(),
    );
  }
}
