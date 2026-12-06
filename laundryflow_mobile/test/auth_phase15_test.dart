import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/core/router/app_routes.dart';
import 'package:laundryflow/core/security/secure_credential_store.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/auth_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/services/api_client_service.dart';

/// Mock HttpClientAdapter Dio untuk menyimulasikan respons server Laravel Sanctum di pengujian.
class _MockSanctumHttpAdapter implements HttpClientAdapter {
  _MockSanctumHttpAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 15 AuthRepository (Offline SQLite + Online Sanctum + 4 Role RBAC)', () {
    late DatabaseHelper dbHelper;
    late InMemorySecureCredentialStore credentialStore;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      credentialStore = InMemorySecureCredentialStore();
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('Login offline, tolak password salah, ubah password ter-hash, kelola staf 4 role, dan logout', () async {
      final apiClient = ApiClientService(
        dbHelper: dbHelper,
        credentialStore: credentialStore,
      );
      final authRepo = AuthRepository(
        dbHelper: dbHelper,
        credentialStore: credentialStore,
        apiClient: apiClient,
      );

      // 1. Password salah wajib ditolak
      await expectLater(
        () => authRepo.login(
          email: 'owner@laundrykita.local',
          password: 'salah',
        ),
        throwsA(isA<AuthValidationException>()),
      );

      // 2. Login offline dengan kredensial awal Owner
      final session = await authRepo.login(
        email: 'owner@laundrykita.local',
        password: InitialLocalSeeder.initialBootstrapPin,
      );
      expect(session.user.role, equals(UserRole.owner));
      expect(await credentialStore.readActiveUserId(), equals(session.user.id));

      // 3. Pemulihan sesi otomatis saat aplikasi dibuka ulang tanpa internet
      final restored = await authRepo.restoreSession();
      expect(restored, isNotNull);
      expect(restored!.user.email, equals('owner@laundrykita.local'));

      // 4. Ubah password -> petunjuk PIN awal dimatikan & password lama ditolak
      await authRepo.changePassword(
        userId: session.user.id,
        currentPassword: InitialLocalSeeder.initialBootstrapPin,
        newPassword: 'OwnerBaru2026!',
      );
      expect(await authRepo.shouldShowInitialPinHint(), isFalse);
      await expectLater(
        () => authRepo.login(
          email: 'owner@laundrykita.local',
          password: InitialLocalSeeder.initialBootstrapPin,
        ),
        throwsA(isA<AuthValidationException>()),
      );

      // 5. Buat akun Kasir & Operator, lalu uji hak akses role & nonaktifkan staf
      final kasir = await authRepo.createStaffUser(
        outletId: session.outlet.id,
        name: 'Sari Kasir',
        email: 'kasir1@laundrykita.local',
        password: 'KasirPass123',
        role: UserRole.kasir,
      );
      final operatorUser = await authRepo.createStaffUser(
        outletId: session.outlet.id,
        name: 'Bambang Operator',
        email: 'op1@laundrykita.local',
        password: 'OpPass123',
        role: UserRole.operatorLaundry,
      );

      expect(kasir.role.canCreateTransactions, isTrue);
      expect(kasir.role.canViewFinancialReports, isFalse);
      expect(operatorUser.role.canCreateTransactions, isFalse);
      expect(operatorUser.role.canUpdateLaundryProcess, isTrue);

      await authRepo.toggleStaffActive(
        targetUserId: kasir.id,
        currentUserId: session.user.id,
        isActive: false,
      );
      await expectLater(
        () => authRepo.login(
          email: 'kasir1@laundrykita.local',
          password: 'KasirPass123',
        ),
        throwsA(isA<AuthValidationException>()),
      );

      // 6. Logout membersihkan penyimpanan sesi
      await authRepo.logout();
      expect(await authRepo.restoreSession(), isNull);
    });

