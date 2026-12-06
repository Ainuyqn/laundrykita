import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Exception validasi bisnis untuk modul Pelanggan.
class CustomerValidationException implements Exception {
  const CustomerValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Paket detail pelanggan beserta riwayat pesanan lengkapnya.
class CustomerDetailBundle {
  const CustomerDetailBundle({
    required this.customer,
    required this.orders,
  });

  final CustomerModel customer;
  final List<OrderModel> orders;
}

/// Repository Offline-First untuk pengelolaan Pelanggan di SQLite + antrean Sync.
class CustomerRepository {
  const CustomerRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  static String normalizePhone(String rawPhone) {
    final trimmed = rawPhone.trim();
    final hasPlus = trimmed.startsWith('+');
    final digitsOnly = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return '';
    return hasPlus ? '+$digitsOnly' : digitsOnly;
  }

  static void _validateInputs({
    required String name,
    required String phone,
  }) {
    if (name.trim().length < 2) {
      throw const CustomerValidationException(
        'Nama pelanggan minimal 2 karakter.',
      );
    }
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8 || digits.length > 16) {
      throw const CustomerValidationException(
        'Nomor HP harus berisi 8 hingga 16 digit angka.',
      );
    }
  }

  Future<String> _resolveOutletId(String? outletId) async {
    if (outletId != null && outletId.isNotEmpty) {
      return outletId;
    }
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL AND is_active = 1',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return rows.first['id'] as String;
    }
    return InitialLocalSeeder.defaultOutletId;
  }

  /// Mengambil daftar pelanggan aktif beserta total pesanan & total nilai transaksinya.
  Future<List<CustomerModel>> getCustomers({
    String? outletId,
    String searchQuery = '',
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);
    final keyword = searchQuery.trim();

    final whereBuffer = StringBuffer('c.outlet_id = ? AND c.deleted_at IS NULL');
    final args = <Object?>[targetOutletId];

    if (keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      whereBuffer.write(
        ' AND (c.name LIKE ? OR c.phone LIKE ? OR COALESCE(c.address, \'\') LIKE ?)',
      );
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.rawQuery(
      '''
      SELECT c.*,
             COUNT(o.id) AS total_orders_count,
             COALESCE(SUM(o.total_amount), 0) AS total_transactions_amount
      FROM ${DatabaseTables.customers} c
      LEFT JOIN ${DatabaseTables.orders} o
        ON o.customer_id = c.id AND o.deleted_at IS NULL
      WHERE ${whereBuffer.toString()}
      GROUP BY c.id
      ORDER BY c.name COLLATE NOCASE ASC
      ''',
      args,
    );

    return rows.map(CustomerModel.fromMap).toList();
  }

  /// Mengambil detail 1 pelanggan beserta daftar riwayat pesanannya.
  Future<CustomerDetailBundle?> getCustomerDetail(String customerId) async {
    final db = await _dbHelper.database;

    final customerRows = await db.rawQuery(
      '''
      SELECT c.*,
             COUNT(o.id) AS total_orders_count,
             COALESCE(SUM(o.total_amount), 0) AS total_transactions_amount
      FROM ${DatabaseTables.customers} c
      LEFT JOIN ${DatabaseTables.orders} o
        ON o.customer_id = c.id AND o.deleted_at IS NULL
      WHERE c.id = ? AND c.deleted_at IS NULL
      GROUP BY c.id
      LIMIT 1
      ''',
      [customerId],
    );

    if (customerRows.isEmpty) {
      return null;
    }

    final customer = CustomerModel.fromMap(customerRows.first);
    final orderRows = await db.query(
      DatabaseTables.orders,
      where: 'customer_id = ? AND deleted_at IS NULL',
      whereArgs: [customerId],
      orderBy: 'transaction_date DESC, created_at DESC',
    );
    final orders = orderRows.map(OrderModel.fromMap).toList();

    return CustomerDetailBundle(
      customer: customer,
      orders: orders,
    );
  }

  /// Menambah pelanggan baru secara atomik ke SQLite dan antrean sinkronisasi.
  Future<CustomerModel> createCustomer({
    String? outletId,
    required String name,
    required String phone,
    String? address,
    String? notes,
    String? deviceId,
  }) async {
    final normalizedPhone = normalizePhone(phone);
    _validateInputs(name: name, phone: normalizedPhone);

    final targetOutletId = await _resolveOutletId(outletId);
    final now = DateTime.now().toUtc();
    final cleanAddress =
        (address == null || address.trim().isEmpty) ? null : address.trim();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final duplicate = await txn.query(
        DatabaseTables.customers,
        columns: ['id', 'name'],
        where: 'outlet_id = ? AND phone = ? AND deleted_at IS NULL',
        whereArgs: [targetOutletId, normalizedPhone],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw CustomerValidationException(
          'Nomor HP $normalizedPhone sudah terdaftar atas nama ${duplicate.first['name']}.',
        );
      }

      final customer = CustomerModel(
        id: _uuid.v4(),
        outletId: targetOutletId,
        name: name.trim(),
        phone: normalizedPhone,
        address: cleanAddress,
        notes: cleanNotes,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
        deviceId: deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.insert(DatabaseTables.customers, customer.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.customers,
        entityId: customer.id,
        action: 'upsert',
        payload: customer.toMap(),
      );

      return customer;
    });
  }

  /// Memperbarui data pelanggan di SQLite + mencatat antrean sinkronisasi.
  Future<CustomerModel> updateCustomer({
    required String customerId,
    required String name,
    required String phone,
    String? address,
    String? notes,
    String? deviceId,
  }) async {
    final normalizedPhone = normalizePhone(phone);
    _validateInputs(name: name, phone: normalizedPhone);

    final now = DateTime.now().toUtc();
    final cleanAddress =
        (address == null || address.trim().isEmpty) ? null : address.trim();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.customers,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [customerId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const CustomerValidationException('Data pelanggan tidak ditemukan.');
      }

      final existing = CustomerModel.fromMap(existingRows.first);

      final duplicate = await txn.query(
        DatabaseTables.customers,
        columns: ['id', 'name'],
        where: 'outlet_id = ? AND phone = ? AND id != ? AND deleted_at IS NULL',
        whereArgs: [existing.outletId, normalizedPhone, customerId],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw CustomerValidationException(
          'Nomor HP $normalizedPhone sudah digunakan oleh ${duplicate.first['name']}.',
        );
      }

      final updated = CustomerModel(
        id: existing.id,
        outletId: existing.outletId,
        name: name.trim(),
        phone: normalizedPhone,
        address: cleanAddress,
        notes: cleanNotes,
        createdAt: existing.createdAt,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.customers,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [customerId],
      );

      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.customers,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );

      return updated;
    });
  }

  /// Menghapus pelanggan secara soft-delete jika belum memiliki riwayat transaksi.
  Future<void> deleteCustomer(
    String customerId, {
    String? deviceId,
  }) async {
    final now = DateTime.now().toUtc();

    await _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.customers,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [customerId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const CustomerValidationException('Data pelanggan tidak ditemukan.');
      }

      final orderCountResult = await txn.rawQuery(
        'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.orders} WHERE customer_id = ? AND deleted_at IS NULL',
        [customerId],
      );
      final orderCount = (orderCountResult.first['cnt'] as num?)?.toInt() ?? 0;
      if (orderCount > 0) {
        throw CustomerValidationException(
          'Pelanggan tidak dapat dihapus karena memiliki $orderCount riwayat pesanan.',
        );
      }

      final existing = CustomerModel.fromMap(existingRows.first);
      final softDeleted = existing.copyWith(
        updatedAt: now,
        deletedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.customers,
        softDeleted.toMap(),
        where: 'id = ?',
        whereArgs: [customerId],
      );

      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.customers,
        entityId: softDeleted.id,
        action: 'delete',
        payload: softDeleted.toMap(),
      );
    });
  }
}
