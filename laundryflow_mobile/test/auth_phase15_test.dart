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

  group('Fase 15+ Keamanan OWNER ONLY (Aktivasi Satu-Kali, Rate-Limit, Timeout, & Pusat Kendali)', () {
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

    test(
      'Tanpa password default, aktivasi satu-kali mengunci pendaftaran kedua, memblokir brute-force 5x, mengecek timeout sesi, & memuat Pusat Kendali Owner',
      () async {
        final apiClient = ApiClientService(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
        );
        final authRepo = AuthRepository(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
          apiClient: apiClient,
        );

        // 1. Sebelum aktivasi: belum selesai setup & login dengan password apa pun ditolak
        expect(await authRepo.isOwnerSetupCompleted(), isFalse);
        await expectLater(
          () => authRepo.login(
            email: 'owner@laundrykita.local',
            password: '123456',
          ),
          throwsA(isA<AuthValidationException>()),
        );

        // 2. Password lemah ditolak saat aktivasi Owner
        await expectLater(
          () => authRepo.setupInitialOwner(
            name: 'Mohamad Owner',
            email: 'owner@laundrykita.id',
            password: 'lemah',
          ),
          throwsA(isA<AuthValidationException>()),
        );

        // 3. Aktivasi satu-kali dengan password kuat berhasil
        final t0 = DateTime.utc(2026, 12, 8, 2, 0, 0);
        final session = await authRepo.setupInitialOwner(
          name: 'Mohamad Owner',
          email: 'owner@laundrykita.id',
          password: 'OwnerVault#2026',
          businessName: 'LaundryKita Eksklusif',
          referenceNow: t0,
        );
        expect(await authRepo.isOwnerSetupCompleted(), isTrue);
        expect(session.user.role, equals(UserRole.owner));
        expect(session.outlet.name, equals('LaundryKita Eksklusif'));

        // 4. Percobaan pendaftaran akun kedua WAJIB DITOLAK PERMANEN
        await expectLater(
          () => authRepo.setupInitialOwner(
            name: 'Akun Kedua',
            email: 'dua@laundrykita.id',
            password: 'SecondVault#2026',
          ),
          throwsA(isA<AuthValidationException>()),
        );

        // 5. Uji Session Timeout: setelah 65 menit (melebihi default 60 menit) sesi otomatis hangus
        final validRestored = await authRepo.restoreSession(
          referenceNow: t0.add(const Duration(minutes: 30)),
        );
        expect(validRestored, isNotNull);

        final expiredRestored = await authRepo.restoreSession(
          referenceNow: t0.add(const Duration(minutes: 65)),
        );
        expect(expiredRestored, isNull);

        // 6. Uji Pembatasan Percobaan Login (5x salah -> kunci sementara 5 menit)
        for (var i = 0; i < 5; i++) {
          await expectLater(
            () => authRepo.login(
              email: 'owner@laundrykita.id',
              password: 'SalahPassword123',
              referenceNow: t0.add(const Duration(hours: 2)),
            ),
            throwsA(isA<AuthValidationException>()),
          );
        }

        // Meski memasukkan password BENAR saat masih dalam masa kunci 5 menit, tetap ditolak!
        await expectLater(
          () => authRepo.login(
            email: 'owner@laundrykita.id',
            password: 'OwnerVault#2026',
            referenceNow: t0.add(const Duration(hours: 2, minutes: 2)),
          ),
          throwsA(isA<AuthValidationException>()),
        );

        // Setelah masa kunci 5 menit lewat, login dengan password benar berhasil kembali
        final relogin = await authRepo.login(
          email: 'owner@laundrykita.id',
          password: 'OwnerVault#2026',
          referenceNow: t0.add(const Duration(hours: 2, minutes: 6)),
        );
        expect(relogin.user.email, equals('owner@laundrykita.id'));

        // 7. Uji Pusat Kendali Sistem Owner (Database 14 tabel, Integritas FK, & Audit Log)
        final controlBundle = await authRepo.loadOwnerSystemControlBundle();
        expect(controlBundle.totalTablesCount, equals(14));
        expect(controlBundle.foreignKeyIntegrityOk, isTrue);
        expect(controlBundle.securityAuditLogs, isNotEmpty);

        // 8. Rotasi password kuat & logout
        await authRepo.changePassword(
          userId: relogin.user.id,
          currentPassword: 'OwnerVault#2026',
          newPassword: 'RotatedVault#2027',
        );
        await authRepo.logout();
        expect(await authRepo.restoreSession(), isNull);
      },
    );

    test(
      'Login Online Owner ke Laravel Sanctum menyimpan token & mengizinkan login Offline sesudahnya, serta menolak role non-owner dari server',
      () async {
        final mockDio = Dio();
        mockDio.httpClientAdapter = _MockSanctumHttpAdapter((options) {
          if (options.path.endsWith('/api/v1/auth/login')) {
            final payload = jsonEncode({
              'success': true,
              'data': {
                'token': '1|sanctum_owner_token_xyz',
                'user': {
                  'id': InitialLocalSeeder.defaultOwnerUserId,
                  'outlet_id': InitialLocalSeeder.defaultOutletId,
                  'name': 'Owner Pusat Server',
                  'email': 'owner@laundrykita.id',
                  'role': 'owner',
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

        final onlineSession = await authRepo.login(
          email: 'owner@laundrykita.id',
          password: 'OwnerPass#2026',
        );
        expect(onlineSession.hasRemoteToken, isTrue);
        expect(onlineSession.user.role, equals(UserRole.owner));
        expect(
          await credentialStore.readApiToken(),
          equals('1|sanctum_owner_token_xyz'),
        );

        // Simulasikan perangkat OFFLINE penuh -> Owner tetap bisa masuk dengan hash lokal
        mockDio.httpClientAdapter = _MockSanctumHttpAdapter((options) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'No internet connection',
          );
        });

        await authRepo.logout();
        final offlineSession = await authRepo.login(
          email: 'owner@laundrykita.id',
          password: 'OwnerPass#2026',
        );
        expect(offlineSession.user.name, equals('Owner Pusat Server'));
        expect(offlineSession.user.role, equals(UserRole.owner));
      },
    );
  });

  testWidgets(
    'UI Owner-Only: Gerbang Login melindungi Dashboard, masuk ke Pusat Kendali Sistem Owner, dan Logout mengunci kembali aplikasi',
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
      late OwnerSystemControlBundle liveControlBundle;
      final store = InMemorySecureCredentialStore();
      final fixedTime = DateTime(2026, 12, 8, 9, 0);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final apiClient = ApiClientService(
          dbHelper: testDbHelper,
          credentialStore: store,
        );
        final authRepo = AuthRepository(
          dbHelper: testDbHelper,
          credentialStore: store,
          apiClient: apiClient,
        );
        validSession = await authRepo.setupInitialOwner(
          name: 'Mohamad Owner',
          email: 'owner@laundrykita.id',
          password: 'OwnerVault#2026',
          referenceNow: fixedTime,
        );
        liveHealth = await testDbHelper.getHealthSummary();
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);
        liveControlBundle = await authRepo.loadOwnerSystemControlBundle();
        await store.clearSession();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await testDbHelper.close();
        });
      });

      final container = ProviderContainer(
        overrides: [
          requireLoginGateProvider.overrideWithValue(true),
          databaseHelperProvider.overrideWithValue(testDbHelper),
          secureCredentialStoreProvider.overrideWithValue(store),
          databaseHealthProvider.overrideWith((ref) async => liveHealth),
          dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
          ownerSetupCompletedProvider.overrideWith((ref) async => true),
          ownerSystemControlProvider.overrideWith(
            (ref) async => liveControlBundle,
          ),
          liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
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

      // 1. Belum login -> terkunci di layar Login Khusus Owner (tanpa tombol registrasi publik)
      expect(find.text('Masuk Dashboard Owner'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'owner@laundrykita.id',
      );
      await tester.enterText(
        find.byType(TextFormField).last,
        'OwnerVault#2026',
      );
      await tester.tap(find.text('Masuk Dashboard Owner'));
      await tester.pumpAndSettle();

      // 2. Masuk ke Beranda Owner -> kartu Pusat Kendali Sistem Owner tampil
      expect(find.text('Pusat Kendali Sistem Owner'), findsOneWidget);
      await tester.tap(find.text('Buka Semua'));
      await tester.pumpAndSettle();

      // 3. Verifikasi 5 Tab Pusat Kendali Sistem Owner
      expect(
        find.text('Manajemen Modul Aplikasi LaundryKita'),
        findsOneWidget,
      );

      // 4. Buka Drawer -> Profil Owner -> tidak ada tombol Tambah Staf -> Keluar Sesi
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      final drawerProfileItem = find.descendant(
        of: find.byType(Drawer),
        matching: find.text(AppRoutes.allMenus[10].title),
      );
      await tester.scrollUntilVisible(
        drawerProfileItem,
        150,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(drawerProfileItem);
      await tester.pumpAndSettle();

      expect(find.text('+ Tambah Staf'), findsNothing);
      expect(find.text('Akses Tunggal Owner-Only'), findsOneWidget);

      await tester.tap(find.text('Keluar Sesi'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Keluar Sesi'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk Dashboard Owner'), findsOneWidget);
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
  Future<void> logout({bool revokeAllServerSessions = false}) async {
    state = const AsyncData(null);
  }
}
