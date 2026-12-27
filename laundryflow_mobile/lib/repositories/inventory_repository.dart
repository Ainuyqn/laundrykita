import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Exception validasi aturan bisnis Stok Bahan Laundry (PB-06).
class InventoryValidationException implements Exception {
  const InventoryValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Repository pengelolaan Stok Bahan Deterjen, Pewangi, & Operasional Laundry (Sprint 2 — PB-06).
/// Seluruh mutasi stok dijalankan dalam transaksi SQLite atomik dan tercatat pada `inventory_movements`.
class InventoryRepository {
  InventoryRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  Future<String> _resolvePrimaryOutletId(DatabaseExecutor exec) async {
    final rows = await exec.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return rows.first['id'] as String;
    }
    return InitialLocalSeeder.defaultOutletId;
  }

  /// Memuat daftar bahan operasional dengan filter kategori, pencarian, dan filter stok menipis.
  Future<List<InventoryItemModel>> getItems({
    InventoryCategory? category,
    String searchQuery = '',
    bool onlyLowStock = false,
    bool includeInactive = true,
  }) async {
    final db = await _dbHelper.database;
    final whereParts = <String>['deleted_at IS NULL'];
    final args = <Object?>[];

    if (!includeInactive) {
      whereParts.add('is_active = 1');
    }
    if (category != null) {
      whereParts.add('category = ?');
      args.add(category.dbValue);
    }
    final trimmed = searchQuery.trim();
    if (trimmed.isNotEmpty) {
      whereParts.add('(LOWER(name) LIKE ? OR LOWER(COALESCE(notes, \'\')) LIKE ?)');
      final pattern = '%${trimmed.toLowerCase()}%';
      args.addAll([pattern, pattern]);
    }
    if (onlyLowStock) {
      whereParts.add('current_stock <= min_stock');
    }

    final rows = await db.query(
      DatabaseTables.inventoryItems,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'CASE WHEN current_stock <= min_stock THEN 0 ELSE 1 END ASC, category ASC, name ASC',
    );
    return rows.map(InventoryItemModel.fromMap).toList(growable: false);
  }

  /// Mengambil satu item bahan berdasarkan ID.
  Future<InventoryItemModel?> getItemById(String itemId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.inventoryItems,
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [itemId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return InventoryItemModel.fromMap(rows.first);
  }

  /// Menghitung metrik ringkasan stok bahan aktif, jumlah stok menipis, habis, dan nilai stok.
  Future<InventorySummaryMetrics> getSummaryMetrics() async {
    final db = await _dbHelper.database;
    final itemRows = await db.query(
      DatabaseTables.inventoryItems,
      where: 'deleted_at IS NULL AND is_active = 1',
    );
    final items = itemRows.map(InventoryItemModel.fromMap).toList();

    int lowCount = 0;
    int outCount = 0;
    int totalValue = 0;
    for (final item in items) {
      if (item.isOutOfStock) {
        outCount++;
      }
      if (item.isLowStock) {
        lowCount++;
      }
      totalValue += item.estimatedStockValue;
    }

    final movCountRows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM ${DatabaseTables.inventoryMovements}',
    );
    final movCount = (movCountRows.first['cnt'] as num?)?.toInt() ?? 0;

    return InventorySummaryMetrics(
      totalActiveItems: items.length,
      lowStockCount: lowCount,
      outOfStockCount: outCount,
      totalEstimatedValue: totalValue,
      totalMovementsCount: movCount,
    );
  }

  /// Mengambil riwayat mutasi stok (terbaru di atas) lengkap dengan nama & satuan bahan.
  Future<List<InventoryMovementModel>> getMovements({
    String? itemId,
    int limit = 50,
  }) async {
    final db = await _dbHelper.database;
    final whereClause = itemId != null ? 'WHERE m.item_id = ?' : '';
    final args = <Object?>[
      ?itemId,
      limit,
    ];

    final rows = await db.rawQuery('''
      SELECT
        m.*,
        i.name AS item_name,
        i.unit AS item_unit
      FROM ${DatabaseTables.inventoryMovements} m
      LEFT JOIN ${DatabaseTables.inventoryItems} i ON i.id = m.item_id
      $whereClause
      ORDER BY m.created_at DESC
      LIMIT ?
    ''', args);

    return rows.map(InventoryMovementModel.fromMap).toList(growable: false);
  }

