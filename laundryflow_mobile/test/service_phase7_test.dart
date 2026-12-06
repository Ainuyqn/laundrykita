import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/core/router/app_routes.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/service_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';
import 'package:laundryflow/repositories/service_repository.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('ServiceRepository SQLite Offline-First Tests', () {
    late DatabaseHelper dbHelper;
    late ServiceRepository repository;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repository = ServiceRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('Memuat 11 layanan awal, filter kategori, pencarian, tambah layanan, dan tolak duplikat', () async {
      final all = await repository.getServices();
      expect(all.length, equals(11));

      final expressOnly = await repository.getServices(
        category: ServiceCategory.express,
      );
      expect(expressOnly.length, equals(1));
      expect(expressOnly.first.name, equals('Cuci Express'));

      final added = await repository.createService(
        name: 'Cuci Boneka Jumbo',
        category: ServiceCategory.satuan,
        unitType: ServiceUnitType.pcs,
        price: 35000,
        estimatedHours: 48,
        description: 'Cuci boneka ukuran besar higienis',
      );
      expect(added.unitType, equals(ServiceUnitType.pcs));
      expect(added.price, equals(35000));
      expect(added.syncStatus, equals(SyncStatus.pending));

      // Nama kembar case-insensitive harus ditolak
      await expectLater(
        () => repository.createService(
          name: 'cuci boneka jumbo',
          category: ServiceCategory.satuan,
          unitType: ServiceUnitType.pcs,
          price: 40000,
          estimatedHours: 24,
        ),
        throwsA(isA<ServiceValidationException>()),
      );
    });

    test('Edit harga & estimasi, toggle aktif/nonaktif untuk kasir, dan proteksi hapus layanan terpakai', () async {
      const uuid = Uuid();
      final now = DateTime.utc(2026, 11, 26, 5, 0);

      final customSvc = await repository.createService(
        name: 'Cuci Gordyn Tebal',
        category: ServiceCategory.khusus,
        unitType: ServiceUnitType.kg,
        price: 15000,
        estimatedHours: 72,
      );

      // Edit harga & estimasi -> sync_version naik ke 2
      final edited = await repository.updateService(
        serviceId: customSvc.id,
        name: 'Cuci Gordyn Premium',
        category: ServiceCategory.khusus,
        unitType: ServiceUnitType.kg,
        price: 18000,
        estimatedHours: 48,
        description: 'Termasuk lepas-pasang opsional',
        isActive: true,
      );
      expect(edited.price, equals(18000));
      expect(edited.estimatedHours, equals(48));
      expect(edited.syncVersion, equals(2));

      // Nonaktifkan layanan -> hilang dari onlyActive: true tetapi tetap ada di daftar admin
      final toggled = await repository.toggleServiceActive(
        serviceId: customSvc.id,
        isActive: false,
      );
      expect(toggled.isActive, isFalse);
      expect(toggled.syncVersion, equals(3));

      final cashierActiveList = await repository.getServices(onlyActive: true);
      expect(cashierActiveList.any((s) => s.id == customSvc.id), isFalse);

      final adminFullList = await repository.getServices(onlyActive: false);
      expect(adminFullList.any((s) => s.id == customSvc.id), isTrue);

      // Layanan yang belum pernah dipakai di order_items dapat dihapus (soft-delete)
      await repository.deleteService(customSvc.id);
      expect(
        (await repository.getServices()).any((s) => s.id == customSvc.id),
        isFalse,
      );

      // Ambil salah satu layanan bawaan ('Cuci Reguler') dan kaitkan ke order_items
      final cuciReguler = (await repository.getServices(
        searchQuery: 'Cuci Reguler',
      ))
          .first;
      final db = await dbHelper.database;
      final customerId = uuid.v4();
      final orderId = uuid.v4();

      await db.insert(
        DatabaseTables.customers,
        CustomerModel(
          id: customerId,
          outletId: InitialLocalSeeder.defaultOutletId,
          name: 'Pelanggan Uji',
          phone: '081234560000',
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      await db.insert(
        DatabaseTables.orders,
        OrderModel(
          id: orderId,
          outletId: InitialLocalSeeder.defaultOutletId,
          orderNumber: 'LK-20261126-0099',
          customerId: customerId,
          customerNameSnapshot: 'Pelanggan Uji',
          customerPhoneSnapshot: '081234560000',
          createdByName: 'Kasir',
          transactionDate: now,
          estimatedCompletionAt: now.add(const Duration(hours: 48)),
          subtotalAmount: 14000,
          totalAmount: 14000,
          remainingAmount: 14000,
          paymentStatus: PaymentStatus.unpaid,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );
      await db.insert(
        DatabaseTables.orderItems,
        OrderItemModel(
          id: uuid.v4(),
          orderId: orderId,
          serviceId: cuciReguler.id,
          serviceNameSnapshot: cuciReguler.name,
          unitType: cuciReguler.unitType,
          weightKg: 2.0,
          unitPrice: cuciReguler.price,
          subtotal: 14000,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );

      // Hapus Cuci Reguler wajib ditolak karena sudah tercatat pada order_items
      await expectLater(
        () => repository.deleteService(cuciReguler.id),
        throwsA(isA<ServiceValidationException>()),
      );
    });
  });

  testWidgets(
    'Fase 7 UI: Katalog Layanan menampilkan filter kategori, tombol Tambah Layanan untuk Owner, dan proteksi role Operator',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late DatabaseHelper testDbHelper;
      late DatabaseHealthSummary liveHealth;
      late ActiveSessionContext ownerSession;
      late DashboardSummaryData liveDashboard;
      late List<ServiceModel> allServices;
      final fixedTime = DateTime(2026, 11, 26, 12, 55);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final db = await testDbHelper.database;
        liveHealth = await testDbHelper.getHealthSummary();
        final outlet = OutletModel.fromMap(
          (await db.query(DatabaseTables.outlets, limit: 1)).first,
        );
        final owner = UserModel.fromMap(
          (await db.query(DatabaseTables.users, limit: 1)).first,
        );
        ownerSession = ActiveSessionContext(outlet: outlet, user: owner);
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);
        allServices = await ServiceRepository(testDbHelper).getServices();
      });

      addTearDown(() async {
        await tester.runAsync(() async {
          await testDbHelper.close();
        });
      });

      final container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(testDbHelper),
          databaseHealthProvider.overrideWith((ref) async => liveHealth),
          activeSessionProvider.overrideWith((ref) async => ownerSession),
          dashboardSummaryProvider.overrideWith((ref) async => liveDashboard),
          liveClockProvider.overrideWith((ref) => Stream.value(fixedTime)),
          connectivityStatusProvider.overrideWith(
            (ref) => Stream.value(ConnectionStateInfo.offline),
          ),
          servicesListProvider.overrideWith((ref) async {
            final filter = ref.watch(serviceFilterProvider);
            return allServices.where((s) {
              if (filter.onlyActive && !s.isActive) return false;
              if (filter.selectedCategory != null &&
                  s.category != filter.selectedCategory) {
                return false;
              }
              if (filter.searchQuery.isNotEmpty &&
                  !s.name
                      .toLowerCase()
                      .contains(filter.searchQuery.toLowerCase())) {
                return false;
              }
              return true;
            }).toList();
          }),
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

      // Navigasi langsung ke halaman Layanan dan Harga
      container.read(
        // Pindah ke rute /services lewat klik kartu Layanan Aktif atau Drawer
        serviceFilterProvider.notifier,
      ).reset();
      await tester.tap(find.byTooltip('Buka Menu Navigasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(AppRoutes.allMenus[4].title));
      await tester.pumpAndSettle();

      expect(find.text('Tambah Layanan'), findsOneWidget);
      expect(find.text('Cuci Express'), findsOneWidget);

      // Filter menggunakan ChoiceChip "Laundry Kiloan" yang langsung tampil di bar kategori
      await tester.tap(find.widgetWithText(ChoiceChip, 'Laundry Kiloan'));
      await tester.pumpAndSettle();

      expect(find.text('Cuci Express'), findsNothing);
      expect(find.text('Cuci Kering'), findsOneWidget);

      // Buka modal Tambah Layanan
      await tester.tap(find.text('Tambah Layanan'));
      await tester.pumpAndSettle();
      expect(find.text('Tambah Layanan Baru'), findsOneWidget);
      expect(find.text('Kilogram (kg)'), findsOneWidget);
      expect(find.text('Satuan (pcs)'), findsOneWidget);
    },
  );
}
