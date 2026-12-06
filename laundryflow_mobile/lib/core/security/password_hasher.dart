import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Utilitas hashing password/PIN lokal berbasis Salted Iterated SHA-256.
/// Memastikan password tidak pernah disimpan dalam bentuk plaintext di SQLite.
class PasswordHasher {
  PasswordHasher._();

  static const int _iterations = 10000;

  static String generateSalt([int length = 16]) {
    final random = Random.secure();
    final bytes = List<int>.generate(length, (_) => random.nextInt(256));
    return base64UrlEncode(bytes);
  }

  /// Menghasilkan string format `sha256$<iterations>$<salt>$<hash>`
  static String hashPassword(String plainPassword, {String? customSalt}) {
    final salt = customSalt ?? generateSalt();
    final hash = _deriveHash(plainPassword, salt, _iterations);
    return 'sha256\$$_iterations\$$salt\$$hash';
  }

  /// Memverifikasi apakah `plainPassword` cocok dengan `storedHash`.
  static bool verifyPassword(String plainPassword, String storedHash) {
    final parts = storedHash.split('\$');
    if (parts.length != 4 || parts[0] != 'sha256') {
      return false;
    }
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations <= 0) {
      return false;
    }
    final salt = parts[2];
    final expectedHash = parts[3];
    final computed = _deriveHash(plainPassword, salt, iterations);
    return _constantTimeEquals(computed, expectedHash);
  }

  static String _deriveHash(String input, String salt, int iterations) {
    List<int> digestBytes = utf8.encode('$salt:$input');
    for (var i = 0; i < iterations; i++) {
      digestBytes = sha256.convert(digestBytes).bytes;
    }
    return base64UrlEncode(digestBytes);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
