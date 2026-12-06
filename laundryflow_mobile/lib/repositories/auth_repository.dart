import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/security/password_hasher.dart';
import '../core/security/secure_credential_store.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import '../services/api_client_service.dart';

/// Exception validasi autentikasi dan manajemen pengguna.
class AuthValidationException implements Exception {
  const AuthValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Konteks sesi aktif (Outlet & Pengguna yang terautentikasi).
class AuthenticatedSession {
  const AuthenticatedSession({
    required this.outlet,
    required this.user,
    required this.hasRemoteToken,
  });

  final OutletModel outlet;
  final UserModel user;
  final bool hasRemoteToken;
}

/// Repository Offline-First untuk Autentikasi (Lokal SQLite & Online Laravel Sanctum),
/// manajemen pengguna 4 Role RBAC, ubah password, dan konfigurasi URL API server.
class AuthRepository {
  const AuthRepository({
    required this._dbHelper,
    required this._credentialStore,
    required this._apiClient,
  });

  final DatabaseHelper _dbHelper;
  final SecureCredentialStore _credentialStore;
  final ApiClientService _apiClient;
  static const Uuid _uuid = Uuid();

  /// Memulihkan sesi yang telah terverifikasi sebelumnya (tetap berfungsi 100% saat offline).
  Future<AuthenticatedSession?> restoreSession() async {
    final savedUserId = await _credentialStore.readActiveUserId();
    if (savedUserId == null || savedUserId.isEmpty) {
      return null;
    }

    final db = await _dbHelper.database;
    final userRows = await db.query(
      DatabaseTables.users,
      where: 'id = ? AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [savedUserId],
      limit: 1,
    );
    if (userRows.isEmpty) {
      await _credentialStore.clearSession();
      return null;
    }

    final user = UserModel.fromMap(userRows.first);
    final outlet = await _loadOutletForUser(db, user.outletId);
    final token = await _credentialStore.readApiToken();

    return AuthenticatedSession(
      outlet: outlet,
      user: user,
      hasRemoteToken: token != null && token.isNotEmpty,
    );
  }

  /// Login Offline-First:
  /// 1. Jika URL Server Laravel telah diatur & terjangkau, verifikasi ke `/api/v1/auth/login`,
  ///    simpan token Sanctum di `SecureCredentialStore`, dan simpan verifier lokal ter-hash ke SQLite.
  /// 2. Jika sedang offline / server belum diatur, verifikasi terhadap akun lokal ter-hash di SQLite.
  Future<AuthenticatedSession> login({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const AuthValidationException('Email dan password wajib diisi.');
    }

    final loginUrl = await _apiClient.resolveEndpoint('/auth/login');
    if (loginUrl != null) {
      try {
        final response = await _apiClient.dio.post<Map<String, dynamic>>(
          loginUrl,
          data: {
            'email': normalizedEmail,
            'password': password,
            'device_name': 'LaundryKita-Android',
          },
        );

        final body = response.data;
        if (response.statusCode == 200 && body != null && body['success'] == true) {
          final data = body['data'] as Map<String, dynamic>;
          final token = data['token'] as String;
          final remoteUser = data['user'] as Map<String, dynamic>;
          final remoteOutlet = data['outlet'] as Map<String, dynamic>?;

          final now = DateTime.now().toUtc();
          final localVerifier = PasswordHasher.hashPassword(password);

          late OutletModel syncedOutlet;
          late UserModel syncedUser;

          await _dbHelper.runInTransaction((txn) async {
            final outletId = (remoteOutlet?['id'] as String?) ??
                (remoteUser['outlet_id'] as String?) ??
                InitialLocalSeeder.defaultOutletId;

            final existingOutletRows = await txn.query(
              DatabaseTables.outlets,
              where: 'id = ?',
              whereArgs: [outletId],
              limit: 1,
            );
            final outletCreatedAt = existingOutletRows.isNotEmpty
                ? OutletModel.fromMap(existingOutletRows.first).createdAt
                : now;

            syncedOutlet = OutletModel(
              id: outletId,
              code: (remoteOutlet?['code'] as String?) ?? 'OUT-01',
              name: (remoteOutlet?['name'] as String?) ?? 'LaundryKita Utama',
              address: remoteOutlet?['address'] as String?,
              phone: remoteOutlet?['phone'] as String?,
              isActive: true,
              createdAt: outletCreatedAt,
              updatedAt: now,
              syncStatus: SyncStatus.synced,
            );
            if (existingOutletRows.isEmpty) {
              await txn.insert(DatabaseTables.outlets, syncedOutlet.toMap());
            } else {
              await txn.update(
                DatabaseTables.outlets,
                syncedOutlet.toMap(),
                where: 'id = ?',
                whereArgs: [outletId],
              );
            }

            final remoteUserId = remoteUser['id'] as String;
            final existingUserRows = await txn.query(
              DatabaseTables.users,
              where: 'id = ?',
              whereArgs: [remoteUserId],
              limit: 1,
            );
            final userCreatedAt = existingUserRows.isNotEmpty
                ? UserModel.fromMap(existingUserRows.first).createdAt
                : now;

            syncedUser = UserModel(
              id: remoteUserId,
              outletId: outletId,
              name: remoteUser['name'] as String,
              email: (remoteUser['email'] as String).toLowerCase(),
              phone: remoteUser['phone'] as String?,
              passwordHash: localVerifier,
              role: UserRole.fromDb(remoteUser['role'] as String?),
              isActive: true,
              createdAt: userCreatedAt,
              updatedAt: now,
              syncStatus: SyncStatus.synced,
            );
            if (existingUserRows.isEmpty) {
              await txn.insert(DatabaseTables.users, syncedUser.toMap());
            } else {
              await txn.update(
                DatabaseTables.users,
                syncedUser.toMap(),
                where: 'id = ?',
                whereArgs: [remoteUserId],
              );
            }
          });

          await _credentialStore.writeApiToken(token);
          await _credentialStore.writeActiveUserId(syncedUser.id);

          return AuthenticatedSession(
            outlet: syncedOutlet,
            user: syncedUser,
            hasRemoteToken: true,
          );
        }
      } on DioException catch (e) {
        if (e.response?.statusCode == 401 || e.response?.statusCode == 422) {
          throw const AuthValidationException(
            'Email atau password ditolak oleh server.',
          );
        }
        // Jika kesalahan jaringan (offline / timeout), lanjut ke verifikasi SQLite lokal!
      }
    }

    // Verifikasi Lokal SQLite (Offline Mode)
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ? AND deleted_at IS NULL',
      whereArgs: [normalizedEmail],
      limit: 1,
    );

