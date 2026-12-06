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
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/backup_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/process_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/providers/settings_provider.dart';
import 'package:laundryflow/providers/sync_provider.dart';
import 'package:laundryflow/repositories/auth_repository.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/expense_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/repositories/settings_repository.dart';
import 'package:laundryflow/services/api_client_service.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';

class _MockSyncAdapter implements HttpClientAdapter {
  _MockSyncAdapter(this._handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Map<String, dynamic>? jsonBody,
  ) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic>? decodedBody;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      if (bytes.isNotEmpty) {
        final raw = utf8.decode(bytes);
        final parsed = jsonDecode(raw);
        if (parsed is Map<String, dynamic>) {
          decodedBody = parsed;
        }
      }
    }
    return _handler(options, decodedBody);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 16 SyncEngineService (Outbox Push FK Order + Backoff + Delta Pull)', () {
    late DatabaseHelper dbHelper;
    late InMemorySecureCredentialStore credentialStore;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      credentialStore = InMemorySecureCredentialStore();
      await credentialStore.writeApiToken('1|test_sanctum_sync_token');
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test(
      'Outbox Push mengirim sesuai urutan FK (Customer -> Order -> Child/Payment), mencatat SyncLog, dan Delta Pull tidak menimpa data lokal pending',
      () async {
        final customerRepo = CustomerRepository(dbHelper);
        final serviceRepo = ServiceRepository(dbHelper);
        final orderRepo = OrderRepository(dbHelper);
        final expenseRepo = ExpenseRepository(dbHelper);

        // 1. Buat transaksi lengkap secara Offline
        final customerA = await customerRepo.createCustomer(
          name: 'Rina Marlina',
          phone: '081277778888',
          address: 'Jl. Melati No. 5',
        );
        final cuciReguler = (await serviceRepo.getServices(
          searchQuery: 'Cuci Reguler',
        ))
            .first;

        final createdOrder = await orderRepo.createOrder(
          customer: customerA,
          items: [DraftOrderItemInput(service: cuciReguler, weightKg: 4.0)],
          initialPaymentAmount: 28000,
          paymentMethod: PaymentMethod.qris,
          staffName: 'Kasir Offline',
        );
        await expenseRepo.createExpense(
          title: 'Beli Plastik Packing',
          category: ExpenseCategory.plastik,
          amount: 25000,
          expenseDate: DateTime.now(),
          staffName: 'Owner',
        );

        final capturedPushEntityOrder = <String>[];
        const remoteCustomerId = '99999999-1111-4222-8333-444444444444';
        const remoteOrderId = '99999999-5555-4666-8777-888888888888';
        const remotePaymentId = '99999999-aaaa-4bbb-8ccc-dddddddddddd';

        final mockDio = Dio();
        mockDio.httpClientAdapter = _MockSyncAdapter((options, body) async {
          if (options.path.endsWith('/api/v1/sync/push')) {
            final ops = (body?['operations'] as List<dynamic>?) ?? const [];
            final results = <Map<String, dynamic>>[];
            for (final rawOp in ops) {
              final op = rawOp as Map<String, dynamic>;
              capturedPushEntityOrder.add(op['entity_type'] as String);
              results.add({
                'idempotency_key': op['idempotency_key'],
                'entity_type': op['entity_type'],
                'entity_id': op['entity_id'],
                'status': 'synced',
              });
            }
            return _jsonResponse({
              'success': true,
              'data': {
                'server_time': '2026-11-27T02:00:00Z',
                'results': results,
              },
            });
          }

          if (options.path.endsWith('/api/v1/sync/pull')) {
            // Simulasikan server mengirim:
            // (a) Pelanggan + Pesanan + Pembayaran baru dari perangkat Kasir 2
            // (b) Data lama untuk pelanggan lokal yang masih berstatus pending (TIDAK BOLEH menimpa!)
            return _jsonResponse({
              'success': true,
              'data': {
                'server_time': '2026-11-27T02:05:00Z',
                'outlet': {
                  'id': InitialLocalSeeder.defaultOutletId,
                  'code': 'OUT-01',
                  'name': 'LaundryKita Utama',
                  'is_active': true,
                  'sync_version': 1,
                },
                'customers': [
                  {
                    'id': remoteCustomerId,
                    'outlet_id': InitialLocalSeeder.defaultOutletId,
                    'name': 'Pelanggan Dari Kasir 2',
                    'phone': '081900001111',
                    'address': 'Jl. Sudirman 88',
                    'sync_version': 1,
                    'created_at': '2026-11-27T01:50:00Z',
                    'updated_at': '2026-11-27T01:50:00Z',
                  },
                ],
                'services': const [],
                'orders': [
                  {
                    'id': remoteOrderId,
                    'outlet_id': InitialLocalSeeder.defaultOutletId,
                    'order_number': 'LK-20261127-K2-0001',
                    'customer_id': remoteCustomerId,
                    'customer_name_snapshot': 'Pelanggan Dari Kasir 2',
                    'customer_phone_snapshot': '081900001111',
                    'created_by_name': 'Kasir 2',
                    'transaction_date': '2026-11-27T01:55:00Z',
                    'estimated_completion_at': '2026-11-29T01:55:00Z',
                    'laundry_status': 'washing',
                    'subtotal_amount': 35000,
                    'additional_fee': 0,
                    'discount_amount': 0,
                    'total_amount': 35000,
                    'paid_amount': 15000,
                    'remaining_amount': 20000,
                    'payment_status': 'partial',
                    'sync_version': 1,
                  },
                ],
                'order_items': [
                  {
                    'id': '99999999-eeee-4fff-8000-111111111111',
                    'order_id': remoteOrderId,
                    'service_id': cuciReguler.id,
                    'service_name_snapshot': cuciReguler.name,
                    'unit_type': 'kg',
                    'weight_kg': 5.0,
                    'quantity': 0,
                    'unit_price': 7000,
                    'subtotal': 35000,
                    'sync_version': 1,
                  },
                ],
                'order_status_histories': const [],
                'payments': [
                  {
                    'id': remotePaymentId,
                    'outlet_id': InitialLocalSeeder.defaultOutletId,
                    'order_id': remoteOrderId,
                    'amount': 15000,
                    'payment_method': 'transfer',
                    'payment_type': 'dp',
                    'payment_date': '2026-11-27T01:55:00Z',
                    'received_by_name': 'Kasir 2',
                    'sync_version': 1,
                  },
                ],
                'expenses': const [],
                'settings': const [],
              },
            });
          }

          throw DioException.connectionError(
            requestOptions: options,
            reason: 'Unexpected endpoint',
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

        final syncEngine = SyncEngineService(
          dbHelper: dbHelper,
          apiClient: apiClient,
        );

        final beforeStats = await syncEngine.getOverviewStats();
        expect(beforeStats.pendingCount, greaterThanOrEqualTo(5));

        final summary = await syncEngine.synchronize(forceManualRetry: true);
        expect(summary.executed, isTrue);
        expect(summary.failedCount, equals(0));
        expect(summary.pushedCount, equals(beforeStats.pendingCount));
        expect(summary.pulledCount, greaterThanOrEqualTo(4));

        // Pastikan urutan pengiriman menghormati hierarki Foreign Key:
        // customers muncul sebelum orders, dan orders muncul sebelum order_items & payments
        final customerIdx = capturedPushEntityOrder.indexOf('customers');
        final orderIdx = capturedPushEntityOrder.indexOf('orders');
        final itemIdx = capturedPushEntityOrder.indexOf('order_items');
        final paymentIdx = capturedPushEntityOrder.indexOf('payments');
        expect(customerIdx, lessThan(orderIdx));
        expect(orderIdx, lessThan(itemIdx));
        expect(orderIdx, lessThan(paymentIdx));

        // Pastikan data lokal yang sudah terkirim berubah menjadi `synced`
        final syncedOrder = await orderRepo.getOrderDetail(createdOrder.order.id);
        expect(syncedOrder!.order.syncStatus, equals(SyncStatus.synced));

        // Pastikan data dari Kasir 2 (Delta Pull) masuk ke SQLite lokal secara utuh
        final pulledOrder = await orderRepo.getOrderDetail(remoteOrderId);
        expect(pulledOrder, isNotNull);
        expect(pulledOrder!.order.orderNumber, equals('LK-20261127-K2-0001'));
        expect(pulledOrder.order.paidAmount, equals(15000));
        expect(pulledOrder.payments.length, equals(1));

        // Uji perlindungan data lokal `pending`: ubah nama pelanggan lokal secara offline,
        // lalu simulasikan pull server dengan nama lama -> perubahan lokal WAJIB terjaga!
        await customerRepo.updateCustomer(
          customerId: remoteCustomerId,
          name: 'Nama Editan Lokal Kasir 1 (Pending)',
          phone: '081900001111',
        );

        mockDio.close();
        final protectDio = Dio();
        protectDio.httpClientAdapter = _MockSyncAdapter((options, body) async {
          if (options.path.endsWith('/api/v1/sync/push')) {
            // Simulasikan item belum diproses di push ini (misal antrean baru masuk saat pull)
            return _jsonResponse({
              'success': true,
              'data': {'server_time': '2026-11-27T02:10:00Z', 'results': const []},
            });
          }
          return _jsonResponse({
            'success': true,
            'data': {
              'server_time': '2026-11-27T02:10:00Z',
              'customers': [
                {
                  'id': remoteCustomerId,
                  'outlet_id': InitialLocalSeeder.defaultOutletId,
                  'name': 'Nama Lama Server Tidak Boleh Menimpa',
                  'phone': '081900001111',
                  'sync_version': 1,
                },
              ],
            },
          });
        });

        final protectEngine = SyncEngineService(
          dbHelper: dbHelper,
          apiClient: ApiClientService(
            dbHelper: dbHelper,
            credentialStore: credentialStore,
            customDio: protectDio,
          ),
        );
        await protectEngine.synchronize(forceManualRetry: false);

        final checkProtected = await customerRepo.getCustomerDetail(remoteCustomerId);
        expect(
          checkProtected!.customer.name,
          equals('Nama Editan Lokal Kasir 1 (Pending)'),
        );
      },
    );

    test(
      'Kegagalan jaringan menjadwalkan Exponential Backoff tanpa menghapus data lokal, lalu berhasil saat jaringan pulih',
      () async {
        final customerRepo = CustomerRepository(dbHelper);
        final created = await customerRepo.createCustomer(
          name: 'Hendra Wijaya',
          phone: '081255556666',
        );

        bool serverOnline = false;
        final mockDio = Dio();
        mockDio.httpClientAdapter = _MockSyncAdapter((options, body) async {
          if (!serverOnline) {
            throw DioException.connectionError(
              requestOptions: options,
              reason: 'Simulated offline socket failure',
            );
          }
          if (options.path.endsWith('/api/v1/sync/push')) {
            final ops = (body?['operations'] as List<dynamic>?) ?? const [];
            return _jsonResponse({
              'success': true,
              'data': {
                'server_time': '2026-11-27T03:00:00Z',
                'results': [
                  for (final raw in ops)
                    {
                      'idempotency_key':
                          (raw as Map<String, dynamic>)['idempotency_key'],
                      'entity_type': raw['entity_type'],
                      'entity_id': raw['entity_id'],
                      'status': 'synced',
                    },
                ],
              },
            });
          }
          return _jsonResponse({
            'success': true,
            'data': {'server_time': '2026-11-27T03:00:00Z'},
          });
        });

        final apiClient = ApiClientService(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
          customDio: mockDio,
        );
        await AuthRepository(
          dbHelper: dbHelper,
          credentialStore: credentialStore,
          apiClient: apiClient,
        ).saveApiBaseUrl('http://127.0.0.1:8000');

        final engine = SyncEngineService(
          dbHelper: dbHelper,
          apiClient: apiClient,
        );

        final t0 = DateTime.utc(2026, 11, 27, 3, 0, 0);

        // 1. Percobaan pertama saat jaringan mati -> gagal aman + jadwal retry +5 detik
        final firstRun = await engine.synchronize(
          forceManualRetry: false,
          referenceNow: t0,
        );
        expect(firstRun.hasErrors, isTrue);
        expect(firstRun.failedCount, equals(1));

        // Data pelanggan lokal tetap 100% aman di SQLite!
        final localCust = await customerRepo.getCustomerDetail(created.id);
        expect(localCust, isNotNull);
        expect(localCust!.customer.name, equals('Hendra Wijaya'));

        final statsAfterFail = await engine.getOverviewStats();
        expect(statsAfterFail.failedCount, equals(1));
        expect(statsAfterFail.recentLogs.first.status, equals('failed'));
        expect(statsAfterFail.recentLogs.first.retryCount, equals(1));

        // 2. Server kembali online pada t0 + 2 detik (belum melewati backoff 5 detik) -> auto-sync menghormati jadwal
        serverOnline = true;
        final earlyAutoRun = await engine.synchronize(
          forceManualRetry: false,
          referenceNow: t0.add(const Duration(seconds: 2)),
        );
        expect(earlyAutoRun.pushedCount, equals(0));

        // 3. Auto-sync pada t0 + 6 detik (melewati backoff 5 detik) -> berhasil terkirim!
        final retrySuccessRun = await engine.synchronize(
          forceManualRetry: false,
          referenceNow: t0.add(const Duration(seconds: 6)),
        );
        expect(retrySuccessRun.hasErrors, isFalse);
        expect(retrySuccessRun.pushedCount, equals(1));

        final finalStats = await engine.getOverviewStats();
        expect(finalStats.pendingCount, equals(0));
        expect(finalStats.failedCount, equals(0));
        expect(finalStats.syncedCount, equals(1));
      },
    );
  });

  testWidgets(
    'Fase 16 UI: Panel Sinkronisasi Cloud di Pengaturan menampilkan status, tombol Sinkronkan Sekarang, dan Log Sinkronisasi',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late DatabaseHelper testDbHelper;
      late DatabaseHealthSummary liveHealth;
      late ActiveSessionContext liveSession;
      late DashboardSummaryData liveDashboard;
      late BusinessReceiptProfile liveReceipt;
      final fixedTime = DateTime(2026, 11, 27, 1, 15);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final db = await testDbHelper.database;
        final outlet = OutletModel.fromMap(
          (await db.query(DatabaseTables.outlets, limit: 1)).first,
        );
        final user = UserModel.fromMap(
          (await db.query(DatabaseTables.users, limit: 1)).first,
        );
        liveSession = ActiveSessionContext(outlet: outlet, user: user);
        liveHealth = await testDbHelper.getHealthSummary();
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);
        liveReceipt = await SettingsRepository(
          testDbHelper,
        ).loadBusinessReceiptProfile();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await testDbHelper.close();
        });
      });

      final sampleLog = SyncLogModel(
        id: 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee',
        outletId: InitialLocalSeeder.defaultOutletId,
        deviceId: 'K1',
        entityType: 'orders',
        entityId: '11111111-2222-4333-8444-555555555555',
        action: 'upsert',
        idempotencyKey: 'idem-001',
        status: 'synced',
        syncedAt: fixedTime,
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final initialStats = SyncOverviewStats(
        pendingCount: 2,
        failedCount: 0,
        syncedCount: 5,
        lastSyncedAt: fixedTime,
        configuredServerUrl: 'http://10.0.2.2:8000',
        hasRemoteToken: true,
        deviceCode: 'K1',
        recentLogs: [sampleLog],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(testDbHelper),
            databaseHealthProvider.overrideWith((ref) async => liveHealth),
            activeSessionProvider.overrideWith((ref) async => liveSession),
            dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
            businessReceiptProfileProvider.overrideWith(
              (ref) async => liveReceipt,
            ),
            strictStatusTransitionProvider.overrideWith((ref) async => false),
            syncOverviewStatsProvider.overrideWith((ref) async => initialStats),
            backupStatusOverviewProvider.overrideWith(
              (ref) async => const LocalBackupStatusOverview(
                lastBackupAt: null,
                lastRestoredAt: null,
                savedFiles: [],
              ),
            ),
            syncControllerProvider.overrideWith(_TestSyncControllerNotifier.new),
            liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
            connectivityStatusProvider.overrideWith(
              (ref) => Stream.value(ConnectionStateInfo.onlineWifi),
            ),
          ],
          child: const LaundryKitaApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Buka Drawer -> Pengaturan
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(AppRoutes.allMenus[9].title),
        150,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text(AppRoutes.allMenus[9].title));
      await tester.pumpAndSettle();

      expect(find.text('Sinkronisasi Cloud & Server Laravel'), findsOneWidget);
      expect(find.text('http://10.0.2.2:8000'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Sinkronkan Sekarang'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sinkronkan Sekarang'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sinkronisasi berhasil: 2 perubahan terkirim'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Log Sinkronisasi (1)'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Log Sinkronisasi (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Riwayat Log Sinkronisasi Terbaru'), findsOneWidget);
      expect(find.text('orders • UPSERT'), findsOneWidget);
    },
  );
}

class _TestSyncControllerNotifier extends SyncControllerNotifier {
  @override
  Future<SyncRunSummary?> build() async => null;

  @override
  Future<SyncRunSummary> syncNow({bool forceManualRetry = true}) async {
    final summary = SyncRunSummary(
      executed: true,
      pushedCount: 2,
      pulledCount: 1,
      completedAt: DateTime(2026, 11, 27, 1, 20),
    );
    state = AsyncData(summary);
    return summary;
  }
}
