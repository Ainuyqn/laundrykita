import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/core/router/app_routes.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/payment_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/payment_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 10 PaymentRepository Append-Only Ledger Tests', () {
    late DatabaseHelper dbHelper;
    late CustomerRepository customerRepo;
    late ServiceRepository serviceRepo;
    late OrderRepository orderRepo;
    late PaymentRepository paymentRepo;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      customerRepo = CustomerRepository(dbHelper);
      serviceRepo = ServiceRepository(dbHelper);
      orderRepo = OrderRepository(dbHelper);
      paymentRepo = PaymentRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('Siklus DP (QRIS), Pembayaran Sebagian (Transfer), Edit Order aman, Pelunasan (Tunai + Kembalian), dan tolak bayar saat sudah Lunas', () async {
      final customer = await customerRepo.createCustomer(
        name: 'Lina Marlina',
        phone: '081266667777',
      );
      final bedCover = (await serviceRepo.getServices(
        searchQuery: 'Bed Cover',
      ))
          .first;

      // Buat order 2 pcs Bed Cover @ Rp30.000 = Rp60.000 (Belum Lunas Rp0)
      final created = await orderRepo.createOrder(
        customer: customer,
        items: [DraftOrderItemInput(service: bedCover, quantity: 2)],
        initialPaymentAmount: 0,
        staffName: 'Kasir Pagi',
      );
      final orderId = created.order.id;
      expect(created.order.paymentStatus, equals(PaymentStatus.unpaid));
      expect(created.order.remainingAmount, equals(60000));

      // 1. Catat DP Rp20.000 via QRIS
      final dpRes = await paymentRepo.recordPayment(
        orderId: orderId,
        tenderedAmount: 20000,
        paymentMethod: PaymentMethod.qris,
        notes: 'DP via QRIS toko',
        staffName: 'Kasir Pagi',
      );
      expect(dpRes.payment.paymentType, equals(PaymentType.dp));
      expect(dpRes.updatedOrder.paidAmount, equals(20000));
      expect(dpRes.updatedOrder.remainingAmount, equals(40000));
      expect(dpRes.updatedOrder.paymentStatus, equals(PaymentStatus.partial));

      // 2. Catat Pembayaran Sebagian Rp15.000 via Transfer
      final partRes = await paymentRepo.recordPayment(
        orderId: orderId,
        tenderedAmount: 15000,
        paymentMethod: PaymentMethod.transfer,
        notes: 'Cicilan kedua transfer BCA',
        staffName: 'Kasir Siang',
      );
      expect(partRes.payment.paymentType, equals(PaymentType.partial));
      expect(partRes.updatedOrder.paidAmount, equals(35000));
      expect(partRes.updatedOrder.remainingAmount, equals(25000));

      // 3. Edit order (+ Biaya Tambahan Rp5.000 -> Total Rp65.000, Sisa Rp30.000).
      // Pastikan 2 riwayat pembayaran sebelumnya TIDAK TERHAPUS!
      final editedOrder = await orderRepo.updateOrderDetails(
        orderId: orderId,
        additionalFee: 5000,
        additionalFeeNote: 'Plastik Vakum Ekstra',
        discountAmount: 0,
        estimatedCompletionAt: created.order.estimatedCompletionAt,
        notes: 'Pakai plastik vakum',
      );
      expect(editedOrder.totalAmount, equals(65000));
      expect(editedOrder.paidAmount, equals(35000));
      expect(editedOrder.remainingAmount, equals(30000));
      expect((await paymentRepo.getPaymentHistory()).length, equals(2));

      // 4. Pelunasan dengan uang tunai Rp50.000 -> tercatat Rp30.000, kembalian Rp20.000, status Lunas
      final settleRes = await paymentRepo.recordPayment(
        orderId: orderId,
        tenderedAmount: 50000,
        paymentMethod: PaymentMethod.cash,
        notes: 'Pelunasan saat ambil',
        staffName: 'Kasir Sore',
      );
      expect(settleRes.payment.paymentType, equals(PaymentType.settlement));
      expect(settleRes.payment.amount, equals(30000));
      expect(settleRes.changeAmount, equals(20000));
      expect(settleRes.updatedOrder.paidAmount, equals(65000));
      expect(settleRes.updatedOrder.remainingAmount, equals(0));
      expect(settleRes.updatedOrder.paymentStatus, equals(PaymentStatus.paid));

      // 5. Jika dicoba bayar lagi saat sudah Lunas -> wajib ditolak!
      await expectLater(
        () => paymentRepo.recordPayment(
          orderId: orderId,
          tenderedAmount: 10000,
          paymentMethod: PaymentMethod.cash,
          staffName: 'Kasir Sore',
        ),
        throwsA(isA<PaymentValidationException>()),
      );

      // 6. Verifikasi ringkasan per metode & filter histori
      final overview = await paymentRepo.getOverviewSummary();
      expect(overview.cashAmount, equals(30000));
      expect(overview.transferAmount, equals(15000));
      expect(overview.qrisAmount, equals(20000));
      expect(overview.totalReceivedAmount, equals(65000));
      expect(overview.unpaidOrdersCount, equals(0));
      expect(overview.totalReceivableAmount, equals(0));

      final qrisHistory = await paymentRepo.getPaymentHistory(
        methodFilter: PaymentMethod.qris,
      );
      expect(qrisHistory.length, equals(1));
      expect(qrisHistory.first.payment.amount, equals(20000));
    });
  });

  testWidgets(
    'Fase 10 UI: Layar Pembayaran menampilkan Tab Piutang, modal RecordPaymentSheet, dan Tab Riwayat Pembayaran mulus tanpa overflow',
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
      late PaymentOverviewSummary liveOverview;
      late List<OrderModel> liveUnpaid;
      late List<PaymentHistoryEntry> liveHistory;
      final fixedTime = DateTime(2026, 11, 26, 13, 25);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final serviceRepo = ServiceRepository(testDbHelper);
        final orderRepo = OrderRepository(testDbHelper);
        final paymentRepo = PaymentRepository(testDbHelper);

        final cust = await customerRepo.createCustomer(
          name: 'Dimas Anggara',
          phone: '081500009999',
        );
        final karpet = (await serviceRepo.getServices(
          searchQuery: 'Karpet',
        ))
            .first;

        await orderRepo.createOrder(
          customer: cust,
          items: [DraftOrderItemInput(service: karpet, quantity: 2)], // Rp90.000
          initialPaymentAmount: 30000, // DP Rp30.000, sisa Rp60.000
          paymentMethod: PaymentMethod.qris,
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
        liveOverview = await paymentRepo.getOverviewSummary();
        liveUnpaid = await paymentRepo.getUnpaidOrders();
        liveHistory = await paymentRepo.getPaymentHistory();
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
            paymentOverviewProvider.overrideWith((ref) async => liveOverview),
            unpaidOrdersProvider.overrideWith((ref) async => liveUnpaid),
            paymentHistoryListProvider.overrideWith((ref) async => liveHistory),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka Drawer -> navigasi ke menu Pembayaran
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppRoutes.allMenus[6].title)); // Pembayaran
      await tester.pumpAndSettle();

      expect(find.text('Tagihan Belum Lunas'), findsOneWidget);
      expect(find.text('LK-20261126-0001'), findsOneWidget);
      expect(find.textContaining('Dimas Anggara'), findsOneWidget);

      // Buka modal Terima Pembayaran / Pelunasan lalu tutup
      await tester.tap(find.text('Bayar / Lunasi'));
      await tester.pumpAndSettle();
      expect(find.text('Terima Pembayaran / Pelunasan'), findsOneWidget);
      expect(find.text('QRIS'), findsOneWidget);

      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();

      // Pindah ke Tab "Riwayat Pembayaran"
      await tester.tap(find.text('Riwayat Pembayaran'));
      await tester.pumpAndSettle();

      expect(find.textContaining('DP (Uang Muka) via QRIS'), findsOneWidget);
    },
  );
}
