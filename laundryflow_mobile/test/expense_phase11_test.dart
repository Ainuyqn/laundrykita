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
import 'package:laundryflow/providers/expense_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/expense_repository.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('Fase 11 ExpenseRepository SQLite Offline-First Tests', () {
    late DatabaseHelper dbHelper;
    late ExpenseRepository repository;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repository = ExpenseRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('CRUD pengeluaran, filter tanggal & kategori, pencarian, laporan per kategori, dan soft-delete', () async {
      final refToday = DateTime(2026, 11, 26, 13, 30);
      final lastMonth = DateTime(2026, 10, 15, 10, 0);

      final e1 = await repository.createExpense(
        title: 'Detergen Cair 20L',
        category: ExpenseCategory.detergen,
        amount: 120000,
        expenseDate: refToday,
        notes: 'Grosir Kimia Bersih',
        staffName: 'Admin',
      );
      final e2 = await repository.createExpense(
        title: 'Token Listrik Mesin Pengering',
        category: ExpenseCategory.listrik,
        amount: 80000,
        expenseDate: refToday.subtract(const Duration(days: 2)),
        staffName: 'Owner',
      );
      final eOld = await repository.createExpense(
        title: 'Servis Bearing Mesin Cuci',
        category: ExpenseCategory.perawatanMesin,
        amount: 250000,
        expenseDate: lastMonth,
        staffName: 'Owner',
      );

      // Edit e1 -> nominal menjadi Rp120.000 tetap, judul diperbarui, sync_version = 2
      final updatedE1 = await repository.updateExpense(
        expenseId: e1.id,
        title: 'Detergen Cair 20L Premium',
        category: ExpenseCategory.detergen,
        amount: 120000,
        expenseDate: refToday,
        notes: 'Grosir Kimia Bersih',
      );
      expect(updatedE1.syncVersion, equals(2));

      // 1. Filter Bulan Ini (Nov 2026): harus memuat e1 (Rp120.000) + e2 (Rp80.000) = Rp200.000
      final thisMonthReport = await repository.getExpenseReport(
        filter: const ExpenseFilterCriteria(
          periodPreset: ExpensePeriodPreset.thisMonth,
        ),
        referenceNow: refToday,
      );
      expect(thisMonthReport.itemsCount, equals(2));
      expect(thisMonthReport.totalAmount, equals(200000));
      expect(thisMonthReport.categoryBreakdowns.first.category, equals(ExpenseCategory.detergen));
      expect(thisMonthReport.categoryBreakdowns.first.percentage, closeTo(60.0, 0.01));

      // 2. Filter Hari Ini: hanya e1 (Rp120.000)
      final todayReport = await repository.getExpenseReport(
        filter: const ExpenseFilterCriteria(
          periodPreset: ExpensePeriodPreset.today,
        ),
        referenceNow: refToday,
      );
      expect(todayReport.itemsCount, equals(1));
      expect(todayReport.totalAmount, equals(120000));

      // 3. Filter Semua Waktu + Pencarian "Bearing" -> hanya eOld
      final searchReport = await repository.getExpenseReport(
        filter: const ExpenseFilterCriteria(
          periodPreset: ExpensePeriodPreset.all,
          searchQuery: 'Bearing',
        ),
        referenceNow: refToday,
      );
      expect(searchReport.itemsCount, equals(1));
      expect(searchReport.expenses.first.id, equals(eOld.id));

      // 4. Filter Kategori Listrik
      final listrikReport = await repository.getExpenseReport(
        filter: const ExpenseFilterCriteria(
          periodPreset: ExpensePeriodPreset.all,
          category: ExpenseCategory.listrik,
        ),
        referenceNow: refToday,
      );
      expect(listrikReport.itemsCount, equals(1));
      expect(listrikReport.expenses.first.id, equals(e2.id));

      // 5. Soft-delete e2 -> hilang dari laporan aktif
      await repository.deleteExpense(e2.id);
      final afterDelete = await repository.getExpenseReport(
        filter: const ExpenseFilterCriteria(
          periodPreset: ExpensePeriodPreset.thisMonth,
        ),
        referenceNow: refToday,
      );
      expect(afterDelete.itemsCount, equals(1));
      expect(afterDelete.totalAmount, equals(120000));
    });
  });

  testWidgets(
    'Fase 11 UI: Layar Pengeluaran menampilkan ringkasan biaya, dialog konfirmasi hapus, modal tambah, dan Tab Laporan Kategori tanpa overflow',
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
      late ExpenseReportSummary liveExpenseReport;
      final fixedTime = DateTime(2026, 11, 26, 13, 35);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final expenseRepo = ExpenseRepository(testDbHelper);
        await expenseRepo.createExpense(
          title: 'Pewangi Laundry Sakura 5L',
          category: ExpenseCategory.pewangi,
          amount: 75000,
          expenseDate: fixedTime,
          notes: 'Aroma favorit pelanggan',
          staffName: 'Owner',
        );
        await expenseRepo.createExpense(
          title: 'Plastik Packing PP 2kg',
          category: ExpenseCategory.plastik,
          amount: 25000,
          expenseDate: fixedTime,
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
        liveExpenseReport = await expenseRepo.getExpenseReport(
          filter: const ExpenseFilterCriteria(
            periodPreset: ExpensePeriodPreset.thisMonth,
          ),
          referenceNow: fixedTime,
        );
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
            expenseReportProvider.overrideWith((ref) async => liveExpenseReport),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka Drawer -> navigasi ke menu Pengeluaran (indeks 7)
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppRoutes.allMenus[7].title));
      await tester.pumpAndSettle();

      expect(find.text('Pewangi Laundry Sakura 5L'), findsOneWidget);
      expect(find.text('Catat Pengeluaran'), findsOneWidget);

      // Uji dialog konfirmasi hapus (lalu batalkan agar data tetap utuh)
      await tester.tap(find.byTooltip('Hapus Pengeluaran').first);
      await tester.pumpAndSettle();
      expect(find.text('Hapus Catatan Pengeluaran?'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      // Pindah ke Tab "Laporan per Kategori"
      await tester.tap(find.text('Laporan per Kategori'));
      await tester.pumpAndSettle();

      expect(find.textContaining('75.0% dari total pengeluaran'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsAtLeastNWidgets(2));
    },
  );
}
