import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import 'package:laundryflow/core/security/password_hasher.dart';
import 'package:laundryflow/database/database_helper.dart';
import 'package:laundryflow/database/database_tables.dart';
import 'package:laundryflow/database/seeders/initial_local_seeder.dart';
import 'package:laundryflow/models/models.dart';

void main() {
  late DatabaseHelper dbHelper;

  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    dbHelper = await DatabaseHelper.openCustom(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
  });

  tearDown(() async {
    await dbHelper.close();
  });

  test('Migrasi V1 membuat seluruh 11 tabel inti + sync_queue + order_sequences', () async {
    final db = await dbHelper.database;
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    );
    final tableNames = rows.map((r) => r['name'] as String).toSet();

    for (final requiredTable in DatabaseTables.coreTables) {
      expect(
        tableNames.contains(requiredTable),
        isTrue,
        reason: 'Tabel $requiredTable wajib tersedia di SQLite',
      );
    }
    expect(tableNames.contains(DatabaseTables.syncQueue), isTrue);
    expect(tableNames.contains(DatabaseTables.orderSequences), isTrue);
  });

  test('Seeder awal menyiapkan outlet, slot tunggal Owner tanpa password default, 11 layanan, dan settings', () async {
    final db = await dbHelper.database;
    final summary = await dbHelper.getHealthSummary();

    expect(summary.servicesCount, equals(11));
    expect(summary.ordersCount, equals(0)); // Tidak boleh ada transaksi dummy!

    final userRows = await db.query(
      DatabaseTables.users,
      where: 'id = ?',
      whereArgs: [InitialLocalSeeder.defaultOwnerUserId],
    );
    expect(userRows.length, equals(1));

    final owner = UserModel.fromMap(userRows.first);
    expect(owner.role, equals(UserRole.owner));
    expect(
      owner.passwordHash,
      equals(InitialLocalSeeder.uninitializedPasswordMarker),
    );
    // Sebelum aktivasi satu-kali, password apa pun wajib ditolak!
    expect(PasswordHasher.verifyPassword('123456', owner.passwordHash), isFalse);

    final strongHash = PasswordHasher.hashPassword('StrongOwner#2026');
    expect(strongHash.startsWith('sha256\$'), isTrue);
    expect(
      PasswordHasher.verifyPassword('StrongOwner#2026', strongHash),
      isTrue,
    );
    expect(
      PasswordHasher.verifyPassword('salah-pin', strongHash),
      isFalse,
    );
  });

  test('Foreign key aktif dan menolak order dengan customer_id tidak valid', () async {
    final db = await dbHelper.database;
    final now = DateTime.now().toUtc();

    final invalidOrder = OrderModel(
      id: const Uuid().v4(),
      outletId: InitialLocalSeeder.defaultOutletId,
      orderNumber: 'LK-20261126-9999',
      customerId: 'uuid-pelanggan-tidak-ada',
      customerNameSnapshot: 'Tes Gagal FK',
      customerPhoneSnapshot: '08111',
      createdByName: 'Kasir',
      transactionDate: now,
      estimatedCompletionAt: now.add(const Duration(hours: 48)),
      subtotalAmount: 35000,
      totalAmount: 35000,
      remainingAmount: 35000,
      paymentStatus: PaymentStatus.unpaid,
      createdAt: now,
      updatedAt: now,
    );

    await expectLater(
      () => db.insert(DatabaseTables.orders, invalidOrder.toMap()),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('Generator nomor order offline atomik menghasilkan urutan unik LF-YYYYMMDD-XXXX', () async {
    final txDate = DateTime(2026, 11, 26, 10, 30);

    final firstNo = await dbHelper.generateNextOrderNumber(
      outletId: InitialLocalSeeder.defaultOutletId,
      deviceCode: 'K1',
      transactionDate: txDate,
    );
    final secondNo = await dbHelper.generateNextOrderNumber(
      outletId: InitialLocalSeeder.defaultOutletId,
      deviceCode: 'K1',
      transactionDate: txDate,
    );
    final multiDeviceNo = await dbHelper.generateNextOrderNumber(
      outletId: InitialLocalSeeder.defaultOutletId,
      deviceCode: 'K2',
      transactionDate: txDate,
      includeDeviceCode: true,
    );

    expect(firstNo, equals('LK-20261126-0001'));
    expect(secondNo, equals('LK-20261126-0002'));
    expect(multiDeviceNo, equals('LK-20261126-K2-0001'));
  });

  test('Simpan atomik pelanggan, transaksi, item, histori status, pembayaran, dan antrean sync', () async {
    const uuid = Uuid();
    final now = DateTime.utc(2026, 11, 26, 5, 0);
    final db = await dbHelper.database;

    final serviceRow = (await db.query(
      DatabaseTables.services,
      where: 'name = ?',
      whereArgs: ['Cuci Reguler'],
      limit: 1,
    ))
        .first;
    final cuciReguler = ServiceModel.fromMap(serviceRow);

    final customerId = uuid.v4();
    final orderId = uuid.v4();

    await dbHelper.runInTransaction((txn) async {
      final customer = CustomerModel(
        id: customerId,
        outletId: InitialLocalSeeder.defaultOutletId,
        name: 'Budi Santoso',
        phone: '081234567890',
        address: 'Jl. Melati No. 10',
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(DatabaseTables.customers, customer.toMap());
      await dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.customers,
        entityId: customer.id,
        action: 'upsert',
        payload: customer.toMap(),
      );

      final orderNo = await dbHelper.generateNextOrderNumber(
        executor: txn,
        outletId: InitialLocalSeeder.defaultOutletId,
        deviceCode: 'K1',
        transactionDate: now,
      );

      // Rumus Master Prompt Bagian 8: (5 kg * 7.000) + 10.000 - 5.000 = Rp40.000, DP Rp15.000 -> Sisa Rp25.000
      final order = OrderModel(
        id: orderId,
        outletId: InitialLocalSeeder.defaultOutletId,
        orderNumber: orderNo,
        customerId: customerId,
        customerNameSnapshot: customer.name,
        customerPhoneSnapshot: customer.phone,
        createdBy: InitialLocalSeeder.defaultOwnerUserId,
        createdByName: 'Owner',
        transactionDate: now,
        estimatedCompletionAt: now.add(Duration(hours: cuciReguler.estimatedHours)),
        laundryStatus: LaundryStatus.received,
        subtotalAmount: 35000,
        additionalFee: 10000,
        additionalFeeNote: 'Antar-Jemput',
        discountAmount: 5000,
        totalAmount: 40000,
        paidAmount: 15000,
        remainingAmount: 25000,
        paymentStatus: PaymentStatus.fromAmounts(
          totalAmount: 40000,
          paidAmount: 15000,
        ),
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(DatabaseTables.orders, order.toMap());

      final item = OrderItemModel(
        id: uuid.v4(),
        orderId: orderId,
        serviceId: cuciReguler.id,
        serviceNameSnapshot: cuciReguler.name,
        unitType: cuciReguler.unitType,
        weightKg: 5.0,
        unitPrice: cuciReguler.price,
        subtotal: 35000,
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(DatabaseTables.orderItems, item.toMap());

      final statusHistory = OrderStatusHistoryModel(
        id: uuid.v4(),
        orderId: orderId,
        newStatus: LaundryStatus.received,
        changedBy: InitialLocalSeeder.defaultOwnerUserId,
        changedByName: 'Owner',
        notes: 'Pesanan masuk di kasir',
        changedAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(DatabaseTables.orderStatusHistories, statusHistory.toMap());

      final dpPayment = PaymentModel(
        id: uuid.v4(),
        outletId: InitialLocalSeeder.defaultOutletId,
        orderId: orderId,
        amount: 15000,
        paymentMethod: PaymentMethod.qris,
        paymentType: PaymentType.dp,
        paymentDate: now,
        receivedBy: InitialLocalSeeder.defaultOwnerUserId,
        receivedByName: 'Owner',
        notes: 'DP awal via QRIS',
        createdAt: now,
        updatedAt: now,
      );
      await txn.insert(DatabaseTables.payments, dpPayment.toMap());

      await dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orders,
        entityId: order.id,
        action: 'upsert',
        payload: order.toMap(),
      );
    });

    // Pastikan data tersimpan utuh dan edit catatan order TIDAK menghapus riwayat pembayaran
    await db.update(
      DatabaseTables.orders,
      {'notes': 'Pisahkan pakaian putih', 'sync_version': 2},
      where: 'id = ?',
      whereArgs: [orderId],
    );

    final savedOrder = OrderModel.fromMap(
      (await db.query(DatabaseTables.orders, where: 'id = ?', whereArgs: [orderId])).first,
    );
    final savedPayments = (await db.query(
      DatabaseTables.payments,
      where: 'order_id = ?',
      whereArgs: [orderId],
    ))
        .map(PaymentModel.fromMap)
        .toList();
    final summary = await dbHelper.getHealthSummary();

    expect(savedOrder.totalAmount, equals(40000));
    expect(savedOrder.remainingAmount, equals(25000));
    expect(savedOrder.paymentStatus, equals(PaymentStatus.partial));
    expect(savedOrder.notes, equals('Pisahkan pakaian putih'));
    expect(savedPayments.length, equals(1));
    expect(savedPayments.first.amount, equals(15000));
    expect(summary.pendingSyncCount, equals(2));
  });
}
