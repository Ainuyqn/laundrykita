import 'package:dio/dio.dart';

import '../core/constants/app_constants.dart';
import '../core/security/secure_credential_store.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';

/// HTTP Client terpusat berbasis `Dio` dengan injeksi otomatis Bearer Token Laravel Sanctum
/// dan pembacaan dinamis `api_base_url` dari pengaturan SQLite lokal.
class ApiClientService {
  ApiClientService({
    required this._dbHelper,
    required SecureCredentialStore credentialStore,
    Dio? customDio,
  }) : _credentialStore = credentialStore,
       _dio = customDio ?? _buildDefaultDio(credentialStore);

  final DatabaseHelper _dbHelper;
  final SecureCredentialStore _credentialStore;
  final Dio _dio;

  Dio get dio => _dio;

  static Dio _buildDefaultDio(SecureCredentialStore store) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: AppConstants.apiConnectTimeout,
        receiveTimeout: AppConstants.apiReceiveTimeout,
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await store.readApiToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );

    return dio;
  }

  /// Membaca URL dasar server Laravel dari tabel `settings` SQLite.
  Future<String> getConfiguredBaseUrl() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: ['api_base_url'],
      limit: 1,
    );
    if (rows.isEmpty) return '';
    final raw = (rows.first['setting_value'] as String? ?? '').trim();
    if (raw.isEmpty) return '';
    return raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
  }

  /// Membangun endpoint penuh `/api/v1/...` dari base URL yang tersimpan.
  Future<String?> resolveEndpoint(String relativeV1Path) async {
    final base = await getConfiguredBaseUrl();
    if (base.isEmpty) return null;
    final cleanRel = relativeV1Path.startsWith('/')
        ? relativeV1Path
        : '/$relativeV1Path';
    if (base.endsWith('/api/v1')) {
      return '$base$cleanRel';
    }
    if (base.endsWith('/api')) {
      return '$base/v1$cleanRel';
    }
    return '$base/api/v1$cleanRel';
  }

  /// Memeriksa kesehatan koneksi ke server Laravel (`/api/v1/health`).
  Future<bool> checkServerHealth([String? overrideBaseUrl]) async {
    try {
      String base = (overrideBaseUrl ?? await getConfiguredBaseUrl()).trim();
      if (base.isEmpty) return false;
      if (base.endsWith('/')) base = base.substring(0, base.length - 1);
      final url = base.endsWith('/api/v1')
          ? '$base/health'
          : (base.endsWith('/api') ? '$base/v1/health' : '$base/api/v1/health');

      final res = await _dio.get<Map<String, dynamic>>(url);
      return res.statusCode == 200 && (res.data?['success'] == true);
    } catch (_) {
      return false;
    }
  }

  SecureCredentialStore get credentialStore => _credentialStore;
}
