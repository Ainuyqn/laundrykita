import 'enums.dart';

class SettingModel {
  const SettingModel({
    required this.id,
    this.outletId,
    required this.settingKey,
    required this.settingValue,
    required this.createdAt,
    required this.updatedAt,
    this.syncStatus = SyncStatus.pending,
    this.syncVersion = 1,
  });

  final String id;
  final String? outletId;
  final String settingKey;
  final String settingValue;
  final DateTime createdAt;
  final DateTime updatedAt;
  final SyncStatus syncStatus;
  final int syncVersion;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'outlet_id': outletId,
      'setting_key': settingKey,
      'setting_value': settingValue,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'sync_status': syncStatus.dbValue,
      'sync_version': syncVersion,
    };
  }

  factory SettingModel.fromMap(Map<String, Object?> map) {
    return SettingModel(
      id: map['id'] as String,
      outletId: map['outlet_id'] as String?,
      settingKey: map['setting_key'] as String,
      settingValue: map['setting_value'] as String? ?? '',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      syncStatus: SyncStatus.fromDb(map['sync_status'] as String?),
      syncVersion: map['sync_version'] as int? ?? 1,
    );
  }
}