    if (rows.isEmpty) {
      throw const AuthValidationException(
        'Akun tidak ditemukan di database lokal.',
      );
    }

    final user = UserModel.fromMap(rows.first);
    if (!user.isActive) {
      throw const AuthValidationException(
        'Akun Anda sedang dinonaktifkan oleh Owner.',
      );
    }

    if (!PasswordHasher.verifyPassword(password, user.passwordHash)) {
      throw const AuthValidationException('Email atau password/PIN salah.');
    }

    final outlet = await _loadOutletForUser(db, user.outletId);
    await _credentialStore.writeActiveUserId(user.id);
    final existingToken = await _credentialStore.readApiToken();

    return AuthenticatedSession(
      outlet: outlet,
      user: user,
      hasRemoteToken: existingToken != null && existingToken.isNotEmpty,
    );
  }

  /// Mengakhiri sesi aktif dan mencabut token Sanctum jika terhubung ke server.
  Future<void> logout() async {
    final token = await _credentialStore.readApiToken();
    final logoutUrl = await _apiClient.resolveEndpoint('/auth/logout');
    if (token != null && token.isNotEmpty && logoutUrl != null) {
      try {
        await _apiClient.dio.post<void>(logoutUrl);
      } catch (_) {
        // Tetap lanjutkan pembersihan sesi lokal meskipun sedang offline.
      }
    }
    await _credentialStore.clearSession();
  }

