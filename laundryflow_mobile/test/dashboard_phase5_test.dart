import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';
import 'package:laundryflow/repositories/dashboard_repository.dart';

void main() {
  late DatabaseHelper dbHelper;
  late DashboardRepository repository;

  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('id_ID');
  });

  setUp(() async {
    dbHelper = await DatabaseHelper.openCustom(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    repository = DashboardRepository(dbHelper);
  });

  tearDown(() async {
    await dbHelper.close();
  });

  test('Dashboard pada database baru bernilai 0 tanpa data transaksi dummy', () async {
    final refNow = DateTime(2026, 11, 26, 13, 0);
    final summary = await repository.loadSummary(referenceNow: refNow);

    expect(summary.outletName, equals('LaundryKita Utama'));
    expect(summary.todayTransactionsCount, equals(0));
    expect(summary.todayRevenueAmount, equals(0));
    expect(summary.todayExpenseAmount, equals(0));
    expect(summary.incomingOrdersCount, equals(0));
    expect(summary.processingOrdersCount, equals(0));
    expect(summary.readyForPickupCount, equals(0));
    expect(summary.pickedUpCount, equals(0));
    expect(summary.unpaidOrdersCount, equals(0));
    expect(summary.unpaidRemainingTotal, equals(0));
    expect(summary.last7DaysRevenue.length, equals(7));
    expect(summary.total7DaysRevenue, equals(0));
    expect(summary.recentOrders, isEmpty);
    expect(summary.recentActivities, isEmpty);
  });

  test('Dashboard menghitung metrik harian, status antrean, piutang, grafik 7 hari, dan aktivitas secara akurat', () async {
    const uuid = Uuid();
    final todayNoonLocal = DateTime(2026, 11, 26, 12, 0);
    final twoDaysAgoLocal = DateTime(2026, 11, 24, 14, 0);
    const outletId = InitialLocalSeeder.defaultOutletId;

    await dbHelper.runInTransaction((txn) async {
      final customer = CustomerModel(
        id: uuid.v4(),
        outletId: outletId,
        name: 'Siti Aminah',
        phone: '081299998888',
        createdAt: twoDaysAgoLocal,
        updatedAt: twoDaysAgoLocal,
      );
      await txn.insert(DatabaseTables.customers, customer.toMap());

      // Order 1 (2 hari lalu, Lunas Rp50.000, status Siap Diambil)
      final order1 = OrderModel(
        id: uuid.v4(),
        outletId: outletId,
        orderNumber: 'LK-20261124-0001',
        customerId: customer.id,
        customerNameSnapshot: customer.name,
        customerPhoneSnapshot: customer.phone,
        createdByName: 'Owner',
        transactionDate: twoDaysAgoLocal,
        estimatedCompletionAt: twoDaysAgoLocal.add(const Duration(hours: 48)),
        laundryStatus: LaundryStatus.readyForPickup,
        subtotalAmount: 50000,
        totalAmount: 50000,
        paidAmount: 50000,
        remainingAmount: 0,
        paymentStatus: PaymentStatus.paid,
        createdAt: twoDaysAgoLocal,
        updatedAt: twoDaysAgoLocal,
      );
      await txn.insert(DatabaseTables.orders, order1.toMap());
      await txn.insert(
        DatabaseTables.payments,
        PaymentModel(
          id: uuid.v4(),
          outletId: outletId,
          orderId: order1.id,
          amount: 50000,
          paymentMethod: PaymentMethod.cash,
          paymentType: PaymentType.full,
          paymentDate: twoDaysAgoLocal,
          receivedByName: 'Owner',
          createdAt: twoDaysAgoLocal,
          updatedAt: twoDaysAgoLocal,
        ).toMap(),
      );

      // Order 2 (Hari ini, Total Rp40.000, DP Rp15.000, Sisa Rp25.000, status Sedang Dicuci)
      final order2 = OrderModel(
        id: uuid.v4(),
        outletId: outletId,
        orderNumber: 'LK-20261126-0001',
        customerId: customer.id,
        customerNameSnapshot: customer.name,
        customerPhoneSnapshot: customer.phone,
        createdByName: 'Kasir',
        transactionDate: todayNoonLocal,
        estimatedCompletionAt: todayNoonLocal.add(const Duration(hours: 48)),
        laundryStatus: LaundryStatus.washing,
        subtotalAmount: 40000,
        totalAmount: 40000,
        paidAmount: 15000,
        remainingAmount: 25000,
        paymentStatus: PaymentStatus.partial,
        createdAt: todayNoonLocal,
        updatedAt: todayNoonLocal,
      );
      await txn.insert(DatabaseTables.orders, order2.toMap());
      await txn.insert(
        DatabaseTables.payments,
        PaymentModel(
          id: uuid.v4(),
          outletId: outletId,
          orderId: order2.id,
          amount: 15000,
          paymentMethod: PaymentMethod.qris,
          paymentType: PaymentType.dp,
          paymentDate: todayNoonLocal,
          receivedByName: 'Kasir',
          createdAt: todayNoonLocal,
          updatedAt: todayNoonLocal,
        ).toMap(),
      );
      await txn.insert(
        DatabaseTables.orderStatusHistories,
        OrderStatusHistoryModel(
          id: uuid.v4(),
          orderId: order2.id,
          previousStatus: LaundryStatus.received,
          newStatus: LaundryStatus.washing,
          changedByName: 'Operator',
          changedAt: todayNoonLocal.add(const Duration(minutes: 15)),
          createdAt: todayNoonLocal,
          updatedAt: todayNoonLocal,
        ).toMap(),
      );

      // Order 3 (Hari ini, Total Rp30.000, Belum Bayar Rp0, Sisa Rp30.000, status Pesanan Masuk)
      final order3 = OrderModel(
        id: uuid.v4(),
        outletId: outletId,
        orderNumber: 'LK-20261126-0002',
        customerId: customer.id,
        customerNameSnapshot: customer.name,
        customerPhoneSnapshot: customer.phone,
        createdByName: 'Kasir',
        transactionDate: todayNoonLocal.add(const Duration(minutes: 30)),
        estimatedCompletionAt: todayNoonLocal.add(const Duration(hours: 24)),
        laundryStatus: LaundryStatus.received,
        subtotalAmount: 30000,
        totalAmount: 30000,
        paidAmount: 0,
        remainingAmount: 30000,
        paymentStatus: PaymentStatus.unpaid,
        createdAt: todayNoonLocal,
        updatedAt: todayNoonLocal,
      );
      await txn.insert(DatabaseTables.orders, order3.toMap());

      // Pengeluaran hari ini Rp18.000 (Detergen)
      await txn.insert(
        DatabaseTables.expenses,
        ExpenseModel(
          id: uuid.v4(),
          outletId: outletId,
          title: 'Beli Detergen Cair 5L',
          category: ExpenseCategory.detergen,
          amount: 18000,
          expenseDate: todayNoonLocal.add(const Duration(minutes: 45)),
          recordedByName: 'Admin',
          createdAt: todayNoonLocal,
          updatedAt: todayNoonLocal,
        ).toMap(),
      );
    });

    final summary = await repository.loadSummary(
      outletId: outletId,
      referenceNow: todayNoonLocal.add(const Duration(hours: 1)),
    );

    expect(summary.todayTransactionsCount, equals(2));
    expect(summary.todayOrderValueTotal, equals(70000));
    expect(summary.todayRevenueAmount, equals(15000));
    expect(summary.todayExpenseAmount, equals(18000));
    expect(summary.incomingOrdersCount, equals(1));
    expect(summary.processingOrdersCount, equals(1));
    expect(summary.readyForPickupCount, equals(1));
    expect(summary.pickedUpCount, equals(0));
    expect(summary.unpaidOrdersCount, equals(2));
    expect(summary.unpaidRemainingTotal, equals(55000)); // 25.000 + 30.000
    expect(summary.total7DaysRevenue, equals(65000)); // 50.000 + 15.000
    expect(summary.last7DaysRevenue.last.revenueAmount, equals(15000));
    expect(summary.last7DaysRevenue.last.expenseAmount, equals(18000));
    expect(summary.recentOrders.length, equals(3));
    expect(summary.recentOrders.first.orderNumber, equals('LK-20261126-0002'));
    expect(summary.recentActivities.length, equals(4)); // 2 payments + 1 status + 1 expense
  });
}
