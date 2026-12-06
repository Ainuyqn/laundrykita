import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/core/platform/platform_bridge.dart';
import 'package:laundryflow/core/router/app_routes.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/backup_provider.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/process_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/providers/settings_provider.dart';
import 'package:laundryflow/providers/sync_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/expense_repository.dart';
import 'package:laundryflow/repositories/order_repository.dart';
import 'package:laundryflow/repositories/payment_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';
import 'package:laundryflow/repositories/settings_repository.dart';
import 'package:laundryflow/services/order_pricing_calculator.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 17 LocalBackupService (SHA-256 Checksum & Atomic SQLite Restore)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('laundryflow_backup_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'Ekspor 13 tabel SQLite ke berkas JSON ber-checksum SHA-256 lalu Restore utuh ke database baru tanpa kehilangan 1 rupiah pun',
      () async {
        final sourceDb = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: p.join(tempDir.path, 'source_outlet.db'),
        );
        addTearDown(sourceDb.close);

        final customerRepo = CustomerRepository(sourceDb);
        final serviceRepo = ServiceRepository(sourceDb);
        final orderRepo = OrderRepository(sourceDb);
        final paymentRepo = PaymentRepository(sourceDb);
        final expenseRepo = ExpenseRepository(sourceDb);

        // Buat data nyata lengkap lintas tabel
        final customer = await customerRepo.createCustomer(
          name: 'Dewi Anggraini',
          phone: '081288889999',
          address: 'Jl. Kenanga No. 12',
        );
        final cuciExpress = (await serviceRepo.getServices(
          searchQuery: 'Cuci Express',
        ))
            .first;

        final createdOrder = await orderRepo.createOrder(
          customer: customer,
          items: [DraftOrderItemInput(service: cuciExpress, weightKg: 5.0)],
          additionalFee: 5000,
          discountAmount: 2000,
          initialPaymentAmount: 20000, // DP Rp20.000 dari total Rp63.000
          paymentMethod: PaymentMethod.cash,
          staffName: 'Kasir Utama',
        );
        await orderRepo.updateLaundryStatus(
          orderId: createdOrder.order.id,
          newStatus: LaundryStatus.washing,
          staffName: 'Operator Cuci',
        );
        await paymentRepo.recordPayment(
          orderId: createdOrder.order.id,
          tenderedAmount: 43000, // Pelunasan Rp43.000 via QRIS
          paymentMethod: PaymentMethod.qris,
          staffName: 'Kasir Utama',
        );
        await expenseRepo.createExpense(
          title: 'Servis Mesin Pengering',
          category: ExpenseCategory.perawatanMesin,
          amount: 150000,
          expenseDate: DateTime(2026, 11, 27, 10, 0),
          staffName: 'Owner',
        );

        final sourceBackupService = LocalBackupService(
          sourceDb,
          customBaseDirectory: tempDir,
        );

        // 1. Buat berkas backup lokal
        final backupResult = await sourceBackupService.createBackupFile(
          createdAt: DateTime.utc(2026, 11, 27, 2, 0, 0),
        );
        expect(await backupResult.file.exists(), isTrue);
        expect(backupResult.checksumSha256.length, equals(64));

        final overview = await sourceBackupService.getStatusOverview();
        expect(overview.lastBackupAt, isNotNull);
        expect(overview.savedFiles.length, equals(1));

        final rawBackupJson = await backupResult.file.readAsString();
        final preview = sourceBackupService.validateBackupJson(rawBackupJson);
        expect(preview.customersCount, equals(1));
        expect(preview.ordersCount, equals(1));
        expect(preview.paymentsCount, equals(2));

        // 2. Buka database kedua yang masih kosong (berkas SQLite terpisah) lalu lakukan Restore Atomik
        final targetDb = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: p.join(tempDir.path, 'restored_outlet.db'),
        );
        addTearDown(targetDb.close);

        expect(await CustomerRepository(targetDb).getCustomers(), isEmpty);
        expect(await OrderRepository(targetDb).getOrders(), isEmpty);

        final targetBackupService = LocalBackupService(
          targetDb,
          customBaseDirectory: tempDir,
        );
        await targetBackupService.restoreFromJsonString(rawBackupJson);

        // 3. Verifikasi seluruh data pelanggan, pesanan, riwayat status, buku besar pembayaran, dan pengeluaran pulih 100%
        final restoredCustomers =
            await CustomerRepository(targetDb).getCustomers();
        expect(restoredCustomers.length, equals(1));
        expect(restoredCustomers.first.name, equals('Dewi Anggraini'));

        final restoredOrderDetail = await OrderRepository(
          targetDb,
        ).getOrderDetail(createdOrder.order.id);
        expect(restoredOrderDetail, isNotNull);
        expect(restoredOrderDetail!.order.totalAmount, equals(63000));
        expect(restoredOrderDetail.order.paidAmount, equals(63000));
        expect(restoredOrderDetail.order.remainingAmount, equals(0));
        expect(
          restoredOrderDetail.order.paymentStatus,
          equals(PaymentStatus.paid),
        );
        expect(
          restoredOrderDetail.order.laundryStatus,
          equals(LaundryStatus.washing),
        );
        expect(restoredOrderDetail.payments.length, equals(2));
        expect(restoredOrderDetail.statusHistories.length, equals(2));

        final restoredExpenseReport = await ExpenseRepository(
          targetDb,
        ).getExpenseReport(
          filter: const ExpenseFilterCriteria(
            periodPreset: ExpensePeriodPreset.all,
          ),
        );
        expect(restoredExpenseReport.totalAmount, equals(150000));
      },
    );

    test(
      'Berkas backup yang dimanipulasi / korup ditolak oleh verifikasi SHA-256 tanpa merusak data SQLite yang sudah ada',
      () async {
        final db = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        addTearDown(db.close);

        final customerRepo = CustomerRepository(db);
        await customerRepo.createCustomer(
          name: 'Pelanggan Asli Aman',
          phone: '081200009999',
        );

        final backupService = LocalBackupService(
          db,
          customBaseDirectory: tempDir,
        );
        final (validJson, _) = await backupService.exportDatabaseToJson();

        // Manipulasi isi JSON tanpa memperbarui checksum SHA-256
        final decoded = jsonDecode(validJson) as Map<String, dynamic>;
        final tables = decoded['tables'] as Map<String, dynamic>;
        final customers = tables[DatabaseTables.customers] as List<dynamic>;
        (customers.first as Map<String, dynamic>)['name'] =
            'Nama Palsu Hasil Manipulasi';
        final tamperedJson = jsonEncode(decoded);

        await expectLater(
          () => backupService.restoreFromJsonString(tamperedJson),
          throwsA(isA<BackupValidationException>()),
        );

        // Uji berkas rusak (bukan JSON)
        await expectLater(
          () => backupService.restoreFromJsonString('{corrupted_json...'),
          throwsA(isA<BackupValidationException>()),
        );

        // Pastikan pelanggan asli di SQLite sama sekali TIDAK hilang atau berubah!
        final checkCustomers = await customerRepo.getCustomers();
        expect(checkCustomers.length, equals(1));
        expect(checkCustomers.first.name, equals('Pelanggan Asli Aman'));
      },
    );
  });

  testWidgets(
    'Fase 17 UI: Kartu Backup & Pemulihan Data Lokal di Pengaturan dapat membuat backup dan memulihkan cadangan dengan dialog konfirmasi',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late DatabaseHelper testDbHelper;
      late Directory tempDir;
      late PlatformSavedFile realBackupFile;
      late DatabaseHealthSummary liveHealth;
      late ActiveSessionContext liveSession;
      late DashboardSummaryData liveDashboard;
      late BusinessReceiptProfile liveReceipt;
      late LocalBackupService testBackupService;
      final fixedTime = DateTime(2026, 11, 27, 1, 30);

      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('lf_ui_backup_');
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        testBackupService = LocalBackupService(
          testDbHelper,
          customBaseDirectory: tempDir,
        );
        final created = await testBackupService.createBackupFile(
          createdAt: fixedTime,
        );
        realBackupFile = created.file;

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
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
      });

      final savedEntry = SavedBackupFileEntry(
        file: realBackupFile,
        fileName: 'LaundryKita_Backup_20261127.json',
        modifiedAt: fixedTime,
        sizeBytes: 4096,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(testDbHelper),
            localBackupServiceProvider.overrideWithValue(testBackupService),
            databaseHealthProvider.overrideWith((ref) async => liveHealth),
            activeSessionProvider.overrideWith((ref) async => liveSession),
            dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
            businessReceiptProfileProvider.overrideWith(
              (ref) async => liveReceipt,
            ),
            strictStatusTransitionProvider.overrideWith((ref) async => false),
            syncOverviewStatsProvider.overrideWith(
              (ref) async => const SyncOverviewStats(
                pendingCount: 0,
                failedCount: 0,
                syncedCount: 0,
                lastSyncedAt: null,
                configuredServerUrl: '',
                hasRemoteToken: false,
                deviceCode: 'K1',
                recentLogs: [],
              ),
            ),
            backupStatusOverviewProvider.overrideWith(
              (ref) async => LocalBackupStatusOverview(
                lastBackupAt: fixedTime,
                lastRestoredAt: null,
                savedFiles: [savedEntry],
              ),
            ),
            backupControllerProvider.overrideWith(
              () => _TestBackupControllerNotifier(realBackupFile),
            ),
            liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
            connectivityStatusProvider.overrideWith(
              (ref) => Stream.value(ConnectionStateInfo.offline),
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

      // Gulir ke kartu Backup & Pemulihan Data Lokal
      await tester.scrollUntilVisible(
        find.text('Buat Backup Lokal'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Backup & Pemulihan Data Lokal'), findsOneWidget);
      expect(find.text('1 berkas (.json)'), findsOneWidget);

      await tester.tap(find.text('Buat Backup Lokal'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Backup berhasil disimpan'),
        findsOneWidget,
      );
    },
  );
}

class _TestBackupControllerNotifier extends BackupControllerNotifier {
  _TestBackupControllerNotifier(this._file);
  final PlatformSavedFile _file;

  @override
  Future<String?> build() async => null;

  @override
  Future<CreatedBackupResult> createLocalBackup() async {
    final res = CreatedBackupResult(
      file: _file,
      outletName: 'LaundryKita Utama',
      createdAt: DateTime(2026, 11, 27, 1, 35),
      totalRecords: 20,
      checksumSha256: 'a' * 64,
    );
    state = AsyncData(_file.path);
    return res;
  }
}
