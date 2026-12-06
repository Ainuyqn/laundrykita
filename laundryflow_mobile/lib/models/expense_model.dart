import 'enums.dart';

class ExpenseModel {
  const ExpenseModel({
    required this.id,
    required this.outletId,
    required this.title,
    required this.category,
    required this.amount,
    required this.expenseDate,
    this.recordedBy,
    required this.recordedByName,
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
  final String title;
  final ExpenseCategory category;
  final int amount;
  final DateTime expenseDate;
  final String? recordedBy;
  final String recordedByName;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final SyncStatus syncStatus;
  final int syncVersion;
  final String? deviceId;

  ExpenseModel copyWith({
    String? id,
    String? outletId,
    String? title,
    ExpenseCategory? category,
    int? amount,
    DateTime? expenseDate,
    String? recordedBy,
    String? recordedByName,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    SyncStatus? syncStatus,
    int? syncVersion,
    String? deviceId,
  }) {
    return ExpenseModel(
      id: id ?? this.id,
      outletId: outletId ?? this.outletId,
      title: title ?? this.title,
      category: category ?? this.category,
      amount: amount ?? this.amount,
      expenseDate: expenseDate ?? this.expenseDate,
      recordedBy: recordedBy ?? this.recordedBy,
      recordedByName: recordedByName ?? this.recordedByName,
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
      'title': title,
      'category': category.dbValue,
      'amount': amount,
      'expense_date': expenseDate.toUtc().toIso8601String(),
      'recorded_by': recordedBy,
      'recorded_by_name': recordedByName,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'deleted_at': deletedAt?.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
      'device_id': deviceId,
    };
  }

  factory ExpenseModel.fromMap(Map<String, Object?> map) {
    return ExpenseModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String,
      title: map['title'] as String,
      category: ExpenseCategory.fromDb(map['category'] as String?),
      amount: (map['amount'] as num).toInt(),
      expenseDate: DateTime.parse(map['expense_date'] as String),
      recordedBy: map['recorded_by'] as String?,
      recordedByName: map['recorded_by_name'] as String? ?? 'Petugas',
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
