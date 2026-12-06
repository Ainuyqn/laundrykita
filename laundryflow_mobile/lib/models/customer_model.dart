import 'enums.dart';

class CustomerModel {
  const CustomerModel({
    required this.id,
    required this.outletId,
    required this.name,
    required this.phone,
    this.address,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
    this.deviceId,
    this.totalOrdersCount = 0,
    this.totalTransactionsAmount = 0,
  });

  final String id;
  final String outletId;
  final String name;
  final String phone;
  final String? address;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;
  final String? deviceId;

  // Field agregat opsional dari JOIN query laporan/daftar pelanggan
  final int totalOrdersCount;
  final int totalTransactionsAmount;

  CustomerModel copyWith({
    String? id,
    String? outletId,
    String? name,
    String? phone,
    String? address,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    SyncStatus? syncStatus,
    int? syncVersion,
    String? deviceId,
    int? totalOrdersCount,
    int? totalTransactionsAmount,
  }) {
    return CustomerModel(
      id: id ?? this.id,
      outletId: outletId ?? this.outletId,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      syncStatus: syncStatus ?? this.syncStatus,
      syncVersion: syncVersion ?? this.syncVersion,
      deviceId: deviceId ?? this.deviceId,
      totalOrdersCount: totalOrdersCount ?? this.totalOrdersCount,
      totalTransactionsAmount:
          totalTransactionsAmount ?? this.totalTransactionsAmount,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'name': name,
      'phone': phone,
      'address': address,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
      'device_id': deviceId,
    };
  }

  factory CustomerModel.fromMap(Map<String, Object?> map) {
    return CustomerModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      name: map['name'] as String,
      phone: map['phone'] as String? ?? '',
      address: map['address'] as String?,
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: map['sync_version'] as int? ?? 1,
      deviceId: map['device_id'] as String?,
      totalOrdersCount: (map['total_orders_count'] as num?)?.toInt() ?? 0,
      totalTransactionsAmount:
          (map['total_transactions_amount'] as num?)?.toInt() ?? 0,
    );
  }
}
