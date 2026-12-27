import 'enums.dart';

/// Model master data Stok Bahan Operasional Laundry (Sprint 2 — PB-06).
class InventoryItemModel {
  const InventoryItemModel({
    required this.id,
    required this.outletId,
    required this.name,
    required this.category,
    required this.unit,
    required this.currentStock,
    required this.minStock,
    this.unitCost = 0,
    this.notes,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
  });

  final String id;
  final String outletId;
  final String name;
  final InventoryCategory category;
  final InventoryUnit unit;
  final double currentStock;
  final double minStock;
  final int unitCost;
  final String? notes;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;

  bool get isOutOfStock => currentStock <= 0.0001;
  bool get isLowStock => currentStock <= minStock + 0.0001;
  int get estimatedStockValue => (currentStock * unitCost).round();

  String get formattedCurrentStock => formatQuantity(currentStock);
  String get formattedMinStock => formatQuantity(minStock);

  static String formatQuantity(double value) {
    if ((value - value.roundToDouble()).abs() < 0.001) {
      return '${value.round()}';
    }
    return value
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'name': name,
      'category': category.dbValue,
      'unit': unit.dbValue,
      'current_stock': currentStock,
      'min_stock': minStock,
      'unit_cost': unitCost,
      'notes': notes,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
    };
  }

  factory InventoryItemModel.fromMap(Map<String, Object?> map) {
    return InventoryItemModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      name: map['name'] as String,
      category: InventoryCategory.fromDb(map['category'] as String?),
      unit: InventoryUnit.fromDb(map['unit'] as String?),
      currentStock: (map['current_stock'] as num?)?.toDouble() ?? 0,
      minStock: (map['min_stock'] as num?)?.toDouble() ?? 0,
      unitCost: (map['unit_cost'] as num?)?.toInt() ?? 0,
      notes: map['notes'] as String?,
      isActive: (map['is_active'] as num? ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: (map['sync_version'] as num?)?.toInt() ?? 1,
    );
  }

  InventoryItemModel copyWith({
    String? name,
    InventoryCategory? category,
    InventoryUnit? unit,
    double? currentStock,
    double? minStock,
    int? unitCost,
    String? notes,
    bool? isActive,
    DateTime? updatedAt,
    DateTime? deletedAt,
    SyncStatus? syncStatus,
    int? syncVersion,
  }) {
    return InventoryItemModel(
      id: id,
      outletId: outletId,
      name: name ?? this.name,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      currentStock: currentStock ?? this.currentStock,
      minStock: minStock ?? this.minStock,
      unitCost: unitCost ?? this.unitCost,
      notes: notes ?? this.notes,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      syncVersion: syncVersion ?? this.syncVersion,
    );
  }
}

/// Model riwayat mutasi stok bahan (Stok Masuk, Pemakaian, & Penyesuaian Opname).
class InventoryMovementModel {
  const InventoryMovementModel({
    required this.id,
    required this.outletId,
    required this.itemId,
    this.itemName,
    this.itemUnit,
    required this.movementType,
    required this.quantityDelta,
    required this.stockBefore,
    required this.stockAfter,
    this.totalCost = 0,
    this.notes,
    this.recordedBy,
    required this.recordedByName,
    required this.createdAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
  });

  final String id;
  final String outletId;
  final String itemId;
  final String? itemName;
  final InventoryUnit? itemUnit;
  final InventoryMovementType movementType;
  final double quantityDelta;
  final double stockBefore;
  final double stockAfter;
  final int totalCost;
  final String? notes;
  final String? recordedBy;
  final String recordedByName;
  final DateTime createdAt;
  final SyncStatus syncStatus;
  final int syncVersion;

  String get formattedDelta {
    final absStr = InventoryItemModel.formatQuantity(quantityDelta.abs());
    if (quantityDelta > 0) return '+$absStr';
    if (quantityDelta < 0) return '-$absStr';
    return '0';
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'item_id': itemId,
      'movement_type': movementType.dbValue,
      'quantity_delta': quantityDelta,
      'stock_before': stockBefore,
      'stock_after': stockAfter,
      'total_cost': totalCost,
      'notes': notes,
      'recorded_by': recordedBy,
      'recorded_by_name': recordedByName,
      'created_at': createdAt.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
    };
  }

  factory InventoryMovementModel.fromMap(Map<String, Object?> map) {
    return InventoryMovementModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      itemId: map['item_id'] as String,
      itemName: map['item_name'] as String?,
      itemUnit: map['item_unit'] != null
          ? InventoryUnit.fromDb(map['item_unit'] as String?)
          : null,
      movementType:
          InventoryMovementType.fromDb(map['movement_type'] as String?),
      quantityDelta: (map['quantity_delta'] as num?)?.toDouble() ?? 0,
      stockBefore: (map['stock_before'] as num?)?.toDouble() ?? 0,
      stockAfter: (map['stock_after'] as num?)?.toDouble() ?? 0,
      totalCost: (map['total_cost'] as num?)?.toInt() ?? 0,
      notes: map['notes'] as String?,
      recordedBy: map['recorded_by'] as String?,
      recordedByName: (map['recorded_by_name'] as String?) ?? 'Owner',
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: (map['sync_version'] as num?)?.toInt() ?? 1,
    );
  }
}

/// Ringkasan metrik kondisi stok bahan laundry untuk kartu pemantauan cepat.
class InventorySummaryMetrics {
  const InventorySummaryMetrics({
    required this.totalActiveItems,
    required this.lowStockCount,
    required this.outOfStockCount,
    required this.totalEstimatedValue,
    required this.totalMovementsCount,
  });

  final int totalActiveItems;
  final int lowStockCount;
  final int outOfStockCount;
  final int totalEstimatedValue;
  final int totalMovementsCount;
}