  /// Menambahkan master bahan operasional baru (opsional sekaligus stok awal > 0).
  Future<InventoryItemModel> createItem({
    required String name,
    required InventoryCategory category,
    required InventoryUnit unit,
    double initialStock = 0,
    required double minStock,
    int unitCost = 0,
    String? notes,
    String? staffUserId,
    String staffName = 'Owner',
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 2) {
      throw const InventoryValidationException(
        'Nama bahan minimal 2 karakter.',
      );
    }
    if (initialStock < 0) {
      throw const InventoryValidationException(
        'Stok awal tidak boleh bernilai negatif.',
      );
    }
    if (minStock < 0) {
      throw const InventoryValidationException(
        'Batas minimum stok tidak boleh negatif.',
      );
    }
    if (unitCost < 0) {
      throw const InventoryValidationException(
        'Harga beli per satuan tidak boleh negatif.',
      );
    }

    return _dbHelper.runInTransaction((txn) async {
      final outletId = await _resolvePrimaryOutletId(txn);
      final duplicate = await txn.query(
        DatabaseTables.inventoryItems,
        columns: ['id'],
        where: 'outlet_id = ? AND LOWER(name) = ? AND deleted_at IS NULL',
        whereArgs: [outletId, cleanName.toLowerCase()],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw InventoryValidationException(
          'Bahan "$cleanName" sudah terdaftar di daftar stok.',
        );
      }

      final now = DateTime.now().toUtc();
      final cleanNotes = (notes ?? '').trim();
      final item = InventoryItemModel(
        id: _uuid.v4(),
        outletId: outletId,
        name: cleanName,
        category: category,
        unit: unit,
        currentStock: initialStock,
        minStock: minStock,
        unitCost: unitCost,
        notes: cleanNotes.isEmpty ? null : cleanNotes,
        isActive: true,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
      );

      await txn.insert(DatabaseTables.inventoryItems, item.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.inventoryItems,
        entityId: item.id,
        action: 'upsert',
        payload: item.toMap(),
      );

      if (initialStock > 0) {
        final movement = InventoryMovementModel(
          id: _uuid.v4(),
          outletId: outletId,
          itemId: item.id,
          itemName: item.name,
          itemUnit: item.unit,
          movementType: InventoryMovementType.restock,
          quantityDelta: initialStock,
          stockBefore: 0,
          stockAfter: initialStock,
          totalCost: (initialStock * unitCost).round(),
          notes: 'Stok awal pendaftaran bahan',
          recordedBy: staffUserId,
          recordedByName: staffName,
          createdAt: now,
        );
        await txn.insert(DatabaseTables.inventoryMovements, movement.toMap());
      }

      return item;
    });
  }

  /// Memperbarui informasi master bahan (nama, kategori, satuan, batas minimum, harga satuan, catatan).
  Future<InventoryItemModel> updateItem({
    required String itemId,
    required String name,
    required InventoryCategory category,
    required InventoryUnit unit,
    required double minStock,
    required int unitCost,
    String? notes,
    bool? isActive,
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 2) {
      throw const InventoryValidationException(
        'Nama bahan minimal 2 karakter.',
      );
    }
    if (minStock < 0 || unitCost < 0) {
      throw const InventoryValidationException(
        'Batas stok minimum dan harga satuan tidak boleh negatif.',
      );
    }

    return _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.inventoryItems,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventoryValidationException('Data bahan tidak ditemukan.');
      }
      final current = InventoryItemModel.fromMap(rows.first);

      final duplicate = await txn.query(
        DatabaseTables.inventoryItems,
        columns: ['id'],
        where:
            'outlet_id = ? AND LOWER(name) = ? AND id != ? AND deleted_at IS NULL',
        whereArgs: [current.outletId, cleanName.toLowerCase(), itemId],
        limit: 1,
      );
      if (duplicate.isNotEmpty) {
        throw InventoryValidationException(
          'Nama bahan "$cleanName" sudah digunakan item lain.',
        );
      }

