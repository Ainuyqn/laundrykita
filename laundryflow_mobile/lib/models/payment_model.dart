import 'enums.dart';

class PaymentModel {
  const PaymentModel({
    required this.id,
    required this.outletId,
    required this.orderId,
    required this.amount,
    required this.paymentMethod,
    required this.paymentType,
    required this.paymentDate,
    this.receivedBy,
    required this.receivedByName,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
    this.deviceId,
  });

  final String id;
  final String outletId;
  final String orderId;
  final int amount;
  final PaymentMethod paymentMethod;
  final PaymentType paymentType;
  final DateTime paymentDate;
  final String? receivedBy;
  final String receivedByName;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;
  final String? deviceId;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'order_id': orderId,
      'amount': amount,
      'payment_method': paymentMethod.dbValue,
      'payment_type': paymentType.dbValue,
      'payment_date': paymentDate.toUtc().toIso8601String(),
      'received_by': receivedBy,
      'received_by_name': receivedByName,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
      'device_id': deviceId,
    };
  }

  factory PaymentModel.fromMap(Map<String, Object?> map) {
    return PaymentModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      orderId: map['order_id'] as String,
      amount: (map['amount'] as num).toInt(),
      paymentMethod: PaymentMethod.fromDb(map['payment_method'] as String?),
      paymentType: PaymentType.fromDb(map['payment_type'] as String?),
      paymentDate: DateTime.parse(map['payment_date'] as String),
      receivedBy: map['received_by'] as String?,
      receivedByName: map['received_by_name'] as String? ?? 'Kasir',
      notes: map['notes'] as String?,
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
