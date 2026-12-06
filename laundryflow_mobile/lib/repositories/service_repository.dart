import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Exception validasi bisnis untuk modul Layanan dan Harga.
class ServiceValidationException implements Exception {
  const ServiceValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Repository Offline-First untuk pengelolaan Layanan & Harga di SQLite + antrean Sync.
class ServiceRepository {
  const ServiceRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  static void _validateInputs({
    required String name,
    required int price,
    required int estimatedHours,
  }) {
    if (name.trim().length < 2) {
      throw const ServiceValidationException(
        'Nama layanan minimal 2 karakter.',
      );
    }
    if (price <= 0) {
      throw const ServiceValidationException(
        'Harga layanan harus lebih besar dari Rp0.',
      );
    }
    if (estimatedHours <= 0 || estimatedHours > 720) {
      throw const ServiceValidationException(
        'Estimasi pengerjaan harus antara 1 hingga 720 jam.',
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

  /// Mengambil daftar layanan berdasarkan filter pencarian, kategori, dan status aktif.
  Future<List<ServiceModel>> getServices({
    String? outletId,
    String searchQuery = '',
    ServiceCategory? category,
    bool onlyActive = false,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);
    final keyword = searchQuery.trim();

    final whereParts = <String>['outlet_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[targetOutletId];

    if (onlyActive) {
      whereParts.add('is_active = 1');
    }
    if (category != null) {
      whereParts.add('category = ?');
      args.add(category.dbValue);
    }
    if (keyword.isNotEmpty) {
      whereParts.add('(name LIKE ? OR COALESCE(description, \'\') LIKE ?)');
      final pattern = '%$keyword%';
      args.addAll([pattern, pattern]);
    }

    final rows = await db.query(
      DatabaseTables.services,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'is_active DESC, category ASC, name COLLATE NOCASE ASC',
    );

    return rows.map(ServiceModel.fromMap).toList();
  }

  /// Menambah layanan baru ke SQLite dan antrean sinkronisasi secara atomik.
  Future<ServiceModel> createService({
    String? outletId,
    required String name,
    required ServiceCategory category,
    required ServiceUnitType unitType,
    required int price,
    required int estimatedHours,
    String? description,
    bool isActive = true,
    String? deviceId,
  }) async {
    _validateInputs(
      name: name,
      price: price,
      estimatedHours: estimatedHours,
    );

    final targetOutletId = await _resolveOutletId(outletId);
    final now = DateTime.now().toUtc();
    final cleanName = name.trim();
    final cleanDesc =
        (description == null || description.trim().isEmpty)
            ? null
            : description.trim();

    return _dbHelper.runInTransaction((txn) async {
      final duplicate = await txn.query(
        DatabaseTables.services,
        columns: ['id'],
        where:
            'outlet_id = ? AND LOWER(name) = LOWER(?) AND deleted_at IS NULL',
        whereArgs: [targetOutletId, cleanName],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw ServiceValidationException(
          'Layanan "$cleanName" sudah ada di katalog.',
        );
      }

      final service = ServiceModel(
        id: _uuid.v4(),
        outletId: targetOutletId,
        name: cleanName,
        category: category,
        unitType: unitType,
        price: price,
        estimatedHours: estimatedHours,
        description: cleanDesc,
        isActive: isActive,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
        deviceId: deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.insert(DatabaseTables.services, service.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.services,
        entityId: service.id,
        action: 'upsert',
        payload: service.toMap(),
      );

      return service;
    });
  }

  /// Memperbarui layanan di SQLite + menaikkan `sync_version` + antrean sinkronisasi.
  Future<ServiceModel> updateService({
    required String serviceId,
    required String name,
    required ServiceCategory category,
    required ServiceUnitType unitType,
    required int price,
    required int estimatedHours,
    String? description,
    required bool isActive,
    String? deviceId,
  }) async {
    _validateInputs(
      name: name,
      price: price,
      estimatedHours: estimatedHours,
    );

    final now = DateTime.now().toUtc();
    final cleanName = name.trim();
    final cleanDesc =
        (description == null || description.trim().isEmpty)
            ? null
            : description.trim();

    return _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.services,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [serviceId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const ServiceValidationException('Data layanan tidak ditemukan.');
      }
      final existing = ServiceModel.fromMap(existingRows.first);

      final duplicate = await txn.query(
        DatabaseTables.services,
        columns: ['id'],
        where:
            'outlet_id = ? AND LOWER(name) = LOWER(?) AND id != ? AND deleted_at IS NULL',
        whereArgs: [existing.outletId, cleanName, serviceId],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw ServiceValidationException(
          'Nama layanan "$cleanName" sudah digunakan layanan lain.',
        );
      }

      final updated = ServiceModel(
        id: existing.id,
        outletId: existing.outletId,
        name: cleanName,
        category: category,
        unitType: unitType,
        price: price,
        estimatedHours: estimatedHours,
        description: cleanDesc,
        isActive: isActive,
        createdAt: existing.createdAt,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.services,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [serviceId],
      );

      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.services,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );

      return updated;
    });
  }

  /// Mengaktifkan atau menonaktifkan layanan secara cepat tanpa menghapusnya.
  Future<ServiceModel> toggleServiceActive({
    required String serviceId,
    required bool isActive,
    String? deviceId,
  }) async {
    final now = DateTime.now().toUtc();

    return _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.services,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [serviceId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const ServiceValidationException('Data layanan tidak ditemukan.');
      }

      final existing = ServiceModel.fromMap(existingRows.first);
      final updated = existing.copyWith(
        isActive: isActive,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.services,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [serviceId],
      );

      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.services,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );

      return updated;
    });
  }

  /// Soft-delete layanan jika belum pernah digunakan pada item pesanan.
  Future<void> deleteService(
    String serviceId, {
    String? deviceId,
  }) async {
    final now = DateTime.now().toUtc();

    await _dbHelper.runInTransaction((txn) async {
      final existingRows = await txn.query(
        DatabaseTables.services,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [serviceId],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw const ServiceValidationException('Data layanan tidak ditemukan.');
      }

      final usageResult = await txn.rawQuery(
        'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.orderItems} WHERE service_id = ? AND deleted_at IS NULL',
        [serviceId],
      );
      final usageCount = (usageResult.first['cnt'] as num?)?.toInt() ?? 0;
      if (usageCount > 0) {
        throw ServiceValidationException(
          'Layanan sudah digunakan pada $usageCount rincian transaksi. Nonaktifkan layanan jika tidak ingin dipakai lagi di kasir.',
        );
      }

      final existing = ServiceModel.fromMap(existingRows.first);
      final softDeleted = existing.copyWith(
        isActive: false,
        updatedAt: now,
        deletedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
        deviceId: deviceId ?? existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.update(
        DatabaseTables.services,
        softDeleted.toMap(),
        where: 'id = ?',
        whereArgs: [serviceId],
      );

      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.services,
        entityId: softDeleted.id,
        action: 'delete',
        payload: softDeleted.toMap(),
      );
    });
  }
}
