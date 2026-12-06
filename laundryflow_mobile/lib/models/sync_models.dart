import 'enums.dart';

class SyncQueueItemModel {
  const SyncQueueItemModel({
    required this.id,
    required this.idempotencyKey,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.payloadJson,
    this.status = SyncStatus.pending,
    this.retryCount = 0,
    this.nextRetryAt,
    this.lastError,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String idempotencyKey;
  final String entityType;
  final String entityId;
  final String action; // 'upsert' | 'delete'
  final String payloadJson;
  final SyncStatus status;
  final int retryCount;
  final DateTime? nextRetryAt;
  final String? lastError;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'idempotency_key': idempotencyKey,
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'payload_json': payloadJson,
      'status': status.dbValue,
      'retry_count': retryCount,
      'next_retry_at': nextRetryAt?.toUtc().toIso8601String(),
      'last_error': lastError,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory SyncQueueItemModel.fromMap(Map<String, Object?> map) {
    return SyncQueueItemModel(
      id: map['id'] as String,
      idempotencyKey: map['idempotency_key'] as String,
      entityType: map['entity_type'] as String,
      entityId: map['entity_id'] as String,
      action: map['action'] as String,
      payloadJson: map['payload_json'] as String,
      status: SyncStatus.fromDb(map['status'] as String?),
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      nextRetryAt: map['next_retry_at'] != null
          ? DateTime.parse(map['next_retry_at'] as String)
          : null,
      lastError: map['last_error'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class SyncLogModel {
  const SyncLogModel({
    required this.id,
    this.outletId,
    required this.deviceId,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.idempotencyKey,
    required this.status,
    this.retryCount = 0,
    this.errorMessage,
    this.payloadSnapshot,
    this.syncedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? outletId;
  final String deviceId;
  final String entityType;
  final String entityId;
  final String action;
  final String idempotencyKey;
  final String status;
  final int retryCount;
  final String? errorMessage;
  final String? payloadSnapshot;
  final DateTime? syncedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'device_id': deviceId,
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'idempotency_key': idempotencyKey,
      'status': status,
      'retry_count': retryCount,
      'error_message': errorMessage,
      'payload_snapshot': payloadSnapshot,
      'synced_at': syncedAt?.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory SyncLogModel.fromMap(Map<String, Object?> map) {
    return SyncLogModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String?,
      deviceId: map['device_id'] as String,
      entityType: map['entity_type'] as String,
      entityId: map['entity_id'] as String,
      action: map['action'] as String,
      idempotencyKey: map['idempotency_key'] as String,
      status: map['status'] as String,
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      errorMessage: map['error_message'] as String?,
      payloadSnapshot: map['payload_snapshot'] as String?,
      syncedAt: map['synced_at'] != null
          ? DateTime.parse(map['synced_at'] as String)
          : null,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}
