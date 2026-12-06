import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/security/secure_credential_store.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import '../repositories/auth_repository.dart';
import '../services/api_client_service.dart';
import 'database_provider.dart';

/// Konteks sesi aktif di aplikasi (Outlet aktif & Pengguna aktif).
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

/// Provider SecureCredentialStore (menggunakan Android Keystore di produksi,
/// dan dapat di-override dengan `InMemorySecureCredentialStore` pada pengujian).
final secureCredentialStoreProvider = Provider<SecureCredentialStore>((ref) {
  return const FlutterSecureCredentialStore();
});

/// Provider HTTP Client `Dio` ber-interceptor Sanctum.
final apiClientServiceProvider = Provider<ApiClientService>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  final store = ref.watch(secureCredentialStoreProvider);
  return ApiClientService(dbHelper: dbHelper, credentialStore: store);
});

/// Provider `AuthRepository`.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    dbHelper: ref.watch(databaseHelperProvider),
    credentialStore: ref.watch(secureCredentialStoreProvider),
    apiClient: ref.watch(apiClientServiceProvider),
  );
});

/// Menentukan apakah gerbang Login wajib dilewati (aktif penuh di `main.dart` produksi,
/// dan opsional di widget test modul spesifik).
final requireLoginGateProvider = Provider<bool>((ref) => false);

/// State sesi autentikasi saat gerbang login aktif.
final authGateSessionProvider =
    AsyncNotifierProvider<AuthGateSessionNotifier, AuthenticatedSession?>(
      AuthGateSessionNotifier.new,
    );

class AuthGateSessionNotifier extends AsyncNotifier<AuthenticatedSession?> {
  @override
  Future<AuthenticatedSession?> build() async {
    return ref.watch(authRepositoryProvider).restoreSession();
  }

  Future<AuthenticatedSession> login({
    required String email,
    required String password,
  }) async {
    final session = await ref
        .read(authRepositoryProvider)
        .login(email: email, password: password);
    state = AsyncData(session);
    ref.invalidate(activeSessionProvider);
    ref.invalidate(initialPinHintProvider);
    return session;
  }

  Future<void> logout() async {
    await ref.read(authRepositoryProvider).logout();
    state = const AsyncData(null);
    ref.invalidate(activeSessionProvider);
  }

  Future<void> refreshSession() async {
    final restored = await ref.read(authRepositoryProvider).restoreSession();
    state = AsyncData(restored);
    ref.invalidate(activeSessionProvider);
  }
}

/// Petunjuk PIN awal instalasi offline pertama (otomatis nonaktif setelah password diubah).
final initialPinHintProvider = FutureProvider<bool>((ref) async {
  return ref.watch(authRepositoryProvider).shouldShowInitialPinHint();
});

/// URL Server API Laravel yang saat ini dikonfigurasi.
final configuredApiBaseUrlProvider = FutureProvider<String>((ref) async {
  return ref.watch(apiClientServiceProvider).getConfiguredBaseUrl();
});

/// Daftar seluruh akun pengguna pada outlet aktif (untuk manajemen staf oleh Owner).
final outletStaffUsersProvider = FutureProvider<List<UserModel>>((ref) async {
  final session = await ref.watch(activeSessionProvider.future);
  return ref.watch(authRepositoryProvider).getOutletUsers(session.outlet.id);
});

/// Memuat konteks pengguna & outlet aktif:
/// memprioritaskan sesi yang sedang login di `authGateSessionProvider`, dengan fallback
/// ke pengguna lokal aktif di SQLite.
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
    where: 'deleted_at IS NULL AND is_active = 1',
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
          name: 'Pemilik Usaha (Owner)',
          email: 'owner@laundrykita.local',
          passwordHash: '',
          role: UserRole.owner,
          createdAt: now,
          updatedAt: now,
        );

  return ActiveSessionContext(outlet: outlet, user: user);
});
