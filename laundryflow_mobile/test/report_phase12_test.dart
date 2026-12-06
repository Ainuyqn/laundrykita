import 'dart:convert';
import 'dart:io';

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
import 'package:laundryflow/providers/report_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/expense_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/report_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';
import 'package:laundryflow/services/report_export_service.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 12 ReportRepository & ReportExportService (PDF & CSV) Tests', () {
    late DatabaseHelper dbHelper;
    late CustomerRepository customerRepo;
    late ServiceRepository serviceRepo;
    late OrderRepository orderRepo;
    late ExpenseRepository expenseRepo;
    late ReportRepository reportRepo;
    late Directory tempExportDir;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      customerRepo = CustomerRepository(dbHelper);
      serviceRepo = ServiceRepository(dbHelper);
      orderRepo = OrderRepository(dbHelper);
      expenseRepo = ExpenseRepository(dbHelper);
      reportRepo = ReportRepository(dbHelper);
      tempExportDir = await Directory.systemTemp.createTemp('lf_report_test_');
    });

    tearDown(() async {
      await dbHelper.close();
      if (await tempExportDir.exists()) {
        await tempExportDir.delete(recursive: true);
      }
    });

    test('Laporan harian/mingguan/bulanan/tahunan akurat & ekspor nyata PDF + CSV Excel berhasil', () async {
      final today = DateTime(2026, 11, 26, 13, 0);
      final fiveDaysAgo = DateTime(2026, 11, 21, 11, 0);

      final c1 = await customerRepo.createCustomer(
        name: 'Putri Ayu',
        phone: '081211110001',
      );
      final c2 = await customerRepo.createCustomer(
        name: 'Gilang Ramadhan',
        phone: '081211110002',
      );

      final cuciSetrika = (await serviceRepo.getServices(
        searchQuery: 'Cuci dan Setrika',
      ))
          .first; // Rp8.000/kg
      final sepatu = (await serviceRepo.getServices(
        searchQuery: 'Sepatu',
      ))
          .first; // Rp25.000/pcs

      // Order 1 (5 hari lalu - Putri): 5kg Cuci & Setrika = Rp40.000 (Lunas Tunai)
      await orderRepo.createOrder(
        customer: c1,
        items: [DraftOrderItemInput(service: cuciSetrika, weightKg: 5.0)],
        initialPaymentAmount: 40000,
        paymentMethod: PaymentMethod.cash,
        transactionDate: fiveDaysAgo,
        staffName: 'Owner',
      );

      // Order 2 (Hari ini - Putri): 3kg Cuci & Setrika (Rp24.000) + 1 Sepatu (Rp25.000) = Rp49.000
      // DP QRIS Rp29.000 -> Sisa Piutang Rp20.000
      await orderRepo.createOrder(
        customer: c1,
        items: [
          DraftOrderItemInput(service: cuciSetrika, weightKg: 3.0),
          DraftOrderItemInput(service: sepatu, quantity: 1),
        ],
        initialPaymentAmount: 29000,
        paymentMethod: PaymentMethod.qris,
        transactionDate: today,
        staffName: 'Kasir',
      );

      // Order 3 (Hari ini - Gilang): 2 Sepatu = Rp50.000 (Lunas Transfer)
      await orderRepo.createOrder(
        customer: c2,
        items: [DraftOrderItemInput(service: sepatu, quantity: 2)],
        initialPaymentAmount: 50000,
        paymentMethod: PaymentMethod.transfer,
        transactionDate: today,
        staffName: 'Kasir',
      );

      // Pengeluaran Hari Ini: Rp19.000 (Plastik)
      await expenseRepo.createExpense(
        title: 'Plastik Roll Laundry',
        category: ExpenseCategory.plastik,
        amount: 19000,
        expenseDate: today,
        staffName: 'Admin',
      );

      // A. Uji Laporan Harian (Hari Ini saja: Order 2 + Order 3)
      final daily = await reportRepo.generateReport(
        filter: const ReportFilterState(periodType: ReportPeriodType.daily),
        referenceNow: today,
      );
      expect(daily.ordersCount, equals(2));
      expect(daily.grossOrderValueTotal, equals(99000)); // 49.000 + 50.000
      expect(daily.revenueCollectedTotal, equals(79000)); // 29.000 + 50.000
      expect(daily.expenseTotal, equals(19000));
      expect(daily.netCashflow, equals(60000)); // 79.000 - 19.000

      // B. Uji Laporan Bulanan (Memuat Order 1 + Order 2 + Order 3)
      final monthly = await reportRepo.generateReport(
        filter: const ReportFilterState(periodType: ReportPeriodType.monthly),
        referenceNow: today,
      );
      expect(monthly.ordersCount, equals(3));
      expect(monthly.grossOrderValueTotal, equals(139000)); // 40k + 49k + 50k
      expect(monthly.revenueCollectedTotal, equals(119000)); // 40k + 29k + 50k
      expect(monthly.expenseTotal, equals(19000));
      expect(monthly.netCashflow, equals(100000));
      expect(monthly.receivablesCount, equals(1));
      expect(monthly.receivablesTotalAmount, equals(20000));

      // Layanan terlaris: Cuci dan Setrika (2x pakai, 8 kg) & Sepatu (2x pakai, 3 pcs, Rp75.000)
      expect(monthly.topServices.length, equals(2));
      expect(monthly.topServices.first.serviceName, equals('Sepatu')); // Sama-sama 2x, subtotal Sepatu Rp75k > Rp64k

      // Pelanggan terbaik: Putri Ayu (Rp89.000) > Gilang Ramadhan (Rp50.000)
      expect(monthly.topCustomers.first.customerName, equals('Putri Ayu'));
      expect(monthly.topCustomers.first.totalOrderAmount, equals(89000));

      // C. Uji Laporan Mingguan & Tahunan
      final weekly = await reportRepo.generateReport(
        filter: const ReportFilterState(periodType: ReportPeriodType.weekly),
        referenceNow: today,
      );
      final yearly = await reportRepo.generateReport(
        filter: const ReportFilterState(periodType: ReportPeriodType.yearly),
        referenceNow: today,
      );
      expect(weekly.ordersCount, equals(3));
      expect(yearly.ordersCount, equals(3));

      // D. Uji Ekspor Berkas PDF & CSV Nyata ke Disk Lokal
      final pdfFile = await ReportExportService.savePdfToFile(
        monthly,
        customDirectory: tempExportDir,
      );
      expect(await pdfFile.exists(), isTrue);
      final pdfBytes = await pdfFile.readAsBytes();
      expect(pdfBytes.length, greaterThan(1000));
      expect(ascii.decode(pdfBytes.sublist(0, 4)), equals('%PDF'));

      final csvFile = await ReportExportService.saveCsvToFile(
        monthly,
        customDirectory: tempExportDir,
      );
      expect(await csvFile.exists(), isTrue);
      final csvContent = await csvFile.readAsString();
      expect(csvContent.contains('LAPORAN OPERASIONAL & KEUANGAN LAUNDRYKITA'), isTrue);
      expect(csvContent.contains('Putri Ayu'), isTrue);
      expect(csvContent.contains('Sepatu'), isTrue);
    });
  });

  testWidgets(
    'Fase 12 UI: Layar Laporan menampilkan 4 tab analitik, pemilih periode, dan tombol ekspor PDF & CSV mulus tanpa overflow',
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
      late ComprehensiveReportBundle liveReport;
      final fixedTime = DateTime(2026, 11, 26, 13, 40);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final serviceRepo = ServiceRepository(testDbHelper);
        final orderRepo = OrderRepository(testDbHelper);
        final reportRepo = ReportRepository(testDbHelper);

        final cust = await customerRepo.createCustomer(
          name: 'Surya Darma',
          phone: '081800001111',
        );
        final cuciReguler = (await serviceRepo.getServices(
          searchQuery: 'Cuci Reguler',
        ))
            .first;

        await orderRepo.createOrder(
          customer: cust,
          items: [DraftOrderItemInput(service: cuciReguler, weightKg: 4.0)],
          initialPaymentAmount: 10000,
          paymentMethod: PaymentMethod.cash,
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
        liveReport = await reportRepo.generateReport(referenceNow: fixedTime);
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
            comprehensiveReportProvider.overrideWith((ref) async => liveReport),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka Drawer -> navigasi ke menu Laporan (indeks 8)
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(AppRoutes.allMenus[8].title),
        120,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text(AppRoutes.allMenus[8].title));
      await tester.pumpAndSettle();

      expect(find.text('PDF'), findsOneWidget);
      expect(find.text('CSV / Excel'), findsOneWidget);
      expect(find.text('Arus Kas Bersih'), findsOneWidget);

      // Pindah ke Tab "Layanan & Pelanggan"
      await tester.ensureVisible(find.text('Layanan & Pelanggan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Layanan & Pelanggan'));
      await tester.pumpAndSettle();
      expect(find.text('Cuci Reguler'), findsOneWidget);
      expect(find.text('Surya Darma'), findsOneWidget);

      // Pindah ke Tab "Piutang"
      await tester.ensureVisible(find.text('Piutang'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Piutang'));
      await tester.pumpAndSettle();
      expect(find.textContaining('LK-20261126-0001'), findsOneWidget);
    },
  );
}