  /// Mengubah password/PIN akun pengguna secara aman (disimpan ter-hash di SQLite).
  Future<void> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.trim().length < 6) {
      throw const AuthValidationException(
        'Password / PIN baru minimal 6 karakter.',
      );
    }

    final now = DateTime.now().toUtc();
    await _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.users,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [userId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const AuthValidationException('Pengguna tidak ditemukan.');
      }

      final user = UserModel.fromMap(rows.first);
      if (!PasswordHasher.verifyPassword(currentPassword, user.passwordHash)) {
        throw const AuthValidationException('Password / PIN saat ini salah.');
      }

      final newHash = PasswordHasher.hashPassword(newPassword);
      await txn.update(
        DatabaseTables.users,
        {
          'password_hash': newHash,
          'updated_at': now.toIso8601String(),
          'sync_status': SyncStatus.pending.dbValue,
          'sync_version': user.syncVersion + 1,
        },
        where: 'id = ?',
        whereArgs: [userId],
      );

      // Matikan petunjuk PIN instalasi awal setelah pemilik mengganti kredensial
      await txn.update(
        DatabaseTables.settings,
        {
          'setting_value': 'false',
          'updated_at': now.toIso8601String(),
        },
        where: 'setting_key = ?',
        whereArgs: ['require_pin_change_hint'],
      );
    });
  }

  /// Memeriksa apakah petunjuk akun bootstrap awal masih perlu ditampilkan di layar Login.
  Future<bool> shouldShowInitialPinHint() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: ['require_pin_change_hint'],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return (rows.first['setting_value'] as String? ?? '') == 'true';
  }

  /// Mengambil daftar seluruh pengguna pada outlet aktif (untuk manajemen staf oleh Owner).
  Future<List<UserModel>> getOutletUsers(String outletId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.users,
      where: 'outlet_id = ? AND deleted_at IS NULL',
      whereArgs: [outletId],
      orderBy: 'role ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(UserModel.fromMap).toList();
  }

  /// Menambahkan akun staf baru (`Owner`, `Admin`, `Kasir`, atau `Operator`) ke SQLite lokal.
  Future<UserModel> createStaffUser({
    required String outletId,
    required String name,
    required String email,
    String? phone,
    required String password,
    required UserRole role,
  }) async {
    final cleanName = name.trim();
    final cleanEmail = email.trim().toLowerCase();
    if (cleanName.length < 2) {
      throw const AuthValidationException('Nama pengguna minimal 2 karakter.');
    }
    if (!cleanEmail.contains('@')) {
      throw const AuthValidationException('Format email tidak valid.');
    }
    if (password.length < 6) {
      throw const AuthValidationException('Password / PIN minimal 6 karakter.');
    }

    final now = DateTime.now().toUtc();
    return _dbHelper.runInTransaction((txn) async {
      final dup = await txn.query(
        DatabaseTables.users,
        columns: ['id'],
        where: 'LOWER(email) = ? AND deleted_at IS NULL',
        whereArgs: [cleanEmail],
        limit: 1,
      );
      if (dup.isNotEmpty) {
        throw AuthValidationException('Email $cleanEmail sudah terdaftar.');
      }

      final created = UserModel(
        id: _uuid.v4(),
        outletId: outletId,
        name: cleanName,
        email: cleanEmail,
        phone: (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
        passwordHash: PasswordHasher.hashPassword(password),
        role: role,
        isActive: true,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
      );

      await txn.insert(DatabaseTables.users, created.toMap());
      return created;
    });
  }

  /// Mengaktifkan atau menonaktifkan akun staf.
  Future<void> toggleStaffActive({
    required String targetUserId,
    required String currentUserId,
    required bool isActive,
  }) async {
    if (targetUserId == currentUserId && !isActive) {
      throw const AuthValidationException(
        'Anda tidak dapat menonaktifkan akun yang sedang Anda gunakan.',
      );
    }

    final db = await _dbHelper.database;
    await db.update(
      DatabaseTables.users,
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [targetUserId],
    );
  }

  /// Menyimpan URL dasar Server API Laravel ke SQLite `settings`.
  Future<void> saveApiBaseUrl(String rawUrl, {String? outletId}) async {
    final clean = rawUrl.trim();
    final now = DateTime.now().toUtc();
    final targetOutlet = outletId ?? InitialLocalSeeder.defaultOutletId;

    await _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.settings,
        where: 'outlet_id = ? AND setting_key = ?',
        whereArgs: [targetOutlet, 'api_base_url'],
        limit: 1,
      );
      if (rows.isEmpty) {
        await txn.insert(
          DatabaseTables.settings,
          SettingModel(
            id: _uuid.v4(),
            outletId: targetOutlet,
            settingKey: 'api_base_url',
            settingValue: clean,
            createdAt: now,
            updatedAt: now,
          ).toMap(),
        );
      } else {
        final prev = SettingModel.fromMap(rows.first);
        await txn.update(
          DatabaseTables.settings,
          {
            'setting_value': clean,
            'updated_at': now.toIso8601String(),
            'sync_version': prev.syncVersion + 1,
          },
          where: 'id = ?',
          whereArgs: [prev.id],
        );
      }
    });
  }

  Future<OutletModel> _loadOutletForUser(Database db, String outletId) async {
    final rows = await db.query(
      DatabaseTables.outlets,
      where: 'id = ?',
      whereArgs: [outletId],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return OutletModel.fromMap(rows.first);
    }
    final fallback = await db.query(DatabaseTables.outlets, limit: 1);
    if (fallback.isNotEmpty) {
      return OutletModel.fromMap(fallback.first);
    }
    final now = DateTime.now().toUtc();
    return OutletModel(
      id: InitialLocalSeeder.defaultOutletId,
      code: 'OUT-01',
      name: 'LaundryKita Utama',
      createdAt: now,
      updatedAt: now,
    );
  }
}
