import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/security/secure_credential_store.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import '../repositories/auth_repository.dart';
import '../services/api_client_service.dart';
import 'database_provider.dart';

/// Konteks sesi aktif khusus Pemilik Utama (Owner Only).
class ActiveSessionContext {
  const ActiveSessionContext({
    required this.outlet,
    required this.user,
    this.hasRemoteToken = false,
  });

  final OutletModel outlet;
  final UserModel user;
  final bool hasRemoteToken;
}

/// Provider SecureCredentialStore (Android Keystore di produksi, InMemory di pengujian).
final secureCredentialStoreProvider = Provider<SecureCredentialStore>((ref) {
  return const FlutterSecureCredentialStore();
});

/// Provider HTTP Client `Dio` ber-interceptor Sanctum.
final apiClientServiceProvider = Provider<ApiClientService>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  final store = ref.watch(secureCredentialStoreProvider);
  return ApiClientService(dbHelper: dbHelper, credentialStore: store);
});

/// Provider `AuthRepository` (Owner-Only Vault & Security Audit).
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    dbHelper: ref.watch(databaseHelperProvider),
    credentialStore: ref.watch(secureCredentialStoreProvider),
    apiClient: ref.watch(apiClientServiceProvider),
  );
});

/// Menentukan apakah gerbang Login Owner wajib dilewati (aktif penuh di `main.dart` produksi).
final requireLoginGateProvider = Provider<bool>((ref) => false);

/// Memeriksa apakah akun tunggal Pemilik Utama (Owner) telah diinisialisasi.
final ownerSetupCompletedProvider = FutureProvider<bool>((ref) async {
  return ref.watch(authRepositoryProvider).isOwnerSetupCompleted();
});

/// Data lengkap untuk halaman Pusat Kendali Sistem Owner.
final ownerSystemControlProvider =
    FutureProvider<OwnerSystemControlBundle>((ref) async {
  return ref.watch(authRepositoryProvider).loadOwnerSystemControlBundle();
});

/// State sesi autentikasi Owner saat gerbang login aktif.
final authGateSessionProvider =
    AsyncNotifierProvider<AuthGateSessionNotifier, AuthenticatedSession?>(
      AuthGateSessionNotifier.new,
    );

class AuthGateSessionNotifier extends AsyncNotifier<AuthenticatedSession?> {
  @override
  Future<AuthenticatedSession?> build() async {
    return ref.watch(authRepositoryProvider).restoreSession();
  }

  Future<AuthenticatedSession> setupInitialOwner({
    required String name,
    required String email,
    String? phone,
    required String password,
    String? businessName,
  }) async {
    final session = await ref.read(authRepositoryProvider).setupInitialOwner(
          name: name,
          email: email,
          phone: phone,
          password: password,
          businessName: businessName,
        );
    state = AsyncData(session);
    ref.invalidate(ownerSetupCompletedProvider);
    ref.invalidate(activeSessionProvider);
    ref.invalidate(ownerSystemControlProvider);
    return session;
  }

  Future<AuthenticatedSession> login({
    required String email,
    required String password,
  }) async {
    final session = await ref
        .read(authRepositoryProvider)
        .login(email: email, password: password);
    state = AsyncData(session);
    ref.invalidate(ownerSetupCompletedProvider);
    ref.invalidate(activeSessionProvider);
    ref.invalidate(ownerSystemControlProvider);
    return session;
  }

  Future<void> logout({bool revokeAllServerSessions = false}) async {
    await ref
        .read(authRepositoryProvider)
        .logout(revokeAllServerSessions: revokeAllServerSessions);
    state = const AsyncData(null);
    ref.invalidate(activeSessionProvider);
    ref.invalidate(ownerSystemControlProvider);
  }

  Future<void> refreshSession() async {
    final restored = await ref.read(authRepositoryProvider).restoreSession();
    state = AsyncData(restored);
    ref.invalidate(activeSessionProvider);
  }
}

/// URL Server API Laravel yang saat ini dikonfigurasi.
final configuredApiBaseUrlProvider = FutureProvider<String>((ref) async {
  return ref.watch(apiClientServiceProvider).getConfiguredBaseUrl();
});

/// Memuat konteks Pemilik Utama (Owner) & Outlet aktif.
final activeSessionProvider = FutureProvider<ActiveSessionContext>((ref) async {
  final gateSessionAsync = ref.watch(authGateSessionProvider);
  final gateSession = gateSessionAsync.maybeWhen(
    data: (s) => s,
    orElse: () => null,
  );
  if (gateSession != null) {
    return ActiveSessionContext(
      outlet: gateSession.outlet,
      user: gateSession.user,
      hasRemoteToken: gateSession.hasRemoteToken,
    );
  }

  final dbHelper = ref.watch(databaseHelperProvider);
  final db = await dbHelper.database;

  final outletRows = await db.query(
    DatabaseTables.outlets,
    where: 'deleted_at IS NULL AND is_active = 1',
    orderBy: 'created_at ASC',
    limit: 1,
  );

  final userRows = await db.query(
    DatabaseTables.users,
    where: 'role = ? AND deleted_at IS NULL',
    whereArgs: [UserRole.owner.dbValue],
    orderBy: 'created_at ASC',
    limit: 1,
  );

  final now = DateTime.now().toUtc();
  final outlet = outletRows.isNotEmpty
      ? OutletModel.fromMap(outletRows.first)
      : OutletModel(
          id: InitialLocalSeeder.defaultOutletId,
          code: 'OUT-01',
          name: 'LaundryKita Utama',
          createdAt: now,
          updatedAt: now,
        );

  final user = userRows.isNotEmpty
      ? UserModel.fromMap(userRows.first)
      : UserModel(
          id: InitialLocalSeeder.defaultOwnerUserId,
          outletId: outlet.id,
          name: 'Pemilik Utama (Owner)',
          email: 'owner@laundrykita.local',
          passwordHash: '',
          role: UserRole.owner,
          createdAt: now,
          updatedAt: now,
        );

  return ActiveSessionContext(outlet: outlet, user: user);
});