    test('Login Online ke Laravel Sanctum menyimpan token di SecureStorage & mengizinkan login Offline sesudahnya', () async {
      final mockDio = Dio();
      mockDio.httpClientAdapter = _MockSanctumHttpAdapter((options) {
        if (options.path.endsWith('/api/v1/auth/login')) {
          final payload = jsonEncode({
            'success': true,
            'data': {
              'token': '1|sanctum_secret_token_xyz',
              'user': {
                'id': '11111111-2222-4333-8444-555555555555',
                'outlet_id': InitialLocalSeeder.defaultOutletId,
                'name': 'Admin Pusat Server',
                'email': 'admin@laundrykita.id',
                'role': 'admin',
              },
              'outlet': {
                'id': InitialLocalSeeder.defaultOutletId,
                'code': 'OUT-01',
                'name': 'LaundryKita Server Pusat',
              },
            },
          });
          return ResponseBody.fromString(
            payload,
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'Offline network simulation',
        );
      });

      final apiClient = ApiClientService(
        dbHelper: dbHelper,
        credentialStore: credentialStore,
        customDio: mockDio,
      );
      final authRepo = AuthRepository(
        dbHelper: dbHelper,
        credentialStore: credentialStore,
        apiClient: apiClient,
      );

      await authRepo.saveApiBaseUrl('http://127.0.0.1:8000');

      // 1. Login Online berhasil -> token Sanctum tersimpan & akun tersalin ter-hash di SQLite
      final onlineSession = await authRepo.login(
        email: 'admin@laundrykita.id',
        password: 'AdminPass123!',
      );
      expect(onlineSession.hasRemoteToken, isTrue);
      expect(onlineSession.user.role, equals(UserRole.admin));
      expect(
        await credentialStore.readApiToken(),
        equals('1|sanctum_secret_token_xyz'),
      );

      // 2. Simulasikan perangkat menjadi OFFLINE penuh lalu user logout & login ulang tanpa internet!
      mockDio.httpClientAdapter = _MockSanctumHttpAdapter((options) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'No internet connection',
        );
      });

      await authRepo.logout();
      final offlineFallbackSession = await authRepo.login(
        email: 'admin@laundrykita.id',
        password: 'AdminPass123!',
      );
      expect(offlineFallbackSession.user.name, equals('Admin Pusat Server'));
      expect(offlineFallbackSession.user.role, equals(UserRole.admin));
    });
  });

  testWidgets(
    'Fase 15 UI: Gerbang Login mengarahkan user belum login ke LoginScreen, berhasil masuk ke Dashboard, dan Logout kembali ke LoginScreen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late DatabaseHelper testDbHelper;
      late DatabaseHealthSummary liveHealth;
      late DashboardSummaryData liveDashboard;
      late AuthenticatedSession validSession;
      final store = InMemorySecureCredentialStore();
      final fixedTime = DateTime(2026, 11, 27, 1, 0);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        liveHealth = await testDbHelper.getHealthSummary();
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);

        final apiClient = ApiClientService(
          dbHelper: testDbHelper,
          credentialStore: store,
        );
        final authRepo = AuthRepository(
          dbHelper: testDbHelper,
          credentialStore: store,
          apiClient: apiClient,
        );
        // Verifikasi login nyata di runAsync lalu reset store agar UI mulai dari layar Login
        validSession = await authRepo.login(
          email: 'owner@laundrykita.local',
          password: InitialLocalSeeder.initialBootstrapPin,
        );
        await store.clearSession();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await testDbHelper.close();
        });
      });

      // Gunakan notifier kustom di widget test agar transisi login/logout tidak memblokir FakeAsync FFI
      final container = ProviderContainer(
        overrides: [
          requireLoginGateProvider.overrideWithValue(true),
          databaseHelperProvider.overrideWithValue(testDbHelper),
          secureCredentialStoreProvider.overrideWithValue(store),
          databaseHealthProvider.overrideWith((ref) async => liveHealth),
          dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
          liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
          initialPinHintProvider.overrideWith((ref) async => true),
          outletStaffUsersProvider.overrideWith(
            (ref) async => [validSession.user],
          ),
          connectivityStatusProvider.overrideWith(
            (ref) => Stream.value(ConnectionStateInfo.offline),
          ),
          authGateSessionProvider.overrideWith(
            () => _TestAuthGateNotifier(validSession),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const LaundryKitaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Belum login -> otomatis diarahkan ke LoginScreen
      expect(find.text('Masuk Aplikasi'), findsOneWidget);
      expect(find.text('Isi Akun Awal'), findsOneWidget);

      await tester.tap(find.text('Isi Akun Awal'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Masuk Aplikasi'));
      await tester.pumpAndSettle();

      // 2. Berhasil masuk ke Dashboard
      expect(find.text('Ringkasan Keuangan Hari Ini'), findsOneWidget);

      // 3. Buka Drawer -> Profil Pengguna -> Keluar Sesi -> kembali ke LoginScreen
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(AppRoutes.allMenus[10].title),
        150,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text(AppRoutes.allMenus[10].title));
      await tester.pumpAndSettle();

      expect(find.text('Kelola Pengguna & Role Outlet'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Keluar Sesi'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Keluar Sesi'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Keluar Sesi'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk Aplikasi'), findsOneWidget);
    },
  );
}

class _TestAuthGateNotifier extends AuthGateSessionNotifier {
  _TestAuthGateNotifier(this._validSession);
  final AuthenticatedSession _validSession;

  @override
  Future<AuthenticatedSession?> build() async => null;

  @override
  Future<AuthenticatedSession> login({
    required String email,
    required String password,
  }) async {
    state = AsyncData(_validSession);
    return _validSession;
  }

  @override
  Future<void> logout() async {
    state = const AsyncData(null);
  }
}
