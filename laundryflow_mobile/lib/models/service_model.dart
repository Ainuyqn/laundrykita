import 'enums.dart';

class ServiceModel {
  const ServiceModel({
    required this.id,
    required this.outletId,
    required this.name,
    required this.category,
    required this.unitType,
    required this.price,
    required this.estimatedHours,
    this.description,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
    this.deviceId,
  });

  final String id;
  final String outletId;
  final String name;
  final ServiceCategory category;
  final ServiceUnitType unitType;
  final int price;
  final int estimatedHours;
  final String? description;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;
  final String? deviceId;

  ServiceModel copyWith({
    String? id,
    String? outletId,
    String? name,
    ServiceCategory? category,
    ServiceUnitType? unitType,
    int? price,
    int? estimatedHours,
    String? description,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    SyncStatus? syncStatus,
    int? syncVersion,
    String? deviceId,
  }) {
    return ServiceModel(
      id: id ?? this.id,
      outletId: outletId ?? this.outletId,
      name: name ?? this.name,
      category: category ?? this.category,
      unitType: unitType ?? this.unitType,
      price: price ?? this.price,
      estimatedHours: estimatedHours ?? this.estimatedHours,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      syncVersion: syncVersion ?? this.syncVersion,
      deviceId: deviceId ?? this.deviceId,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'name': name,
      'category': category.dbValue,
      'unit_type': unitType.dbValue,
      'price': price,
      'estimated_hours': estimatedHours,
      'description': description,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
      'device_id': deviceId,
    };
  }

  factory ServiceModel.fromMap(Map<String, Object?> map) {
    return ServiceModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      name: map['name'] as String,
      category: ServiceCategory.fromDb(map['category'] as String?),
      unitType: ServiceUnitType.fromDb(map['unit_type'] as String?),
      price: (map['price'] as num).toInt(),
      estimatedHours: (map['estimated_hours'] as num?)?.toInt() ?? 48,
      description: map['description'] as String?,
      isActive: (map['is_active'] as int? ?? 1) == 1,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: map['sync_version'] as int? ?? 1,
      deviceId: map['device_id'] as String?,
    );
  }
}
