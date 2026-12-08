import '../core/platform/platform_bridge.dart';
import 'order_model.dart';
import 'sync_models.dart';

/// Catatan audit keamanan & aktivitas penting Pemilik Utama (Owner Only).
class SecurityAuditLogModel {
  const SecurityAuditLogModel({
    required this.id,
    required this.eventType,
    required this.severity,
    required this.description,
    this.actorEmail,
    required this.createdAt,
  });

  final String id;
  final String eventType;
  final String severity; // 'INFO' | 'WARNING' | 'CRITICAL'
  final String description;
  final String? actorEmail;
  final DateTime createdAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'event_type': eventType,
      'severity': severity,
      'description': description,
      'actor_email': actorEmail,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory SecurityAuditLogModel.fromMap(Map<String, Object?> map) {
    return SecurityAuditLogModel(
      id: map['id'] as String,
      eventType: map['event_type'] as String,
      severity: (map['severity'] as String?) ?? 'INFO',
      description: map['description'] as String,
      actorEmail: map['actor_email'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

/// Statistik jumlah baris per tabel di dalam SQLite lokal.
class DatabaseTableStat {
  const DatabaseTableStat({
    required this.tableName,
    required this.rowCount,
  });

  final String tableName;
  final int rowCount;
}

/// Ringkasan lengkap Pusat Kendali Sistem Owner (Database, File, Konfigurasi, Audit, & Keamanan).
class OwnerSystemControlBundle {
  const OwnerSystemControlBundle({
    required this.schemaVersion,
    required this.totalTablesCount,
    required this.totalRowsAcrossTables,
    required this.foreignKeyIntegrityOk,
    required this.tableStats,
    required this.managedFiles,
    required this.configEntries,
    required this.securityAuditLogs,
    required this.recentOrderChanges,
    required this.recentSyncLogs,
    required this.failedLoginAttempts,
    required this.lockoutUntil,
    required this.sessionTimeoutMinutes,
    required this.hasRemoteToken,
    this.lastLoginAt,
    this.lastBackupAt,
    this.lastSyncedAt,
  });

  final int schemaVersion;
  final int totalTablesCount;
  final int totalRowsAcrossTables;
  final bool foreignKeyIntegrityOk;
  final List<DatabaseTableStat> tableStats;
  final List<PlatformSavedFile> managedFiles;
  final Map<String, String> configEntries;
  final List<SecurityAuditLogModel> securityAuditLogs;
  final List<OrderStatusHistoryModel> recentOrderChanges;
  final List<SyncLogModel> recentSyncLogs;
  final int failedLoginAttempts;
  final DateTime? lockoutUntil;
  final int sessionTimeoutMinutes;
  final bool hasRemoteToken;
  final DateTime? lastLoginAt;
  final DateTime? lastBackupAt;
  final DateTime? lastSyncedAt;
}
