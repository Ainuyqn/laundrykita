import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kontrak penyimpanan terenkripsi untuk token Sanctum, identitas sesi Owner, & stempel waktu sesi.
abstract class SecureCredentialStore {
  Future<String?> readApiToken();
  Future<void> writeApiToken(String token);
  Future<void> deleteApiToken();

  Future<String?> readActiveUserId();
  Future<void> writeActiveUserId(String userId);

  Future<DateTime?> readSessionIssuedAt();
  Future<void> writeSessionIssuedAt(DateTime issuedAtUtc);

  Future<void> clearSession();
}

/// Implementasi produksi menggunakan Android Keystore via `FlutterSecureStorage`
/// dengan perlindungan anti-crash terhadap anomali Keystore OEM tertentu.
class FlutterSecureCredentialStore implements SecureCredentialStore {
  const FlutterSecureCredentialStore([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  static const String _tokenKey = 'lf_sanctum_bearer_token';
  static const String _activeUserIdKey = 'lf_active_user_id';
  static const String _fallbackUserIdKey = 'lf_fallback_active_uid';
  static const String _sessionIssuedAtKey = 'lf_session_issued_at_utc';

  @override
  Future<String?> readApiToken() async {
    try {
      return await _storage.read(key: _tokenKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeApiToken(String token) async {
    try {
      await _storage.write(key: _tokenKey, value: token);
    } catch (_) {}
  }

  @override
  Future<void> deleteApiToken() async {
    try {
      await _storage.delete(key: _tokenKey);
    } catch (_) {}
  }

  @override
  Future<String?> readActiveUserId() async {
    try {
      final secureVal = await _storage.read(key: _activeUserIdKey);
      if (secureVal != null && secureVal.isNotEmpty) return secureVal;
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_fallbackUserIdKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeActiveUserId(String userId) async {
    try {
      await _storage.write(key: _activeUserIdKey, value: userId);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_fallbackUserIdKey, userId);
    } catch (_) {}
  }

  @override
  Future<DateTime?> readSessionIssuedAt() async {
    try {
      final raw = await _storage.read(key: _sessionIssuedAtKey);
      if (raw != null && raw.isNotEmpty) return DateTime.tryParse(raw);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionIssuedAtKey);
      return raw != null ? DateTime.tryParse(raw) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSessionIssuedAt(DateTime issuedAtUtc) async {
    final iso = issuedAtUtc.toUtc().toIso8601String();
    try {
      await _storage.write(key: _sessionIssuedAtKey, value: iso);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionIssuedAtKey, iso);
    } catch (_) {}
  }

  @override
  Future<void> clearSession() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _activeUserIdKey);
      await _storage.delete(key: _sessionIssuedAtKey);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_fallbackUserIdKey);
      await prefs.remove(_sessionIssuedAtKey);
    } catch (_) {}
  }
}

/// Implementasi in-memory untuk kebutuhan pengujian unit dan widget deterministik.
class InMemorySecureCredentialStore implements SecureCredentialStore {
  InMemorySecureCredentialStore({
    String? initialToken,
    String? initialUserId,
    DateTime? initialSessionIssuedAt,
  }) : _token = initialToken,
       _activeUserId = initialUserId,
       _sessionIssuedAt = initialSessionIssuedAt;

  String? _token;
  String? _activeUserId;
  DateTime? _sessionIssuedAt;

  @override
  Future<String?> readApiToken() async => _token;

  @override
  Future<void> writeApiToken(String token) async {
    _token = token;
  }

  @override
  Future<void> deleteApiToken() async {
    _token = null;
  }

  @override
  Future<String?> readActiveUserId() async => _activeUserId;

  @override
  Future<void> writeActiveUserId(String userId) async {
    _activeUserId = userId;
  }

  @override
  Future<DateTime?> readSessionIssuedAt() async => _sessionIssuedAt;

  @override
  Future<void> writeSessionIssuedAt(DateTime issuedAtUtc) async {
    _sessionIssuedAt = issuedAtUtc.toUtc();
  }

  @override
  Future<void> clearSession() async {
    _token = null;
    _activeUserId = null;
    _sessionIssuedAt = null;
  }
}
