import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/platform_bridge.dart';
import '../core/security/password_hasher.dart';
import '../core/security/secure_credential_store.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import '../services/api_client_service.dart';

/// Exception validasi autentikasi dan keamanan Pemilik Utama (Owner Only).
class AuthValidationException implements Exception {
  const AuthValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Konteks sesi aktif khusus Pemilik Utama (Owner Only).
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

/// Repository Keamanan & Autentikasi Tunggal Pemilik Utama (OWNER ONLY):
/// - Hanya mengizinkan 1 akun Owner (tanpa registrasi publik & tanpa pembuatan staf).
/// - Aktivasi Satu-Kali Password Kuat (tanpa password default di source code).
/// - Pembatasan percobaan login (5x gagal -> kunci sementara 5 menit).
/// - Kedaluwarsa sesi otomatis, pencatatan audit keamanan, & inspeksi Pusat Kendali Sistem.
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
  static const int maxLoginAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 5);

  /// Memvalidasi kekuatan password Owner (minimal 8 karakter, huruf besar, huruf kecil, & angka).
  static void validateStrongPassword(String password) {
    final trimmed = password.trim();
    if (trimmed.length < 8) {
      throw const AuthValidationException(
        'Password Owner minimal harus 8 karakter.',
      );
    }
    if (!RegExp(r'[A-Z]').hasMatch(trimmed)) {
      throw const AuthValidationException(
        'Password Owner wajib mengandung minimal 1 huruf besar (A-Z).',
      );
    }
    if (!RegExp(r'[a-z]').hasMatch(trimmed)) {
      throw const AuthValidationException(
        'Password Owner wajib mengandung minimal 1 huruf kecil (a-z).',
      );
    }
    if (!RegExp(r'[0-9]').hasMatch(trimmed)) {
      throw const AuthValidationException(
        'Password Owner wajib mengandung minimal 1 angka (0-9).',
      );
    }
    const weakList = {
      'password123',
      '12345678',
      'qwerty123',
      'admin123',
      'laundry123',
    };
    if (weakList.contains(trimmed.toLowerCase())) {
      throw const AuthValidationException(
        'Password terlalu umum. Gunakan kombinasi unik yang lebih kuat.',
      );
    }
  }

  /// Memeriksa apakah akun tunggal Pemilik Utama (Owner) telah diaktifkan dengan password ter-hash.
  Future<bool> isOwnerSetupCompleted() async {
    final db = await _dbHelper.database;
    final ownerRows = await db.query(
      DatabaseTables.users,
      columns: ['id', 'password_hash', 'role'],
      where: 'role = ? AND deleted_at IS NULL',
      whereArgs: [UserRole.owner.dbValue],
      limit: 1,
    );
    if (ownerRows.isEmpty) return false;
    final hash = (ownerRows.first['password_hash'] as String?) ?? '';
    return hash.startsWith('sha256\$');
  }

  /// Aktivasi Satu-Kali Akun Pemilik Utama (Owner).
  /// Terkunci permanen setelah 1 akun Owner diaktifkan — menolak segala bentuk registrasi akun kedua.
  Future<AuthenticatedSession> setupInitialOwner({
    required String name,
    required String email,
    String? phone,
    required String password,
    String? businessName,
    DateTime? referenceNow,
  }) async {
    final cleanName = name.trim();
    final cleanEmail = email.trim().toLowerCase();
    final cleanBiz = (businessName ?? '').trim();

    if (cleanName.length < 2) {
      throw const AuthValidationException('Nama Pemilik minimal 2 karakter.');
    }
    if (!cleanEmail.contains('@') || !cleanEmail.contains('.')) {
      throw const AuthValidationException('Format email Owner tidak valid.');
    }
    validateStrongPassword(password);

    if (await isOwnerSetupCompleted()) {
      await _recordSecurityEvent(
        eventType: 'OWNER_SETUP_REJECTED',
        severity: 'WARNING',
        description:
            'Percobaan aktivasi ulang akun Owner ditolak karena sistem sudah terkunci.',
        actorEmail: cleanEmail,
      );
      throw const AuthValidationException(
        'Aktivasi ditolak: Akun Pemilik Utama (Owner) sudah aktif dan sistem dikunci permanen tanpa pendaftaran akun baru.',
      );
    }

    final now = (referenceNow ?? DateTime.now()).toUtc();
    String? remoteToken;

    // Jika URL Server Laravel sudah diatur, sinkronkan inisialisasi satu-kali ke server
    final setupUrl = await _apiClient.resolveEndpoint('/auth/setup-owner');
    if (setupUrl != null) {
      try {
        final res = await _apiClient.dio.post<Map<String, dynamic>>(
          setupUrl,
          data: {
            'name': cleanName,
            'email': cleanEmail,
            'phone': (phone == null || phone.trim().isEmpty)
                ? null
                : phone.trim(),
            'password': password,
            if (cleanBiz.isNotEmpty) 'business_name': cleanBiz,
            'device_name': 'LaundryKita-Owner',
          },
        );
        if ((res.statusCode == 201 || res.statusCode == 200) &&
            res.data?['success'] == true) {
          final data = res.data!['data'] as Map<String, dynamic>;
          remoteToken = data['token'] as String?;
        }
      } catch (_) {
        // Tetap lanjutkan inisialisasi vault lokal secara offline-first
      }
    }

    final passwordHash = PasswordHasher.hashPassword(password);
    late OutletModel activeOutlet;
    late UserModel activeOwner;

    await _dbHelper.runInTransaction((txn) async {
      // Pastikan kembali di dalam transaksi atomik bahwa Owner belum pernah diaktifkan
      final existingOwners = await txn.query(
        DatabaseTables.users,
        where: 'role = ? AND deleted_at IS NULL',
        whereArgs: [UserRole.owner.dbValue],
        limit: 1,
      );
      if (existingOwners.isNotEmpty) {
        final currentHash =
            (existingOwners.first['password_hash'] as String?) ?? '';
        if (currentHash.startsWith('sha256\$')) {
          throw const AuthValidationException(
            'Aktivasi ditolak: Akun Pemilik Utama (Owner) sudah terkunci.',
          );
        }
      }

      // Bersihkan segala akun non-owner
      await txn.delete(
        DatabaseTables.users,
        where: 'role != ?',
        whereArgs: [UserRole.owner.dbValue],
      );

      final outletRows = await txn.query(
        DatabaseTables.outlets,
        limit: 1,
      );
      final targetOutletId = outletRows.isNotEmpty
          ? (outletRows.first['id'] as String)
          : InitialLocalSeeder.defaultOutletId;

      if (outletRows.isEmpty) {
        activeOutlet = OutletModel(
          id: targetOutletId,
          code: 'OUT-01',
          name: cleanBiz.isNotEmpty ? cleanBiz : 'LaundryKita Utama',
          phone: (phone == null || phone.trim().isEmpty)
              ? '081200000000'
              : phone.trim(),
          createdAt: now,
          updatedAt: now,
        );
        await txn.insert(DatabaseTables.outlets, activeOutlet.toMap());
      } else {
        final prevOutlet = OutletModel.fromMap(outletRows.first);
        activeOutlet = prevOutlet.copyWith(
          name: cleanBiz.isNotEmpty ? cleanBiz : prevOutlet.name,
          phone: (phone != null && phone.trim().isNotEmpty)
              ? phone.trim()
              : prevOutlet.phone,
          updatedAt: now,
        );
        await txn.update(
          DatabaseTables.outlets,
          activeOutlet.toMap(),
          where: 'id = ?',
          whereArgs: [targetOutletId],
        );
      }

      if (cleanBiz.isNotEmpty) {
        await _upsertSettingInTxn(
          txn,
          outletId: targetOutletId,
          key: 'business_name',
          value: cleanBiz,
          nowUtc: now,
        );
      }

      final ownerId = existingOwners.isNotEmpty
          ? (existingOwners.first['id'] as String)
          : InitialLocalSeeder.defaultOwnerUserId;

      activeOwner = UserModel(
        id: ownerId,
        outletId: targetOutletId,
        name: cleanName,
        email: cleanEmail,
        phone: (phone == null || phone.trim().isEmpty) ? null : phone.trim(),
        passwordHash: passwordHash,
        role: UserRole.owner,
        isActive: true,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.synced,
      );

      if (existingOwners.isEmpty) {
        await txn.insert(DatabaseTables.users, activeOwner.toMap());
      } else {
        await txn.update(
          DatabaseTables.users,
          activeOwner.toMap(),
          where: 'id = ?',
          whereArgs: [ownerId],
        );
      }

      await _upsertSettingInTxn(
        txn,
        outletId: targetOutletId,
        key: 'owner_setup_completed',
        value: 'true',
        nowUtc: now,
      );
      await _upsertSettingInTxn(
        txn,
        outletId: targetOutletId,
        key: 'login_failed_attempts',
        value: '0',
        nowUtc: now,
      );
      await _upsertSettingInTxn(
        txn,
        outletId: targetOutletId,
        key: 'login_lockout_until',
        value: '',
        nowUtc: now,
      );
      await _upsertSettingInTxn(
        txn,
        outletId: targetOutletId,
        key: 'last_login_at',
        value: now.toIso8601String(),
        nowUtc: now,
      );

      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'OWNER_VAULT_INITIALIZED',
        severity: 'INFO',
        description:
            'Akun tunggal Pemilik Utama ($cleanEmail) berhasil diaktifkan dan pendaftaran sistem dikunci permanen.',
        actorEmail: cleanEmail,
        nowUtc: now,
      );
    });

    if (remoteToken != null && remoteToken.isNotEmpty) {
      await _credentialStore.writeApiToken(remoteToken);
    }
    await _credentialStore.writeActiveUserId(activeOwner.id);
    await _credentialStore.writeSessionIssuedAt(now);

    return AuthenticatedSession(
      outlet: activeOutlet,
      user: activeOwner,
      hasRemoteToken: remoteToken != null && remoteToken.isNotEmpty,
    );
  }

  /// Memulihkan sesi Owner yang telah terverifikasi dengan pemeriksaan masa berlaku sesi.
  Future<AuthenticatedSession?> restoreSession({DateTime? referenceNow}) async {
    if (!await isOwnerSetupCompleted()) {
      await _credentialStore.clearSession();
      return null;
    }

    final savedUserId = await _credentialStore.readActiveUserId();
    if (savedUserId == null || savedUserId.isEmpty) {
      return null;
    }

    final db = await _dbHelper.database;
    final timeoutMinutes =
        int.tryParse(await _readSetting(db, 'session_timeout_minutes') ?? '') ??
            60;
    final issuedAt = await _credentialStore.readSessionIssuedAt();
    final nowUtc = (referenceNow ?? DateTime.now()).toUtc();

    if (issuedAt != null &&
        timeoutMinutes > 0 &&
        nowUtc.difference(issuedAt.toUtc()).inMinutes >= timeoutMinutes) {
      await _credentialStore.clearSession();
      await _recordSecurityEvent(
        eventType: 'SESSION_EXPIRED',
        severity: 'INFO',
        description:
            'Sesi Owner berakhir otomatis setelah melewati batas waktu $timeoutMinutes menit.',
      );
      return null;
    }

    final userRows = await db.query(
      DatabaseTables.users,
      where: 'id = ? AND role = ? AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [savedUserId, UserRole.owner.dbValue],
      limit: 1,
    );
    if (userRows.isEmpty) {
      await _credentialStore.clearSession();
      return null;
    }

    final user = UserModel.fromMap(userRows.first);
    if (!user.passwordHash.startsWith('sha256\$')) {
      await _credentialStore.clearSession();
      return null;
    }

    final outlet = await _loadOutletForUser(db, user.outletId);
    final token = await _credentialStore.readApiToken();

    return AuthenticatedSession(
      outlet: outlet,
      user: user,
      hasRemoteToken: token != null && token.isNotEmpty,
    );
  }

  /// Login Khusus Owner dengan Proteksi Brute-Force (5x gagal -> kunci 5 menit)
  /// & Sinkronisasi Token Sanctum jika terhubung ke server Laravel.
  Future<AuthenticatedSession> login({
    required String email,
    required String password,
    DateTime? referenceNow,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const AuthValidationException(
        'Email dan password Owner wajib diisi.',
      );
    }

    final nowUtc = (referenceNow ?? DateTime.now()).toUtc();
    final db = await _dbHelper.database;
    final outletId = await _resolveOutletId(db);

    // 1. Pemeriksaan Status Lockout Anti Brute-Force Lokal
    final lockoutStr = await _readSetting(db, 'login_lockout_until');
    if (lockoutStr != null && lockoutStr.isNotEmpty) {
      final lockoutUntil = DateTime.tryParse(lockoutStr);
      if (lockoutUntil != null && lockoutUntil.isAfter(nowUtc)) {
        final remainingSec = lockoutUntil.difference(nowUtc).inSeconds;
        await _recordSecurityEvent(
          eventType: 'LOGIN_BLOCKED_LOCKOUT',
          severity: 'WARNING',
          description:
              'Percobaan login ditolak selama masa kunci keamanan ($remainingSec detik tersisa).',
          actorEmail: normalizedEmail,
          nowUtc: nowUtc,
        );
        throw AuthValidationException(
          'Terlalu banyak percobaan gagal. Akses dikunci sementara, coba lagi dalam $remainingSec detik.',
        );
      }
    }

    // 2. Jika URL Server Laravel dikonfigurasi & terjangkau, autentikasi ke /api/v1/auth/login
    final loginUrl = await _apiClient.resolveEndpoint('/auth/login');
    if (loginUrl != null) {
      try {
        final response = await _apiClient.dio.post<Map<String, dynamic>>(
          loginUrl,
          data: {
            'email': normalizedEmail,
            'password': password,
            'device_name': 'LaundryKita-Owner',
          },
        );

        final body = response.data;
        if (response.statusCode == 200 &&
            body != null &&
            body['success'] == true) {
          final data = body['data'] as Map<String, dynamic>;
          final token = data['token'] as String;
          final remoteUser = data['user'] as Map<String, dynamic>;
          final remoteRole = UserRole.fromDb(remoteUser['role'] as String?);
          if (remoteRole != UserRole.owner) {
            throw const AuthValidationException(
              'Akses ditolak: Hanya Pemilik Utama (Owner) yang diizinkan.',
            );
          }

          final remoteOutlet = data['outlet'] as Map<String, dynamic>?;
          final localVerifier = PasswordHasher.hashPassword(password);

          late OutletModel syncedOutlet;
          late UserModel syncedOwner;

          await _dbHelper.runInTransaction((txn) async {
            final targetOutletId = (remoteOutlet?['id'] as String?) ??
                (remoteUser['outlet_id'] as String?) ??
                outletId;

            final existingOutletRows = await txn.query(
              DatabaseTables.outlets,
              where: 'id = ?',
              whereArgs: [targetOutletId],
              limit: 1,
            );

            syncedOutlet = OutletModel(
              id: targetOutletId,
              code: (remoteOutlet?['code'] as String?) ?? 'OUT-01',
              name: (remoteOutlet?['name'] as String?) ?? 'LaundryKita Utama',
              address: remoteOutlet?['address'] as String?,
              phone: remoteOutlet?['phone'] as String?,
              isActive: true,
              createdAt: existingOutletRows.isNotEmpty
                  ? OutletModel.fromMap(existingOutletRows.first).createdAt
                  : nowUtc,
              updatedAt: nowUtc,
              syncStatus: SyncStatus.synced,
            );
            if (existingOutletRows.isEmpty) {
              await txn.insert(DatabaseTables.outlets, syncedOutlet.toMap());
            } else {
              await txn.update(
                DatabaseTables.outlets,
                syncedOutlet.toMap(),
                where: 'id = ?',
                whereArgs: [targetOutletId],
              );
            }

            // Pastikan di lokal tetap hanya ada 1 akun Owner
            await txn.delete(DatabaseTables.users);

            syncedOwner = UserModel(
              id: remoteUser['id'] as String,
              outletId: targetOutletId,
              name: remoteUser['name'] as String,
              email: (remoteUser['email'] as String).toLowerCase(),
              phone: remoteUser['phone'] as String?,
              passwordHash: localVerifier,
              role: UserRole.owner,
              isActive: true,
              createdAt: nowUtc,
              updatedAt: nowUtc,
              syncStatus: SyncStatus.synced,
            );
            await txn.insert(DatabaseTables.users, syncedOwner.toMap());

            await _upsertSettingInTxn(
              txn,
              outletId: targetOutletId,
              key: 'owner_setup_completed',
              value: 'true',
              nowUtc: nowUtc,
            );
            await _resetFailedAttemptsInTxn(txn, targetOutletId, nowUtc);
            await _upsertSettingInTxn(
              txn,
              outletId: targetOutletId,
              key: 'last_login_at',
              value: nowUtc.toIso8601String(),
              nowUtc: nowUtc,
            );
            await _insertSecurityAuditInTxn(
              txn,
              eventType: 'LOGIN_ONLINE_SUCCESS',
              severity: 'INFO',
              description:
                  'Login Owner berhasil terverifikasi dengan server Sanctum.',
              actorEmail: syncedOwner.email,
              nowUtc: nowUtc,
            );
          });

          await _credentialStore.writeApiToken(token);
          await _credentialStore.writeActiveUserId(syncedOwner.id);
          await _credentialStore.writeSessionIssuedAt(nowUtc);

          return AuthenticatedSession(
            outlet: syncedOutlet,
            user: syncedOwner,
            hasRemoteToken: true,
          );
        }
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 429) {
          throw const AuthValidationException(
            'Terlalu banyak percobaan gagal pada server. Silakan tunggu beberapa menit.',
          );
        }
        if (code == 401 || code == 403 || code == 422) {
          await _registerFailedAttempt(
            outletId: outletId,
            actorEmail: normalizedEmail,
            nowUtc: nowUtc,
          );
          throw const AuthValidationException(
            'Email atau password Owner ditolak oleh server.',
          );
        }
        // Kesalahan jaringan (offline) -> lanjut ke verifikasi Vault SQLite lokal
      }
    }

    // 3. Verifikasi Lokal SQLite (Offline Mode — Khusus Owner)
    if (!await isOwnerSetupCompleted()) {
      throw const AuthValidationException(
        'Akun Pemilik Utama belum diaktifkan. Silakan selesaikan Aktivasi Password Owner terlebih dahulu.',
      );
    }

    final rows = await db.query(
      DatabaseTables.users,
      where: 'LOWER(email) = ? AND role = ? AND deleted_at IS NULL',
      whereArgs: [normalizedEmail, UserRole.owner.dbValue],
      limit: 1,
    );

    if (rows.isEmpty) {
      final rem = await _registerFailedAttempt(
        outletId: outletId,
        actorEmail: normalizedEmail,
        nowUtc: nowUtc,
      );
      throw AuthValidationException(
        rem > 0
            ? 'Kredensial Owner tidak sesuai ($rem kesempatan tersisa).'
            : 'Percobaan gagal melebihi batas. Akses dikunci sementara selama 5 menit.',
      );
    }

    final owner = UserModel.fromMap(rows.first);
    if (!owner.isActive ||
        !PasswordHasher.verifyPassword(password, owner.passwordHash)) {
      final rem = await _registerFailedAttempt(
        outletId: outletId,
        actorEmail: normalizedEmail,
        nowUtc: nowUtc,
      );
      throw AuthValidationException(
        rem > 0
            ? 'Email atau password Owner salah ($rem kesempatan tersisa).'
            : 'Percobaan gagal melebihi batas. Akses dikunci sementara selama 5 menit.',
      );
    }

    await _dbHelper.runInTransaction((txn) async {
      await _resetFailedAttemptsInTxn(txn, outletId, nowUtc);
      await _upsertSettingInTxn(
        txn,
        outletId: outletId,
        key: 'last_login_at',
        value: nowUtc.toIso8601String(),
        nowUtc: nowUtc,
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'LOGIN_LOCAL_SUCCESS',
        severity: 'INFO',
        description: 'Login Owner berhasil diverifikasi pada database lokal.',
        actorEmail: owner.email,
        nowUtc: nowUtc,
      );
    });

    final outlet = await _loadOutletForUser(db, owner.outletId);
    await _credentialStore.writeActiveUserId(owner.id);
    await _credentialStore.writeSessionIssuedAt(nowUtc);
    final existingToken = await _credentialStore.readApiToken();

    return AuthenticatedSession(
      outlet: outlet,
      user: owner,
      hasRemoteToken: existingToken != null && existingToken.isNotEmpty,
    );
  }

  /// Mengakhiri sesi Owner, mencabut token Sanctum server, dan membersihkan penyimpanan sesi.
  Future<void> logout({bool revokeAllServerSessions = false}) async {
    final token = await _credentialStore.readApiToken();
    final logoutUrl = await _apiClient.resolveEndpoint('/auth/logout');
    if (token != null && token.isNotEmpty && logoutUrl != null) {
      try {
        await _apiClient.dio.post<void>(
          logoutUrl,
          data: {'revoke_all': revokeAllServerSessions},
        );
      } catch (_) {}
    }
    await _credentialStore.clearSession();
    await _recordSecurityEvent(
      eventType: 'OWNER_LOGOUT',
      severity: 'INFO',
      description: revokeAllServerSessions
          ? 'Owner keluar dan mencabut seluruh token sesi server.'
          : 'Owner mengakhiri sesi aktif dengan aman.',
    );
  }

  /// Memperbarui identitas profil Pemilik Utama (Owner).
  Future<UserModel> updateOwnerProfile({
    required String userId,
    required String name,
    required String email,
    String? phone,
  }) async {
    final cleanName = name.trim();
    final cleanEmail = email.trim().toLowerCase();
    final cleanPhone =
        (phone == null || phone.trim().isEmpty) ? null : phone.trim();

    if (cleanName.length < 2) {
      throw const AuthValidationException('Nama Owner minimal 2 karakter.');
    }
    if (!cleanEmail.contains('@') || !cleanEmail.contains('.')) {
      throw const AuthValidationException('Format email Owner tidak valid.');
    }

    final profileUrl = await _apiClient.resolveEndpoint('/auth/profile');
    final token = await _credentialStore.readApiToken();
    if (profileUrl != null && token != null && token.isNotEmpty) {
      try {
        await _apiClient.dio.put<Map<String, dynamic>>(
          profileUrl,
          data: {
            'name': cleanName,
            'email': cleanEmail,
            'phone': cleanPhone,
          },
        );
      } catch (_) {}
    }

    final nowUtc = DateTime.now().toUtc();
    return _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.users,
        where: 'id = ? AND role = ?',
        whereArgs: [userId, UserRole.owner.dbValue],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const AuthValidationException('Profil Owner tidak ditemukan.');
      }
      final prev = UserModel.fromMap(rows.first);
      final updated = UserModel(
        id: prev.id,
        outletId: prev.outletId,
        name: cleanName,
        email: cleanEmail,
        phone: cleanPhone,
        passwordHash: prev.passwordHash,
        role: UserRole.owner,
        isActive: true,
        createdAt: prev.createdAt,
        updatedAt: nowUtc,
        syncStatus: SyncStatus.pending,
        syncVersion: prev.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.users,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [userId],
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'OWNER_PROFILE_UPDATED',
        severity: 'INFO',
        description: 'Profil Owner diperbarui ($cleanName • $cleanEmail).',
        actorEmail: cleanEmail,
        nowUtc: nowUtc,
      );
      return updated;
    });
  }

  /// Mengganti password Owner secara aman (validasi kuat + pencabutan sesi lama).
  Future<void> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    validateStrongPassword(newPassword);

    final nowUtc = DateTime.now().toUtc();
    late String ownerEmail;

    await _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.users,
        where: 'id = ? AND role = ? AND deleted_at IS NULL',
        whereArgs: [userId, UserRole.owner.dbValue],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const AuthValidationException('Akun Owner tidak ditemukan.');
      }

      final owner = UserModel.fromMap(rows.first);
      ownerEmail = owner.email;
      if (!PasswordHasher.verifyPassword(currentPassword, owner.passwordHash)) {
        throw const AuthValidationException('Password Owner saat ini salah.');
      }

      final newHash = PasswordHasher.hashPassword(newPassword);
      await txn.update(
        DatabaseTables.users,
        {
          'password_hash': newHash,
          'updated_at': nowUtc.toIso8601String(),
          'sync_status': SyncStatus.pending.dbValue,
          'sync_version': owner.syncVersion + 1,
        },
        where: 'id = ?',
        whereArgs: [userId],
      );

      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'OWNER_PASSWORD_ROTATED',
        severity: 'INFO',
        description: 'Password Owner berhasil diganti dengan hash baru.',
        actorEmail: ownerEmail,
        nowUtc: nowUtc,
      );
    });

    // Rotasi password di server Laravel & perbarui token Sanctum jika online
    final pwdUrl = await _apiClient.resolveEndpoint('/auth/password');
    final token = await _credentialStore.readApiToken();
    if (pwdUrl != null && token != null && token.isNotEmpty) {
      try {
        final res = await _apiClient.dio.put<Map<String, dynamic>>(
          pwdUrl,
          data: {
            'current_password': currentPassword,
            'new_password': newPassword,
            'device_name': 'LaundryKita-Owner',
          },
        );
        final freshToken =
            (res.data?['data'] as Map<String, dynamic>?)?['token'] as String?;
        if (freshToken != null && freshToken.isNotEmpty) {
          await _credentialStore.writeApiToken(freshToken);
        }
      } catch (_) {}
    }

    await _credentialStore.writeSessionIssuedAt(nowUtc);
  }

  /// Menyimpan URL dasar Server API Laravel ke SQLite `settings`.
  Future<void> saveApiBaseUrl(String rawUrl, {String? outletId}) async {
    final clean = rawUrl.trim();
    final nowUtc = DateTime.now().toUtc();
    final targetOutlet = outletId ?? InitialLocalSeeder.defaultOutletId;

    await _dbHelper.runInTransaction((txn) async {
      await _upsertSettingInTxn(
        txn,
        outletId: targetOutlet,
        key: 'api_base_url',
        value: clean,
        nowUtc: nowUtc,
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'API_SERVER_CONFIG_CHANGED',
        severity: 'INFO',
        description: clean.isEmpty
            ? 'URL Server API dikosongkan (Mode Lokal Mandiri).'
            : 'URL Server API diperbarui ke: $clean',
        nowUtc: nowUtc,
      );
    });
  }

  /// Memperbarui pengaturan batas waktu kunci sesi otomatis Owner.
  Future<void> updateSessionTimeoutMinutes(int minutes) async {
    final safeMinutes = minutes.clamp(15, 1440);
    final nowUtc = DateTime.now().toUtc();
    await _dbHelper.runInTransaction((txn) async {
      final outletId = await _resolveOutletId(txn);
      await _upsertSettingInTxn(
        txn,
        outletId: outletId,
        key: 'session_timeout_minutes',
        value: '$safeMinutes',
        nowUtc: nowUtc,
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'SECURITY_POLICY_UPDATED',
        severity: 'INFO',
        description:
            'Batas waktu kunci sesi otomatis diatur ke $safeMinutes menit.',
        nowUtc: nowUtc,
      );
    });
  }

  /// Memperbarui nilai konfigurasi sistem melalui Pusat Kendali Owner.
  Future<void> updateSystemConfiguration({
    required String key,
    required String value,
  }) async {
    const allowedEditableKeys = {
      'device_code',
      'multi_device_order_code',
      'strict_status_transition',
      'session_timeout_minutes',
      'api_base_url',
      'business_name',
      'business_address',
      'business_phone',
      'receipt_footer',
    };
    if (!allowedEditableKeys.contains(key)) {
      throw AuthValidationException('Kunci konfigurasi "$key" diproteksi.');
    }

    final nowUtc = DateTime.now().toUtc();
    await _dbHelper.runInTransaction((txn) async {
      final outletId = await _resolveOutletId(txn);
      await _upsertSettingInTxn(
        txn,
        outletId: outletId,
        key: key,
        value: value.trim(),
        nowUtc: nowUtc,
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'CONFIG_KEY_UPDATED',
        severity: 'INFO',
        description: 'Konfigurasi "$key" diperbarui oleh Owner.',
        nowUtc: nowUtc,
      );
    });
  }

  /// Menjalankan pemeriksaan integritas Foreign Key SQLite & optimasi `VACUUM`.
  Future<(bool integrityOk, int totalTables)> runDatabaseMaintenance() async {
    final db = await _dbHelper.database;
    final fkIssues = await db.rawQuery('PRAGMA foreign_key_check');
    final integrityOk = fkIssues.isEmpty;
    await db.execute('VACUUM');

    await _recordSecurityEvent(
      eventType: 'DATABASE_MAINTENANCE_RUN',
      severity: integrityOk ? 'INFO' : 'WARNING',
      description: integrityOk
          ? 'Pemeriksaan integritas Foreign Key (OK) & optimasi VACUUM berhasil dijalankan.'
          : 'Ditemukan ${fkIssues.length} peringatan integritas Foreign Key saat pemeriksaan.',
    );
    return (integrityOk, DatabaseTables.allManagedTables.length);
  }

  /// Memuat seluruh data nyata untuk halaman Pusat Kendali Sistem Owner.
  Future<OwnerSystemControlBundle> loadOwnerSystemControlBundle() async {
    final db = await _dbHelper.database;

    final tableStats = <DatabaseTableStat>[];
    int totalRows = 0;
    for (final table in DatabaseTables.allManagedTables) {
      try {
        final countRes = await db.rawQuery('SELECT COUNT(*) FROM $table');
        final count = (countRes.first.values.first as num?)?.toInt() ?? 0;
        tableStats.add(DatabaseTableStat(tableName: table, rowCount: count));
        totalRows += count;
      } catch (_) {
        tableStats.add(DatabaseTableStat(tableName: table, rowCount: 0));
      }
    }

    final fkIssues = await db.rawQuery('PRAGMA foreign_key_check');

    final settingRows = await db.query(
      DatabaseTables.settings,
      orderBy: 'setting_key ASC',
    );
    final configMap = <String, String>{};
    for (final row in settingRows) {
      final k = row['setting_key'] as String?;
      final v = row['setting_value'] as String?;
      if (k != null && v != null) {
        configMap[k] = v;
      }
    }

    final securityRows = await db.query(
      DatabaseTables.securityAuditLogs,
      orderBy: 'created_at DESC',
      limit: 30,
    );

    final statusChangeRows = await db.query(
      DatabaseTables.orderStatusHistories,
      orderBy: 'changed_at DESC',
      limit: 25,
    );

    final syncLogRows = await db.query(
      DatabaseTables.syncLogs,
      orderBy: 'updated_at DESC',
      limit: 20,
    );

    List<PlatformSavedFile> managedFiles = const [];
    try {
      managedFiles = await PlatformBridge.listSavedBackupFiles();
    } catch (_) {}

    final token = await _credentialStore.readApiToken();
    final failedAttempts =
        int.tryParse(configMap['login_failed_attempts'] ?? '0') ?? 0;
    final lockoutUntil = (configMap['login_lockout_until'] ?? '').isNotEmpty
        ? DateTime.tryParse(configMap['login_lockout_until']!)
        : null;
    final timeoutMinutes =
        int.tryParse(configMap['session_timeout_minutes'] ?? '60') ?? 60;

    DateTime? parseOptDate(String? raw) =>
        (raw != null && raw.isNotEmpty) ? DateTime.tryParse(raw) : null;

    return OwnerSystemControlBundle(
      schemaVersion: AppConstants.databaseVersion,
      totalTablesCount: tableStats.length,
      totalRowsAcrossTables: totalRows,
      foreignKeyIntegrityOk: fkIssues.isEmpty,
      tableStats: tableStats,
      managedFiles: managedFiles,
      configEntries: configMap,
      securityAuditLogs:
          securityRows.map(SecurityAuditLogModel.fromMap).toList(),
      recentOrderChanges:
          statusChangeRows.map(OrderStatusHistoryModel.fromMap).toList(),
      recentSyncLogs: syncLogRows.map(SyncLogModel.fromMap).toList(),
      failedLoginAttempts: failedAttempts,
      lockoutUntil: lockoutUntil,
      sessionTimeoutMinutes: timeoutMinutes,
      hasRemoteToken: token != null && token.isNotEmpty,
      lastLoginAt: parseOptDate(configMap['last_login_at']),
      lastBackupAt: parseOptDate(configMap['last_backup_at']),
      lastSyncedAt: parseOptDate(configMap['last_synced_at']),
    );
  }

  Future<int> _registerFailedAttempt({
    required String outletId,
    required String actorEmail,
    required DateTime nowUtc,
  }) async {
    return _dbHelper.runInTransaction((txn) async {
      final currentStr = await _readSetting(txn, 'login_failed_attempts');
      final nextCount = (int.tryParse(currentStr ?? '0') ?? 0) + 1;

      if (nextCount >= maxLoginAttempts) {
        final lockUntil = nowUtc.add(lockoutDuration);
        await _upsertSettingInTxn(
          txn,
          outletId: outletId,
          key: 'login_failed_attempts',
          value: '0',
          nowUtc: nowUtc,
        );
        await _upsertSettingInTxn(
          txn,
          outletId: outletId,
          key: 'login_lockout_until',
          value: lockUntil.toIso8601String(),
          nowUtc: nowUtc,
        );
        await _insertSecurityAuditInTxn(
          txn,
          eventType: 'LOGIN_LOCKOUT_TRIGGERED',
          severity: 'CRITICAL',
          description:
              'Batas $maxLoginAttempts percobaan gagal terlampaui. Akses dikunci 5 menit.',
          actorEmail: actorEmail,
          nowUtc: nowUtc,
        );
        return 0;
      }

      await _upsertSettingInTxn(
        txn,
        outletId: outletId,
        key: 'login_failed_attempts',
        value: '$nextCount',
        nowUtc: nowUtc,
      );
      await _insertSecurityAuditInTxn(
        txn,
        eventType: 'LOGIN_FAILED',
        severity: 'WARNING',
        description:
            'Percobaan login gagal #$nextCount dari maks $maxLoginAttempts.',
        actorEmail: actorEmail,
        nowUtc: nowUtc,
      );
      return maxLoginAttempts - nextCount;
    });
  }

  Future<void> _resetFailedAttemptsInTxn(
    Transaction txn,
    String outletId,
    DateTime nowUtc,
  ) async {
    await _upsertSettingInTxn(
      txn,
      outletId: outletId,
      key: 'login_failed_attempts',
      value: '0',
      nowUtc: nowUtc,
    );
    await _upsertSettingInTxn(
      txn,
      outletId: outletId,
      key: 'login_lockout_until',
      value: '',
      nowUtc: nowUtc,
    );
  }

  Future<void> _recordSecurityEvent({
    required String eventType,
    required String severity,
    required String description,
    String? actorEmail,
    DateTime? nowUtc,
  }) async {
    final ts = (nowUtc ?? DateTime.now()).toUtc();
    await _dbHelper.runInTransaction((txn) async {
      await _insertSecurityAuditInTxn(
        txn,
        eventType: eventType,
        severity: severity,
        description: description,
        actorEmail: actorEmail,
        nowUtc: ts,
      );
    });
  }

  Future<void> _insertSecurityAuditInTxn(
    Transaction txn, {
    required String eventType,
    required String severity,
    required String description,
    String? actorEmail,
    required DateTime nowUtc,
  }) async {
    final log = SecurityAuditLogModel(
      id: _uuid.v4(),
      eventType: eventType,
      severity: severity,
      description: description,
      actorEmail: actorEmail,
      createdAt: nowUtc,
    );
    await txn.insert(DatabaseTables.securityAuditLogs, log.toMap());
  }

  Future<String?> _readSetting(DatabaseExecutor exec, String key) async {
    final rows = await exec.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: [key],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['setting_value'] as String?;
  }

  Future<void> _upsertSettingInTxn(
    Transaction txn, {
    required String outletId,
    required String key,
    required String value,
    required DateTime nowUtc,
  }) async {
    final rows = await txn.query(
      DatabaseTables.settings,
      columns: ['id'],
      where: 'outlet_id = ? AND setting_key = ?',
      whereArgs: [outletId, key],
      limit: 1,
    );
    if (rows.isEmpty) {
      await txn.insert(DatabaseTables.settings, {
        'id': _uuid.v4(),
        'outlet_id': outletId,
        'setting_key': key,
        'setting_value': value,
        'created_at': nowUtc.toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
        'sync_status': SyncStatus.synced.dbValue,
        'sync_version': 1,
      });
    } else {
      await txn.update(
        DatabaseTables.settings,
        {
          'setting_value': value,
          'updated_at': nowUtc.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [rows.first['id']],
      );
    }
  }

  Future<String> _resolveOutletId(DatabaseExecutor exec) async {
    final rows = await exec.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first['id'] as String;
    return InitialLocalSeeder.defaultOutletId;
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