      final now = DateTime.now().toUtc();
      final cleanNotes = (notes ?? '').trim();
      final updated = InventoryItemModel(
        id: current.id,
        outletId: current.outletId,
        name: cleanName,
        category: category,
        unit: unit,
        currentStock: current.currentStock,
        minStock: minStock,
        unitCost: unitCost,
        notes: cleanNotes.isEmpty ? null : cleanNotes,
        isActive: isActive ?? current.isActive,
        createdAt: current.createdAt,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: current.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.inventoryItems,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.inventoryItems,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );
      return updated;
    });
  }

  /// Mencatat penambahan Stok Masuk (Belanja / Restock) dan opsional mencatatnya otomatis ke Pengeluaran Operasional.
  Future<InventoryItemModel> recordRestock({
    required String itemId,
    required double quantity,
    int? purchaseTotalCost,
    bool recordAsExpense = false,
    String? notes,
    String? staffUserId,
    String staffName = 'Owner',
  }) async {
    if (quantity <= 0) {
      throw const InventoryValidationException(
        'Jumlah stok masuk harus lebih besar dari 0.',
      );
    }
    if (purchaseTotalCost != null && purchaseTotalCost < 0) {
      throw const InventoryValidationException(
        'Total biaya pembelian tidak boleh negatif.',
      );
    }

    return _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.inventoryItems,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventoryValidationException('Data bahan tidak ditemukan.');
      }
      final current = InventoryItemModel.fromMap(rows.first);
      final now = DateTime.now().toUtc();

      final newStock =
          double.parse((current.currentStock + quantity).toStringAsFixed(3));
      final resolvedTotalCost =
          purchaseTotalCost ?? (quantity * current.unitCost).round();
      final updatedUnitCost = (purchaseTotalCost != null && purchaseTotalCost > 0)
          ? (purchaseTotalCost / quantity).round()
          : current.unitCost;

      final updated = current.copyWith(
        currentStock: newStock,
        unitCost: updatedUnitCost,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: current.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.inventoryItems,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );

      final cleanNotes = (notes ?? '').trim();
      final movement = InventoryMovementModel(
        id: _uuid.v4(),
        outletId: current.outletId,
        itemId: current.id,
        itemName: current.name,
        itemUnit: current.unit,
        movementType: InventoryMovementType.restock,
        quantityDelta: quantity,
        stockBefore: current.currentStock,
        stockAfter: newStock,
        totalCost: resolvedTotalCost,
        notes: cleanNotes.isEmpty ? 'Belanja stok masuk' : cleanNotes,
        recordedBy: staffUserId,
        recordedByName: staffName,
        createdAt: now,
      );
      await txn.insert(DatabaseTables.inventoryMovements, movement.toMap());

      if (recordAsExpense && resolvedTotalCost > 0) {
        final qtyFormatted = InventoryItemModel.formatQuantity(quantity);
        final expense = ExpenseModel(
          id: _uuid.v4(),
          outletId: current.outletId,
          title:
              'Belanja Stok ${current.name} ($qtyFormatted ${current.unit.shortUnit})',
          category: current.category.mappedExpenseCategory,
          amount: resolvedTotalCost,
          expenseDate: now,
          recordedBy: staffUserId,
          recordedByName: staffName,
          notes: cleanNotes.isEmpty
              ? 'Tercatat otomatis dari modul Stok Bahan'
              : cleanNotes,
          createdAt: now,
          updatedAt: now,
          syncStatus: SyncStatus.pending,
          syncVersion: 1,
        );
        await txn.insert(DatabaseTables.expenses, expense.toMap());
        await _dbHelper.enqueueSyncOperation(
          executor: txn,
          entityType: DatabaseTables.expenses,
          entityId: expense.id,
          action: 'upsert',
          payload: expense.toMap(),
        );
      }

      return updated;
    });
  }

  /// Mencatat Pemakaian Bahan Harian (menolak pemakaian jika melebihi sisa stok saat ini).
  Future<InventoryItemModel> recordUsage({
    required String itemId,
    required double quantity,
    String? notes,
    String? staffUserId,
    String staffName = 'Owner',
  }) async {
    if (quantity <= 0) {
      throw const InventoryValidationException(
        'Jumlah pemakaian bahan harus lebih dari 0.',
      );
    }

    return _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.inventoryItems,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventoryValidationException('Data bahan tidak ditemukan.');
      }
      final current = InventoryItemModel.fromMap(rows.first);

      if (quantity > current.currentStock + 0.0001) {
        throw InventoryValidationException(
          'Stok "${current.name}" tidak mencukupi (tersedia ${current.formattedCurrentStock} ${current.unit.shortUnit}).',
        );
      }

      final now = DateTime.now().toUtc();
      final rawAfter = current.currentStock - quantity;
      final newStock =
          rawAfter <= 0.0001 ? 0.0 : double.parse(rawAfter.toStringAsFixed(3));

      final updated = current.copyWith(
        currentStock: newStock,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: current.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.inventoryItems,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );

      final cleanNotes = (notes ?? '').trim();
      final movement = InventoryMovementModel(
        id: _uuid.v4(),
        outletId: current.outletId,
        itemId: current.id,
        itemName: current.name,
        itemUnit: current.unit,
        movementType: InventoryMovementType.usage,
        quantityDelta: -quantity,
        stockBefore: current.currentStock,
        stockAfter: newStock,
        totalCost: 0,
        notes: cleanNotes.isEmpty ? 'Pemakaian operasional cucian' : cleanNotes,
        recordedBy: staffUserId,
        recordedByName: staffName,
        createdAt: now,
      );
      await txn.insert(DatabaseTables.inventoryMovements, movement.toMap());

      return updated;
    });
  }

  /// Penyesuaian Stok Opname Fisik (mengoreksi stok sistem agar sesuai jumlah fisik di gudang).
  Future<InventoryItemModel> adjustStock({
    required String itemId,
    required double actualStock,
    String? notes,
    String? staffUserId,
    String staffName = 'Owner',
  }) async {
    if (actualStock < 0) {
      throw const InventoryValidationException(
        'Stok fisik aktual tidak boleh bernilai negatif.',
      );
    }

    return _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.inventoryItems,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const InventoryValidationException('Data bahan tidak ditemukan.');
      }
      final current = InventoryItemModel.fromMap(rows.first);
      final normalizedActual = double.parse(actualStock.toStringAsFixed(3));
      final delta =
          double.parse((normalizedActual - current.currentStock).toStringAsFixed(3));
      final now = DateTime.now().toUtc();

      final updated = current.copyWith(
        currentStock: normalizedActual,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: current.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.inventoryItems,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [itemId],
      );

      final cleanNotes = (notes ?? '').trim();
      final movement = InventoryMovementModel(
        id: _uuid.v4(),
        outletId: current.outletId,
        itemId: current.id,
        itemName: current.name,
        itemUnit: current.unit,
        movementType: InventoryMovementType.adjustment,
        quantityDelta: delta,
        stockBefore: current.currentStock,
        stockAfter: normalizedActual,
        totalCost: 0,
        notes: cleanNotes.isEmpty ? 'Penyesuaian stok opname fisik' : cleanNotes,
        recordedBy: staffUserId,
        recordedByName: staffName,
        createdAt: now,
      );
      await txn.insert(DatabaseTables.inventoryMovements, movement.toMap());

      return updated;
    });
  }

  /// Menghapus bahan secara soft-delete (`deleted_at`).
  Future<void> deleteItem(String itemId) async {
    await _dbHelper.runInTransaction((txn) async {
      final rows = await txn.query(
        DatabaseTables.inventoryItems,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final current = InventoryItemModel.fromMap(rows.first);
      final now = DateTime.now().toUtc();

      await txn.update(
        DatabaseTables.inventoryItems,
        {
          'deleted_at': now.toIso8601String(),
          'is_active': 0,
          'updated_at': now.toIso8601String(),
          'sync_status': SyncStatus.pending.dbValue,
          'sync_version': current.syncVersion + 1,
        },
        where: 'id = ?',
        whereArgs: [itemId],
      );
    });
  }
}
