import 'enums.dart';
import 'payment_model.dart';

class OrderModel {
  const OrderModel({
    required this.id,
    required this.outletId,
    required this.orderNumber,
    required this.customerId,
    required this.customerNameSnapshot,
    required this.customerPhoneSnapshot,
    this.createdBy,
    required this.createdByName,
    required this.transactionDate,
    required this.estimatedCompletionAt,
    this.pickedUpAt,
    this.laundryStatus = LaundryStatus.received,
    required this.subtotalAmount,
    this.additionalFee = 0,
    this.additionalFeeNote,
    this.discountAmount = 0,
    required this.totalAmount,
    this.paidAmount = 0,
    required this.remainingAmount,
    required this.paymentStatus,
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
  final String orderNumber;
  final String customerId;
  final String customerNameSnapshot;
  final String customerPhoneSnapshot;
  final String? createdBy;
  final String createdByName;
  final DateTime transactionDate;
  final DateTime estimatedCompletionAt;
  final DateTime? pickedUpAt;
  final LaundryStatus laundryStatus;
  final int subtotalAmount;
  final int additionalFee;
  final String? additionalFeeNote;
  final int discountAmount;
  final int totalAmount;
  final int paidAmount;
  final int remainingAmount;
  final PaymentStatus paymentStatus;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;
  final String? deviceId;

  OrderModel copyWith({
    String? id,
    String? outletId,
    String? orderNumber,
    String? customerId,
    String? customerNameSnapshot,
    String? customerPhoneSnapshot,
    String? createdBy,
    String? createdByName,
    DateTime? transactionDate,
    DateTime? estimatedCompletionAt,
    DateTime? pickedUpAt,
    LaundryStatus? laundryStatus,
    int? subtotalAmount,
    int? additionalFee,
    String? additionalFeeNote,
    int? discountAmount,
    int? totalAmount,
    int? paidAmount,
    int? remainingAmount,
    PaymentStatus? paymentStatus,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    SyncStatus? syncStatus,
    int? syncVersion,
    String? deviceId,
  }) {
    return OrderModel(
      id: id ?? this.id,
      outletId: outletId ?? this.outletId,
      orderNumber: orderNumber ?? this.orderNumber,
      customerId: customerId ?? this.customerId,
      customerNameSnapshot: customerNameSnapshot ?? this.customerNameSnapshot,
      customerPhoneSnapshot:
          customerPhoneSnapshot ?? this.customerPhoneSnapshot,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      transactionDate: transactionDate ?? this.transactionDate,
      estimatedCompletionAt:
          estimatedCompletionAt ?? this.estimatedCompletionAt,
      pickedUpAt: pickedUpAt ?? this.pickedUpAt,
      laundryStatus: laundryStatus ?? this.laundryStatus,
      subtotalAmount: subtotalAmount ?? this.subtotalAmount,
      additionalFee: additionalFee ?? this.additionalFee,
      additionalFeeNote: additionalFeeNote ?? this.additionalFeeNote,
      discountAmount: discountAmount ?? this.discountAmount,
      totalAmount: totalAmount ?? this.totalAmount,
      paidAmount: paidAmount ?? this.paidAmount,
      remainingAmount: remainingAmount ?? this.remainingAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      notes: notes ?? this.notes,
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
      'order_number': orderNumber,
      'customer_id': customerId,
      'customer_name_snapshot': customerNameSnapshot,
      'customer_phone_snapshot': customerPhoneSnapshot,
      'created_by': createdBy,
      'created_by_name': createdByName,
      'transaction_date': transactionDate.toUtc().toIso8601String(),
      'estimated_completion_at':
          estimatedCompletionAt.toUtc().toIso8601String(),
      'picked_up_at': pickedUpAt?.toUtc().toIso8601String(),
      'laundry_status': laundryStatus.dbValue,
      'subtotal_amount': subtotalAmount,
      'additional_fee': additionalFee,
      'additional_fee_note': additionalFeeNote,
      'discount_amount': discountAmount,
      'total_amount': totalAmount,
      'paid_amount': paidAmount,
      'remaining_amount': remainingAmount,
      'payment_status': paymentStatus.dbValue,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
      'device_id': deviceId,
    };
  }

  factory OrderModel.fromMap(Map<String, Object?> map) {
    return OrderModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      orderNumber: map['order_number'] as String,
      customerId: map['customer_id'] as String,
      customerNameSnapshot: map['customer_name_snapshot'] as String,
      customerPhoneSnapshot: map['customer_phone_snapshot'] as String? ?? '',
      createdBy: map['created_by'] as String?,
      createdByName: map['created_by_name'] as String? ?? 'Petugas',
      transactionDate: DateTime.parse(map['transaction_date'] as String),
      estimatedCompletionAt:
          DateTime.parse(map['estimated_completion_at'] as String),
      pickedUpAt: map['picked_up_at'] != null
          ? DateTime.parse(map['picked_up_at'] as String)
          : null,
      laundryStatus: LaundryStatus.fromDb(map['laundry_status'] as String?),
      subtotalAmount: (map['subtotal_amount'] as num).toInt(),
      additionalFee: (map['additional_fee'] as num?)?.toInt() ?? 0,
      additionalFeeNote: map['additional_fee_note'] as String?,
      discountAmount: (map['discount_amount'] as num?)?.toInt() ?? 0,
      totalAmount: (map['total_amount'] as num).toInt(),
      paidAmount: (map['paid_amount'] as num?)?.toInt() ?? 0,
      remainingAmount: (map['remaining_amount'] as num?)?.toInt() ?? 0,
      paymentStatus: PaymentStatus.fromDb(map['payment_status'] as String?),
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

class OrderItemModel {
  const OrderItemModel({
    required this.id,
    required this.orderId,
    required this.serviceId,
    required this.serviceNameSnapshot,
    required this.unitType,
    this.weightKg = 0.0,
    this.quantity = 0,
    required this.unitPrice,
    required this.subtotal,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
  });

  final String id;
  final String orderId;
  final String serviceId;
  final String serviceNameSnapshot;
  final ServiceUnitType unitType;
  final double weightKg;
  final int quantity;
  final int unitPrice;
  final int subtotal;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'order_id': orderId,
      'service_id': serviceId,
      'service_name_snapshot': serviceNameSnapshot,
      'unit_type': unitType.dbValue,
      'weight_kg': weightKg,
      'quantity': quantity,
      'unit_price': unitPrice,
      'subtotal': subtotal,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
    };
  }

  factory OrderItemModel.fromMap(Map<String, Object?> map) {
    return OrderItemModel(
      id: map['id'] as String,
      orderId: map['order_id'] as String,
      serviceId: map['service_id'] as String,
      serviceNameSnapshot: map['service_name_snapshot'] as String,
      unitType: ServiceUnitType.fromDb(map['unit_type'] as String?),
      weightKg: (map['weight_kg'] as num?)?.toDouble() ?? 0.0,
      quantity: (map['quantity'] as num?)?.toInt() ?? 0,
      unitPrice: (map['unit_price'] as num).toInt(),
      subtotal: (map['subtotal'] as num).toInt(),
      notes: map['notes'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: map['sync_version'] as int? ?? 1,
    );
  }
}

class OrderStatusHistoryModel {
  const OrderStatusHistoryModel({
    required this.id,
    required this.orderId,
    this.previousStatus,
    required this.newStatus,
    this.changedBy,
    required this.changedByName,
    this.notes,
    required this.changedAt,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.deviceId,
  });

  final String id;
  final String orderId;
  final LaundryStatus? previousStatus;
  final LaundryStatus newStatus;
  final String? changedBy;
  final String changedByName;
  final String? notes;
  final DateTime changedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;
  final String? deviceId;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'order_id': orderId,
      'previous_status': previousStatus?.dbValue,
      'new_status': newStatus.dbValue,
      'changed_by': changedBy,
      'changed_by_name': changedByName,
      'notes': notes,
      'changed_at': changedAt.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'device_id': deviceId,
    };
  }

  factory OrderStatusHistoryModel.fromMap(Map<String, Object?> map) {
    return OrderStatusHistoryModel(
      id: map['id'] as String,
      orderId: map['order_id'] as String,
      previousStatus: map['previous_status'] != null
          ? LaundryStatus.fromDb(map['previous_status'] as String)
          : null,
      newStatus: LaundryStatus.fromDb(map['new_status'] as String?),
      changedBy: map['changed_by'] as String?,
      changedByName: map['changed_by_name'] as String? ?? 'Petugas',
      notes: map['notes'] as String?,
      changedAt: DateTime.parse(map['changed_at'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      deviceId: map['device_id'] as String?,
    );
  }
}

/// Paket komposit detail pesanan lengkap beserta item, histori status, dan pembayarannya.
class OrderDetailBundle {
  const OrderDetailBundle({
    required this.order,
    required this.items,
    required this.statusHistories,
    required this.payments,
  });

  final OrderModel order;
  final List<OrderItemModel> items;
  final List<OrderStatusHistoryModel> statusHistories;
  final List<PaymentModel> payments;
}
