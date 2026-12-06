import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'package:laundryflow/app.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/providers/connectivity_provider.dart';
import 'package:laundryflow/providers/customer_provider.dart';
import 'package:laundryflow/providers/dashboard_provider.dart';
import 'package:laundryflow/providers/database_provider.dart';
import 'package:laundryflow/providers/session_provider.dart';
import 'package:laundryflow/repositories/customer_repository.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
    SharedPreferences.setMockInitialValues({});
  });

  group('CustomerRepository SQLite Offline-First Tests', () {
    late DatabaseHelper dbHelper;
    late CustomerRepository repository;

    setUp(() async {
      dbHelper = await DatabaseHelper.openCustom(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repository = CustomerRepository(dbHelper);
    });

    tearDown(() async {
      await dbHelper.close();
    });

    test('Tambah pelanggan menyimpan ke SQLite, menormalisasi HP, mencatat sync_queue, dan menolak duplikat', () async {
      final created = await repository.createCustomer(
        name: 'Andi Wijaya',
        phone: '0812-3456-7890',
        address: 'Jl. Kenanga No. 5',
        notes: 'Minta parfum lavender',
      );

      expect(created.name, equals('Andi Wijaya'));
      expect(created.phone, equals('081234567890'));
      expect(created.syncStatus, equals(SyncStatus.pending));
      expect(created.syncVersion, equals(1));

      final health = await dbHelper.getHealthSummary();
      expect(health.customersCount, equals(1));
      expect(health.pendingSyncCount, equals(1));

      // Nomor HP sama (walaupun format spasi berbeda) wajib ditolak
      await expectLater(
        () => repository.createCustomer(
          name: 'Andi Duplikat',
          phone: '0812 3456 7890',
        ),
        throwsA(isA<CustomerValidationException>()),
      );
    });

    test('Cari pelanggan, edit (sync_version naik), detail riwayat pesanan, dan proteksi hapus', () async {
      const uuid = Uuid();
      final now = DateTime.utc(2026, 11, 26, 4, 0);

      final c1 = await repository.createCustomer(
        name: 'Dewi Lestari',
        phone: '081311112222',
        address: 'Komplek Griya Asri',
      );
      final c2 = await repository.createCustomer(
        name: 'Rudi Hartono',
        phone: '085799990000',
        address: 'Jl. Sudirman',
      );

      // Pencarian berdasarkan nama, nomor HP, dan alamat
      expect((await repository.getCustomers(searchQuery: 'Dewi')).length, equals(1));
      expect((await repository.getCustomers(searchQuery: '0857')).length, equals(1));
      expect((await repository.getCustomers(searchQuery: 'Griya')).length, equals(1));
      expect((await repository.getCustomers(searchQuery: 'TidakAda')).isEmpty, isTrue);

      // Edit pelanggan c1 -> sync_version menjadi 2
      final updatedC1 = await repository.updateCustomer(
        customerId: c1.id,
        name: 'Dewi Lestari Putri',
        phone: '081311112222',
        address: 'Komplek Griya Asri Blok C2',
        notes: 'Pelanggan langganan bulanan',
      );
      expect(updatedC1.syncVersion, equals(2));
      expect(updatedC1.notes, equals('Pelanggan langganan bulanan'));

      // Tambahkan 1 order untuk Dewi agar riwayat & proteksi hapus teruji
      final db = await dbHelper.database;
      await db.insert(
        DatabaseTables.orders,
        OrderModel(
          id: uuid.v4(),
          outletId: InitialLocalSeeder.defaultOutletId,
          orderNumber: 'LK-20261126-0001',
          customerId: c1.id,
          customerNameSnapshot: updatedC1.name,
          customerPhoneSnapshot: updatedC1.phone,
          createdByName: 'Kasir',
          transactionDate: now,
          estimatedCompletionAt: now.add(const Duration(hours: 48)),
          subtotalAmount: 45000,
          totalAmount: 45000,
          paidAmount: 45000,
          remainingAmount: 0,
          paymentStatus: PaymentStatus.paid,
          createdAt: now,
          updatedAt: now,
        ).toMap(),
      );

      final detailC1 = await repository.getCustomerDetail(c1.id);
      expect(detailC1, isNotNull);
      expect(detailC1!.customer.totalOrdersCount, equals(1));
      expect(detailC1.customer.totalTransactionsAmount, equals(45000));
      expect(detailC1.orders.length, equals(1));
      expect(detailC1.orders.first.orderNumber, equals('LK-20261126-0001'));

      // Dewi punya pesanan aktif -> tidak boleh dihapus
      await expectLater(
        () => repository.deleteCustomer(c1.id),
        throwsA(isA<CustomerValidationException>()),
      );

      // Rudi belum punya pesanan -> berhasil soft-delete
      await repository.deleteCustomer(c2.id);
      final activeCustomers = await repository.getCustomers();
      expect(activeCustomers.length, equals(1));
      expect(activeCustomers.first.id, equals(c1.id));
    });
  });

  testWidgets(
    'Fase 6 UI: Daftar pelanggan menampilkan total belanja dan navigasi ke Detail Pelanggan beserta riwayat order',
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
      late List<CustomerModel> liveCustomers;
      late CustomerDetailBundle liveDetail;
      late String customerId;
      final fixedTime = DateTime(2026, 11, 26, 12, 45);

      await tester.runAsync(() async {
        testDbHelper = await DatabaseHelper.openCustom(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        );
        final customerRepo = CustomerRepository(testDbHelper);
        final created = await customerRepo.createCustomer(
          name: 'Ratna Sari',
          phone: '081122334455',
          address: 'Jl. Mawar No. 8',
          notes: 'Jangan disetrika terlalu panas',
        );
        customerId = created.id;

        final db = await testDbHelper.database;
        await db.insert(
          DatabaseTables.orders,
          OrderModel(
            id: const Uuid().v4(),
            outletId: InitialLocalSeeder.defaultOutletId,
            orderNumber: 'LK-20261126-0007',
            customerId: customerId,
            customerNameSnapshot: created.name,
            customerPhoneSnapshot: created.phone,
            createdByName: 'Kasir',
            transactionDate: fixedTime,
            estimatedCompletionAt: fixedTime.add(const Duration(hours: 24)),
            laundryStatus: LaundryStatus.washing,
            subtotalAmount: 60000,
            totalAmount: 60000,
            paidAmount: 20000,
            remainingAmount: 40000,
            paymentStatus: PaymentStatus.partial,
            createdAt: fixedTime,
            updatedAt: fixedTime,
          ).toMap(),
        );

        liveHealth = await testDbHelper.getHealthSummary();
        final outlet = OutletModel.fromMap(
          (await db.query(DatabaseTables.outlets, limit: 1)).first,
        );
        final user = UserModel.fromMap(
          (await db.query(DatabaseTables.users, limit: 1)).first,
        );
        liveSession = ActiveSessionContext(outlet: outlet, user: user);
        liveDashboard = await DashboardRepository(
          testDbHelper,
        ).loadSummary(referenceNow: fixedTime);
        liveCustomers = await customerRepo.getCustomers();
        liveDetail = (await customerRepo.getCustomerDetail(customerId))!;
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
            customersListProvider.overrideWith((ref) async => liveCustomers),
            customerDetailProvider(customerId).overrideWith(
              (ref) async => liveDetail,
            ),
          ],
          child: const LaundryKitaApp(),
        ),
      );

      await tester.pumpAndSettle();

      // Buka tab Pelanggan di Bottom Navigation
      await tester.tap(find.text('Pelanggan'));
      await tester.pumpAndSettle();

      expect(find.text('Ratna Sari'), findsOneWidget);
      expect(find.text('081122334455'), findsOneWidget);
      expect(find.text('1 pesanan'), findsOneWidget);

      // Ketuk kartu pelanggan untuk masuk ke halaman Detail Pelanggan
      await tester.tap(find.text('Ratna Sari'));
      await tester.pumpAndSettle();

      expect(find.text('Riwayat Pesanan Pelanggan'), findsOneWidget);
      expect(find.text('LK-20261126-0007'), findsOneWidget);
      expect(find.textContaining('Jangan disetrika terlalu panas'), findsOneWidget);
    },
  );
}
