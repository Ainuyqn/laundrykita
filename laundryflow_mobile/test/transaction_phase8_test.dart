import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/customer_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/order_provider.dart';
import 'package:laundryflow/providers/service_provider.dart';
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

  group('OrderPricingCalculator Unit Tests (Bagian 8 Master Prompt)', () {
    final now = DateTime.utc(2026, 11, 26);

    final cuciReguler = ServiceModel(
      id: 'svc-kg',
      outletId: InitialLocalSeeder.defaultOutletId,
      name: 'Cuci Reguler',
      category: ServiceCategory.kiloan,
      unitType: ServiceUnitType.kg,
      price: 7000,
      estimatedHours: 48,
      createdAt: now,
      updatedAt: now,
    );

    final bedCover = ServiceModel(
      id: 'svc-pcs',
      outletId: InitialLocalSeeder.defaultOutletId,
      name: 'Bed Cover',
      category: ServiceCategory.satuan,
      unitType: ServiceUnitType.pcs,
      price: 30000,
      estimatedHours: 48,
      createdAt: now,
      updatedAt: now,
    );

    final dummyCustomer = CustomerModel(
      id: 'cust-1',
      outletId: InitialLocalSeeder.defaultOutletId,
      name: 'Budi',
      phone: '08123456789',
      createdAt: now,
      updatedAt: now,
    );

    test('Rumus resmi: (5 kg × Rp7.000) + Rp10.000 - Rp5.000 = Rp40.000', () {
      final calc = OrderPricingCalculator.validateAndCalculate(
        customer: dummyCustomer,
        items: [
          DraftOrderItemInput(service: cuciReguler, weightKg: 5.0, quantity: 12),
        ],
        additionalFee: 10000,
        discountAmount: 5000,
        initialPaymentAmount: 15000,
      );

      expect(calc.servicesSubtotal, equals(35000));
      expect(calc.grandTotal, equals(40000));
      expect(calc.recordedPaidAmount, equals(15000));
      expect(calc.remainingAmount, equals(25000));
      expect(calc.paymentStatus, equals(PaymentStatus.partial));
      expect(calc.suggestedPaymentType, equals(PaymentType.dp));
    });

    test('Layanan satuan (pcs), multi-item, kembalian tunai, dan validasi error', () {
      // (2.5 kg × 7.000 = 17.500) + (2 pcs × 30.000 = 60.000) = 77.500
      final calc = OrderPricingCalculator.validateAndCalculate(
        customer: dummyCustomer,
        items: [
          DraftOrderItemInput(service: cuciReguler, weightKg: 2.5),
          DraftOrderItemInput(service: bedCover, quantity: 2),
        ],
        additionalFee: 0,
        discountAmount: 2500,
        initialPaymentAmount: 100000, // Uang tunai Rp100.000 untuk tagihan Rp75.000
      );

      expect(calc.servicesSubtotal, equals(77500));
      expect(calc.grandTotal, equals(75000));
      expect(calc.recordedPaidAmount, equals(75000));
      expect(calc.changeAmount, equals(25000));
      expect(calc.remainingAmount, equals(0));
      expect(calc.paymentStatus, equals(PaymentStatus.paid));
      expect(calc.suggestedPaymentType, equals(PaymentType.full));

      // Diskon melebihi total layanan wajib ditolak
      expect(
        () => OrderPricingCalculator.validateAndCalculate(
          customer: dummyCustomer,
          items: [DraftOrderItemInput(service: bedCover, quantity: 1)],
          additionalFee: 0,
          discountAmount: 50000,
          initialPaymentAmount: 0,
        ),
        throwsA(isA<OrderValidationException>()),
      );
    });
  });

  group('OrderRepository SQLite Atomic Offline-First Tests', () {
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

    test('Simpan transaksi atomik, nomor order unik offline, dan edit order menjaga riwayat pembayaran', () async {
      final txDate = DateTime(2026, 11, 26, 13, 10);
      final customer = await customerRepo.createCustomer(
        name: 'Hendra Gunawan',
        phone: '081277778888',
      );
      final cuciReguler = (await serviceRepo.getServices(
        searchQuery: 'Cuci Reguler',
      ))
          .first;

      final previewNo = await orderRepo.previewNextOrderNumber(
        transactionDate: txDate,
      );
      expect(previewNo, equals('LK-20261126-0001'));

      final created = await orderRepo.createOrder(
        customer: customer,
        items: [DraftOrderItemInput(service: cuciReguler, weightKg: 5.0)],
        additionalFee: 10000,
        additionalFeeNote: 'Antar-Jemput',
        discountAmount: 5000,
        initialPaymentAmount: 15000,
        paymentMethod: PaymentMethod.qris,
        transactionDate: txDate,
        notes: 'Jangan dicampur pakaian luntur',
        staffName: 'Kasir A',
      );

      expect(created.order.orderNumber, equals('LK-20261126-0001'));
      expect(created.order.totalAmount, equals(40000));
      expect(created.order.paidAmount, equals(15000));
      expect(created.order.remainingAmount, equals(25000));
      expect(created.items.length, equals(1));
      expect(created.statusHistories.length, equals(1));
      expect(created.payments.length, equals(1));

      // Pratinjau order berikutnya otomatis naik ke 0002
      expect(
        await orderRepo.previewNextOrderNumber(transactionDate: txDate),
        equals('LK-20261126-0002'),
      );

      // Edit diskon dari Rp5.000 menjadi Rp10.000 -> Total baru Rp35.000, Sisa baru Rp20.000,
      // dan riwayat pembayaran Rp15.000 TIDAK TERHAPUS!
      final updatedOrder = await orderRepo.updateOrderDetails(
        orderId: created.order.id,
        additionalFee: 10000,
        additionalFeeNote: 'Antar-Jemput',
        discountAmount: 10000,
        estimatedCompletionAt: created.order.estimatedCompletionAt,
        notes: 'Catatan diperbarui',
      );

      expect(updatedOrder.totalAmount, equals(35000));
      expect(updatedOrder.paidAmount, equals(15000));
      expect(updatedOrder.remainingAmount, equals(20000));
      expect(updatedOrder.syncVersion, equals(2));

      final reloaded = await orderRepo.getOrderDetail(created.order.id);
      expect(reloaded!.payments.length, equals(1));
      expect(reloaded.payments.first.amount, equals(15000));
    });
  });

  testWidgets(
    'Fase 8 UI: Kasir Transaksi, Daftar Pesanan, dan Detail Pesanan (/orders/:id) tampil mulus tanpa overflow',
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
      late List<ServiceModel> activeServices;
      late List<CustomerModel> liveCustomers;
      late List<OrderModel> liveOrders;
      late OrderDetailBundle liveOrderDetail;
      final fixedTime = DateTime(2026, 11, 26, 13, 15);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final serviceRepo = ServiceRepository(testDbHelper);
        final orderRepo = OrderRepository(testDbHelper);

        final cust = await customerRepo.createCustomer(
          name: 'Nadia Kusuma',
          phone: '081988887777',
        );
        activeServices = await serviceRepo.getServices(onlyActive: true);
        final cuciReguler = activeServices.firstWhere(
          (s) => s.name == 'Cuci Reguler',
        );

        liveOrderDetail = await orderRepo.createOrder(
          customer: cust,
          items: [DraftOrderItemInput(service: cuciReguler, weightKg: 5.0)],
          additionalFee: 10000,
          discountAmount: 5000,
          initialPaymentAmount: 15000,
          paymentMethod: PaymentMethod.transfer,
          transactionDate: fixedTime,
          staffName: 'Owner',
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
        liveCustomers = await customerRepo.getCustomers();
        liveOrders = await orderRepo.getOrders();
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
            activeServicesProvider.overrideWith((ref) async => activeServices),
            customersListProvider.overrideWith((ref) async => liveCustomers),
            nextOrderNumberPreviewProvider.overrideWith(
              (ref) async => 'LK-20261126-0002',
            ),
            ordersListProvider.overrideWith((ref) async => liveOrders),
            orderDetailProvider(liveOrderDetail.order.id).overrideWith(
              (ref) async => liveOrderDetail,
            ),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Buka tab "Transaksi" dan pastikan pratinjau nomor order otomatis tampil
      await tester.tap(find.text('Transaksi'));
      await tester.pumpAndSettle();

      expect(find.text('LK-20261126-0002'), findsOneWidget);
      expect(find.text('1. Data Pelanggan'), findsOneWidget);
      expect(find.text('2. Rincian Layanan Laundry'), findsOneWidget);

      // 2. Buka tab "Pesanan" dan ketuk order LK-20261126-0001
      await tester.tap(find.text('Pesanan'));
      await tester.pumpAndSettle();

      expect(find.text('LK-20261126-0001'), findsOneWidget);
      expect(find.textContaining('Nadia Kusuma'), findsOneWidget);

      await tester.tap(find.text('LK-20261126-0001'));
      await tester.pumpAndSettle();

      // 3. Verifikasi halaman Detail Pesanan menampilkan rincian layanan, pembayaran, & proses
      expect(find.text('Rincian Layanan & Biaya'), findsOneWidget);
      expect(find.text('Cuci Reguler'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('Riwayat Pembayaran (1)'),
        200,
      );
      expect(find.textContaining('Riwayat Pembayaran (1)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('Riwayat Proses Laundry (1)'),
        200,
      );
      expect(find.textContaining('Riwayat Proses Laundry (1)'), findsOneWidget);
    },
  );
}
