import 'package:fl_chart/fl_chart.dart';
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
import 'package:laundryflow/providers/service_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Fase 4 & 5: Dashboard SQLite nyata, fl_chart, BottomNav, Drawer 11 menu, Offline banner, dan Dark Mode berfungsi',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late DatabaseHelper testDbHelper;
      late DatabaseHealthSummary liveSummary;
      late ActiveSessionContext liveSession;
      late List<ServiceModel> liveServices;
      late DashboardSummaryData liveDashboard;
      final fixedTime = DateTime(2026, 11, 26, 12, 35);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        liveSummary = await testDbHelper.getHealthSummary();
        final db = await testDbHelper.database;
        final outlet = OutletModel.fromMap(
          (await db.query(DatabaseTables.outlets, limit: 1)).first,
        );
        final user = UserModel.fromMap(
          (await db.query(DatabaseTables.users, limit: 1)).first,
        );
        liveSession = ActiveSessionContext(outlet: outlet, user: user);
        liveServices = (await db.query(
          DatabaseTables.services,
          orderBy: 'category ASC, name ASC',
        ))
            .map(ServiceModel.fromMap)
            .toList();
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);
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
            databaseHealthProvider.overrideWith((ref) async => liveSummary),
            activeSessionProvider.overrideWith((ref) async => liveSession),
            servicesListProvider.overrideWith(
              (ref) async => liveServices,
            ),
            workshopOrdersProvider.overrideWith((ref) async => const []),
            laundryStatusCountsProvider.overrideWith(
              (ref) async => {for (final s in LaundryStatus.values) s: 0},
            ),
            strictStatusTransitionProvider.overrideWith((ref) async => false),
            dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
            liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
            connectivityStatusProvider.overrideWith(
              (ref) => Stream.value(ConnectionStateInfo.offline),
            ),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // 1. Verifikasi Dashboard Fase 5 menampilkan Pusat Kendali Owner, metrik nyata & grafik fl_chart
      expect(find.text('LaundryKita Utama'), findsOneWidget);
      expect(find.textContaining('Mode Offline'), findsOneWidget);
      expect(find.text('Pusat Kendali Sistem Owner'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Tagihan Belum Lunas'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ringkasan Keuangan Hari Ini'), findsOneWidget);
      expect(find.text('Transaksi Hari Ini'), findsOneWidget);
      expect(find.text('Tagihan Belum Lunas'), findsOneWidget);

      // Scroll ke bawah pada Dashboard untuk memastikan Grafik fl_chart & Pesanan Terbaru tampil
      await tester.scrollUntilVisible(
        find.text('Grafik Pendapatan 7 Hari Terakhir'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(BarChart), findsOneWidget);

      // 2. Navigasi menggunakan Bottom Navigation ke tab "Proses"
      await tester.tap(find.text('Proses'));
      await tester.pumpAndSettle();

      expect(find.text('Aktif Workshop'), findsOneWidget);
      expect(find.text('Antrean Workshop Kosong'), findsOneWidget);

      // 3. Buka NavigationDrawer dan navigasi ke "Layanan dan Harga"
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Layanan dan Harga'));
      await tester.pumpAndSettle();

      expect(find.text('Cuci Express'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Cuci Reguler'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Cuci Reguler'), findsOneWidget);

      // 4. Buka NavigationDrawer dan navigasi ke "Profil Owner"
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Profil Owner'),
        150,
        scrollable: find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('Profil Owner'));
      await tester.pumpAndSettle();

      expect(find.text('Pemilik Utama (Owner)'), findsAtLeastNWidgets(1));
      expect(find.text('Role: Owner'), findsOneWidget);
      expect(find.text('Akses Tunggal Owner-Only'), findsOneWidget);

      // 5. Verifikasi tombol Ubah Mode Tema pada AppBar berfungsi
      await tester.tap(find.byTooltip('Ubah Mode Tema'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    },
  );
}
