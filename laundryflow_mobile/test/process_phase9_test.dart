import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/process_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 9 Workflow 9 Tahapan Status Laundry & Histori SQLite', () {
    late DatabaseHelper dbHelper;
    late CustomerRepository customerRepo;
    late ServiceRepository serviceRepo;
    late OrderRepository orderRepo;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      customerRepo = CustomerRepository(dbHelper);
      serviceRepo = ServiceRepository(dbHelper);
      orderRepo = OrderRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('Mode berurutan ketat vs fleksibel, histori status lengkap, dan pemisahan tegas dari status bayar', () async {
      final customer = await customerRepo.createCustomer(
        name: 'Tono Prasetyo',
        phone: '081255556666',
      );
      final setrikaSaja = (await serviceRepo.getServices(
        searchQuery: 'Setrika Saja',
      ))
          .first;

      final bundle = await orderRepo.createOrder(
        customer: customer,
        items: [DraftOrderItemInput(service: setrikaSaja, weightKg: 4.0)],
        initialPaymentAmount: 0, // Belum lunas
        staffName: 'Kasir 1',
      );
      final orderId = bundle.order.id;

      // 1. Aktifkan Mode Transisi Berurutan Ketat -> loncat dari received ke ironing WAJIB ditolak
      await orderRepo.setStrictStatusTransition(enabled: true);
      expect(await orderRepo.isStrictStatusTransitionEnabled(), isTrue);

      await expectLater(
        () => orderRepo.updateLaundryStatus(
          orderId: orderId,
          newStatus: LaundryStatus.ironing,
          staffName: 'Operator A',
        ),
        throwsA(isA<OrderValidationException>()),
      );

      // Maju +1 ke Menunggu Proses (queued) diizinkan pada mode ketat
      final step2 = await orderRepo.updateLaundryStatus(
        orderId: orderId,
        newStatus: LaundryStatus.queued,
        notes: 'Masuk keranjang antrean setrika',
        staffName: 'Operator A',
      );
      expect(step2.order.laundryStatus, equals(LaundryStatus.queued));

      // 2. Ubah ke Mode Fleksibel -> loncat langsung ke Proses Setrika, Siap Diambil, Sudah Diambil, Selesai
      await orderRepo.setStrictStatusTransition(enabled: false);

      await orderRepo.updateLaundryStatus(
        orderId: orderId,
        newStatus: LaundryStatus.ironing,
        notes: 'Setrika uap dimulai',
        staffName: 'Operator B',
      );
      await orderRepo.updateLaundryStatus(
        orderId: orderId,
        newStatus: LaundryStatus.readyForPickup,
        notes: 'Sudah dipacking rapi di rak B2',
        staffName: 'Operator B',
      );
      final pickedUp = await orderRepo.updateLaundryStatus(
        orderId: orderId,
        newStatus: LaundryStatus.pickedUp,
        notes: 'Diserahkan ke pelanggan',
        staffName: 'Kasir 1',
        staffRole: UserRole.kasir,
      );

      expect(pickedUp.order.pickedUpAt, isNotNull);
      // Status pembayaran WAJIB tetap Belum Lunas (terpisah dari status pengerjaan!)
      expect(pickedUp.order.paymentStatus, equals(PaymentStatus.unpaid));
      expect(pickedUp.order.remainingAmount, equals(20000));

      final completed = await orderRepo.updateLaundryStatus(
        orderId: orderId,
        newStatus: LaundryStatus.completed,
        notes: 'Order ditutup selesai',
        staffName: 'Owner',
      );

      expect(completed.order.laundryStatus, equals(LaundryStatus.completed));
      // Total riwayat status: 1 (received) + 5 perubahan = 6 baris jejak audit
      expect(completed.statusHistories.length, equals(6));

      // Status Selesai (completed) tidak boleh diubah lagi
      await expectLater(
        () => orderRepo.updateLaundryStatus(
          orderId: orderId,
          newStatus: LaundryStatus.washing,
          staffName: 'Owner',
        ),
        throwsA(isA<OrderValidationException>()),
      );

      // Verifikasi perhitungan jumlah per status & filter antrean workshop
      final counts = await orderRepo.getLaundryStatusCounts();
      expect(counts[LaundryStatus.completed], equals(1));
      expect(
        (await orderRepo.getWorkshopOrders(includeCompleted: false)).isEmpty,
        isTrue,
      );
      expect(
        (await orderRepo.getWorkshopOrders(includeCompleted: true)).length,
        equals(1),
      );
    });
  });

  testWidgets(
    'Fase 9 UI: Papan Proses Laundry menampilkan antrean, modal UpdateStatusSheet, dan pengingat sisa tagihan',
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
      late List<OrderModel> workshopOrders;
      late Map<LaundryStatus, int> statusCounts;
      final fixedTime = DateTime(2026, 11, 26, 13, 20);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final serviceRepo = ServiceRepository(testDbHelper);
        final orderRepo = OrderRepository(testDbHelper);

        final cust = await customerRepo.createCustomer(
          name: 'Fajar Nugroho',
          phone: '081344445555',
        );
        final cuciExpress = (await serviceRepo.getServices(
          searchQuery: 'Cuci Express',
        ))
            .first;

        final created = await orderRepo.createOrder(
          customer: cust,
          items: [DraftOrderItemInput(service: cuciExpress, weightKg: 3.0)],
          initialPaymentAmount: 10000, // Bayar sebagian dari Rp36.000
          transactionDate: fixedTime,
          notes: 'Segera dipakai besok pagi',
          staffName: 'Owner',
        );
        await orderRepo.updateLaundryStatus(
          orderId: created.order.id,
          newStatus: LaundryStatus.readyForPickup,
          staffName: 'Operator',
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
        workshopOrders = await orderRepo.getWorkshopOrders();
        statusCounts = await orderRepo.getLaundryStatusCounts();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await testDbHelper.close();
        });
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(testDbHelper),
            databaseHealthProvider.overrideWith((ref) async => liveHealth),
            activeSessionProvider.overrideWith((ref) async => liveSession),
            dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
            liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
            connectivityStatusProvider.overrideWith(
              (ref) => Stream.value(ConnectionStateInfo.offline),
            ),
            workshopOrdersProvider.overrideWith((ref) async => workshopOrders),
            laundryStatusCountsProvider.overrideWith(
              (ref) async => statusCounts,
            ),
            strictStatusTransitionProvider.overrideWith((ref) async => false),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka tab Proses di Bottom Navigation
      await tester.tap(find.text('Proses'));
      await tester.pumpAndSettle();

      expect(find.text('LK-20261126-0001'), findsOneWidget);
      expect(find.textContaining('Fajar Nugroho'), findsOneWidget);

      // Buka modal Update Status
      await tester.tap(find.text('Update Status'));
      await tester.pumpAndSettle();

      expect(find.text('Update Status Pengerjaan'), findsOneWidget);
      expect(find.text('8. Sudah Diambil'), findsOneWidget);
      // Muncul pengingat sisa tagihan karena order berstatus Bayar Sebagian dan akan diambil
      expect(find.textContaining('Pengingat: Pesanan masih memiliki sisa tagihan'), findsOneWidget);
    },
  );
}
