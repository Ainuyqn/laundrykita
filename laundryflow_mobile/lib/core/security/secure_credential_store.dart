import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kontrak penyimpanan terenkripsi untuk token Sanctum & identitas sesi lokal.
abstract class SecureCredentialStore {
  Future<String?> readApiToken();
  Future<void> writeApiToken(String token);
  Future<void> deleteApiToken();

  Future<String?> readActiveUserId();
  Future<void> writeActiveUserId(String userId);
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
    } catch (_) {
      // Abaikan kegagalan hardware keystore OEM agar sesi lokal tetap berjalan aman
    }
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
  Future<void> clearSession() async {
    try {
      await _storage.delete(key: _tokenKey);
      await _storage.delete(key: _activeUserIdKey);
    } catch (_) {}

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_fallbackUserIdKey);
    } catch (_) {}
  }
}

/// Implementasi in-memory untuk kebutuhan pengujian unit dan widget deterministik.
class InMemorySecureCredentialStore implements SecureCredentialStore {
  InMemorySecureCredentialStore({
    String? initialToken,
    String? initialUserId,
  }) : _token = initialToken,
       _activeUserId = initialUserId;

  String? _token;
  String? _activeUserId;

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
  Future<void> clearSession() async {
    _token = null;
    _activeUserId = null;
  }
}
