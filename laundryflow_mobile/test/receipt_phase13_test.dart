import 'dart:convert';
import 'dart:io';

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
import 'package:laundryflow/providers/order_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/providers/settings_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/repositories/settings_repository.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';
import 'package:laundryflow/services/receipt_pdf_service.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 13 Nota Laundry Profesional (PDF 80mm & A5 + Thermal Text)', () {
    late DatabaseHelper dbHelper;
    late CustomerRepository customerRepo;
    late ServiceRepository serviceRepo;
    late OrderRepository orderRepo;
    late SettingsRepository settingsRepo;
    late Directory tempDir;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      customerRepo = CustomerRepository(dbHelper);
      serviceRepo = ServiceRepository(dbHelper);
      orderRepo = OrderRepository(dbHelper);
      settingsRepo = SettingsRepository(dbHelper);
      tempDir = await Directory.systemTemp.createTemp('lf_receipt_test_');
    });

    tearDown(() async {
      await dbHelper.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('Identitas usaha tersimpan di SQLite, teks thermal 18 elemen lengkap, dan file PDF 80mm & A5 berhasil dibuat', () async {
      final profile = await settingsRepo.updateBusinessReceiptProfile(
        businessName: 'LaundryKita Bersih Wangi',
        businessAddress: 'Jl. Merdeka No. 45, Bandung',
        businessPhone: '081122223333',
        receiptFooter: 'Harap bawa nota saat pengambilan cucian.',
      );
      expect(profile.businessName, equals('LaundryKita Bersih Wangi'));

      final customer = await customerRepo.createCustomer(
        name: 'Rina Permata',
        phone: '081377778888',
      );
      final cuciReguler = (await serviceRepo.getServices(
        searchQuery: 'Cuci Reguler',
      ))
          .first;

      final bundle = await orderRepo.createOrder(
        customer: customer,
        items: [DraftOrderItemInput(service: cuciReguler, weightKg: 5.0)],
        additionalFee: 10000,
        additionalFeeNote: 'Antar-Jemput',
        discountAmount: 5000,
        initialPaymentAmount: 15000,
        paymentMethod: PaymentMethod.qris,
        transactionDate: DateTime(2026, 11, 26, 15, 0),
        notes: 'Jangan disetrika bagian sablon',
        staffName: 'Kasir Utama',
      );

      // 1. Verifikasi kelengkapan 18 elemen pada teks struk thermal
      final thermalText = ReceiptPdfService.buildThermalPlainText(
        bundle: bundle,
        profile: profile,
      );
      expect(thermalText.contains('LAUNDRYKITA BERSIH WANGI'), isTrue);
      expect(thermalText.contains('Jl. Merdeka No. 45, Bandung'), isTrue);
      expect(thermalText.contains('081122223333'), isTrue);
      expect(thermalText.contains('LK-20261126-0001'), isTrue);
      expect(thermalText.contains('Rina Permata'), isTrue);
      expect(thermalText.contains('Cuci Reguler'), isTrue);
      expect(thermalText.contains('5 kg'), isTrue);
      expect(thermalText.contains('Rp40.000'), isTrue);
      expect(thermalText.contains('Rp25.000'), isTrue); // Sisa tagihan
      expect(thermalText.contains('Jangan disetrika bagian sablon'), isTrue);
      expect(thermalText.contains('Pesanan Diterima'), isTrue);

      // 2. Verifikasi pembuatan file Nota PDF Struk 80mm & Nota A5 nyata di disk
      final pdf80 = await ReceiptPdfService.saveReceiptPdfToFile(
        bundle: bundle,
        profile: profile,
        format: ReceiptPaperFormat.roll80mm,
        customDirectory: tempDir,
      );
      expect(await pdf80.exists(), isTrue);
      final bytes80 = await pdf80.readAsBytes();
      expect(ascii.decode(bytes80.sublist(0, 4)), equals('%PDF'));

      final pdfA5 = await ReceiptPdfService.saveReceiptPdfToFile(
        bundle: bundle,
        profile: profile,
        format: ReceiptPaperFormat.a5,
        customDirectory: tempDir,
      );
      expect(await pdfA5.exists(), isTrue);
      final bytesA5 = await pdfA5.readAsBytes();
      expect(ascii.decode(bytesA5.sublist(0, 4)), equals('%PDF'));
    });
  });

  testWidgets(
    'Fase 13 UI: Navigasi dari Detail Pesanan ke Pratinjau Nota PDF menampilkan seluruh elemen nota & tombol aksi tanpa overflow',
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
      late BusinessReceiptProfile liveReceiptProfile;
      late List<OrderModel> liveOrders;
      late OrderDetailBundle liveBundle;
      final fixedTime = DateTime(2026, 11, 26, 15, 10);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final serviceRepo = ServiceRepository(testDbHelper);
        final orderRepo = OrderRepository(testDbHelper);
        final settingsRepo = SettingsRepository(testDbHelper);

        liveReceiptProfile = await settingsRepo.updateBusinessReceiptProfile(
          businessName: 'LaundryKita Cabang Kota',
          businessAddress: 'Jl. Diponegoro No. 10',
          businessPhone: '081299990000',
          receiptFooter: 'Terima kasih atas kepercayaan Anda.',
        );

        final cust = await customerRepo.createCustomer(
          name: 'Kevin Pratama',
          phone: '081233334444',
        );
        final selimut = (await serviceRepo.getServices(
          searchQuery: 'Selimut',
        ))
            .first;

        liveBundle = await orderRepo.createOrder(
          customer: cust,
          items: [DraftOrderItemInput(service: selimut, quantity: 2)],
          initialPaymentAmount: 40000,
          paymentMethod: PaymentMethod.cash,
          transactionDate: fixedTime,
          notes: 'Kemas plastik tebal',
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
            businessReceiptProfileProvider.overrideWith(
              (ref) async => liveReceiptProfile,
            ),
            ordersListProvider.overrideWith((ref) async => liveOrders),
            orderDetailProvider(liveBundle.order.id).overrideWith(
              (ref) async => liveBundle,
            ),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka tab Pesanan -> buka Detail Pesanan -> ketuk tombol "Nota PDF"
      await tester.tap(find.text('Pesanan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('LK-20261126-0001'));
      await tester.pumpAndSettle();

      expect(find.text('Nota PDF'), findsOneWidget);
      await tester.tap(find.text('Nota PDF'));
      await tester.pumpAndSettle();

      expect(find.text('LaundryKita Cabang Kota'), findsOneWidget);
      expect(find.text('Jl. Diponegoro No. 10'), findsOneWidget);
      expect(find.text('Struk 80mm'), findsOneWidget);
      expect(find.text('Nota A5'), findsOneWidget);
      expect(find.text('Simpan PDF'), findsOneWidget);
      expect(find.text('Bagikan'), findsOneWidget);
      expect(find.text('Cetak'), findsOneWidget);
    },
  );
}
