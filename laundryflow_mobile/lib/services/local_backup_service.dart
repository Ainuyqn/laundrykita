import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/platform_bridge.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/enums.dart';

/// Exception validasi integritas berkas Backup LaundryKita.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Informasi berkas cadangan lokal yang tersimpan di perangkat / browser.
class SavedBackupFileEntry {
  const SavedBackupFileEntry({
    required this.file,
    required this.fileName,
    required this.modifiedAt,
    required this.sizeBytes,
  });

  final PlatformSavedFile file;
  final String fileName;
  final DateTime modifiedAt;
  final int sizeBytes;
}

/// Ringkasan status backup lokal pada halaman Pengaturan.
class LocalBackupStatusOverview {
  const LocalBackupStatusOverview({
    required this.lastBackupAt,
    required this.lastRestoredAt,
    required this.savedFiles,
  });

  final DateTime? lastBackupAt;
  final DateTime? lastRestoredAt;
  final List<SavedBackupFileEntry> savedFiles;
}

/// Hasil pembuatan berkas backup lokal.
class CreatedBackupResult {
  const CreatedBackupResult({
    required this.file,
    required this.outletName,
    required this.createdAt,
    required this.totalRecords,
    required this.checksumSha256,
  });

  final PlatformSavedFile file;
  final String outletName;
  final DateTime createdAt;
  final int totalRecords;
  final String checksumSha256;
}

/// Pratinjau berkas backup yang telah lulus verifikasi struktur & checksum SHA-256.
class ValidatedBackupPreview {
  const ValidatedBackupPreview({
    required this.outletName,
    required this.createdAt,
    required this.schemaVersion,
    required this.checksumSha256,
    required this.totalRecords,
    required this.customersCount,
    required this.ordersCount,
    required this.paymentsCount,
    required this.tables,
  });

  final String outletName;
  final DateTime createdAt;
  final int schemaVersion;
  final String checksumSha256;
  final int totalRecords;
  final int customersCount;
  final int ordersCount;
  final int paymentsCount;
  final Map<String, List<Map<String, Object?>>> tables;
}

/// Layanan Backup & Restore Lokal 100% Offline dengan Verifikasi Integritas SHA-256
/// dan Pemulihan Transaksional Atomik Anti-Kehilangan Data.
class LocalBackupService {
  LocalBackupService(
    this._dbHelper, {
    this._customBaseDirectory,
  });

  final DatabaseHelper _dbHelper;
  final Object? _customBaseDirectory;

  static const String backupFormatId = 'laundryflow_backup_v1';
  static const Uuid _uuid = Uuid();
  static final DateFormat _stampFormat = DateFormat('yyyyMMdd_HHmmss');

  /// Urutan 16 tabel SQLite dari induk ke anak (aman untuk INSERT berurutan & DELETE terbalik).
  static const List<String> orderedTables = [
    DatabaseTables.outlets,
    DatabaseTables.users,
    DatabaseTables.customers,
    DatabaseTables.services,
    DatabaseTables.orders,
    DatabaseTables.orderItems,
    DatabaseTables.orderStatusHistories,
    DatabaseTables.payments,
    DatabaseTables.expenses,
    DatabaseTables.inventoryItems,
    DatabaseTables.inventoryMovements,
    DatabaseTables.settings,
    DatabaseTables.syncLogs,
    DatabaseTables.syncQueue,
    DatabaseTables.orderSequences,
    DatabaseTables.securityAuditLogs,
  ];

  /// Mengambil ringkasan waktu backup/restore terakhir beserta daftar berkas cadangan lokal.
  Future<LocalBackupStatusOverview> getStatusOverview() async {
    final db = await _dbHelper.database;
    final lastBackupStr = await _readSetting(db, 'last_backup_at');
    final lastRestoredStr = await _readSetting(db, 'last_restored_at');

    final files = <SavedBackupFileEntry>[];
    try {
      final platformFiles = await PlatformBridge.listSavedBackupFiles(
        customDirectory: _customBaseDirectory,
      );
      for (final pf in platformFiles) {
        files.add(
          SavedBackupFileEntry(
            file: pf,
            fileName: pf.fileName,
            modifiedAt: pf.modifiedAt,
            sizeBytes: pf.sizeBytes,
          ),
        );
      }
    } catch (_) {
      // Pada lingkungan headless tanpa path_provider, daftar berkas dikosongkan dengan aman.
    }

    return LocalBackupStatusOverview(
      lastBackupAt: lastBackupStr != null ? DateTime.tryParse(lastBackupStr) : null,
      lastRestoredAt:
          lastRestoredStr != null ? DateTime.tryParse(lastRestoredStr) : null,
      savedFiles: files,
    );
  }

  /// Mengekspor seluruh isi 13 tabel SQLite ke JSON terstruktur lengkap dengan checksum SHA-256.
  Future<(String jsonContent, CreatedBackupMeta meta)> exportDatabaseToJson({
    DateTime? createdAt,
  }) async {
    final db = await _dbHelper.database;
    final nowUtc = (createdAt ?? DateTime.now()).toUtc();

    final tablesData = <String, List<Map<String, Object?>>>{};
    final recordCounts = <String, int>{};
    int totalRecords = 0;

    for (final table in orderedTables) {
      final rows = await db.query(table);
      final normalizedRows = rows
          .map((r) => Map<String, Object?>.from(r))
          .toList(growable: false);
      tablesData[table] = normalizedRows;
      recordCounts[table] = normalizedRows.length;
      totalRecords += normalizedRows.length;
    }

    String outletName = 'LaundryKita Utama';
    final outletsList = tablesData[DatabaseTables.outlets] ?? const [];
    if (outletsList.isNotEmpty && outletsList.first['name'] is String) {
      outletName = outletsList.first['name'] as String;
    }

    final checksum = computeTablesSha256(tablesData);

    final envelope = <String, Object?>{
      'format': backupFormatId,
      'app_name': AppConstants.appName,
      'app_version': AppConstants.appVersion,
      'schema_version': AppConstants.databaseVersion,
      'created_at': nowUtc.toIso8601String(),
      'outlet_name': outletName,
      'record_counts': recordCounts,
      'checksum_sha256': checksum,
      'tables': tablesData,
    };

    const encoder = JsonEncoder.withIndent('  ');
    return (
      encoder.convert(envelope),
      CreatedBackupMeta(
        outletName: outletName,
        createdAt: nowUtc,
        totalRecords: totalRecords,
        checksumSha256: checksum,
      ),
    );
  }

  /// Membuat berkas backup `.json` di penyimpanan lokal perangkat & mencatat `last_backup_at`.
  Future<CreatedBackupResult> createBackupFile({DateTime? createdAt}) async {
    final nowUtc = (createdAt ?? DateTime.now()).toUtc();

    // Catat waktu backup terlebih dahulu agar ikut terekam rapi
    await _dbHelper.runInTransaction((txn) async {
      final outletId = await _resolvePrimaryOutletId(txn);
      await _upsertSetting(
        txn,
        outletId: outletId,
        key: 'last_backup_at',
        value: nowUtc.toIso8601String(),
        nowUtc: nowUtc,
      );
    });

    final (jsonContent, meta) = await exportDatabaseToJson(createdAt: nowUtc);
    final stamp = _stampFormat.format(nowUtc.toLocal());
    final fileName = 'LaundryKita_Backup_$stamp.json';
    final file = await PlatformBridge.saveBytesFile(
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(jsonContent)),
      mimeType: 'application/json',
      subfolder: 'backups',
      customDirectory: _customBaseDirectory,
    );

    return CreatedBackupResult(
      file: file,
      outletName: meta.outletName,
      createdAt: meta.createdAt,
      totalRecords: meta.totalRecords,
      checksumSha256: meta.checksumSha256,
    );
  }

  /// Membagikan berkas backup `.json` ke luar perangkat (Drive, WhatsApp, Email, atau unduh di Web).
  Future<void> shareBackupFile(PlatformSavedFile file) async {
    await PlatformBridge.shareSavedFile(
      file: file,
      mimeType: 'application/json',
      text: 'Cadangan Database Lokal LaundryKita (${file.fileName})',
    );
  }

  /// Membuka pemilih berkas sistem (`FilePicker.pickFile`) dan langsung memvalidasi isinya.
  Future<(String rawJson, String fileName, ValidatedBackupPreview preview)?>
      pickAndValidateExternalBackup() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Pilih Berkas Backup LaundryKita (.json)',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return null;

    final rawBytes = await picked.readAsBytes();
    final rawJson = utf8.decode(rawBytes);

    final preview = validateBackupJson(rawJson);
    return (rawJson, picked.name, preview);
  }

  /// Memvalidasi struktur amplop JSON, versi skema, kelengkapan tabel, dan kecocokan SHA-256
  /// SEBELUM melakukan perubahan apa pun pada database SQLite!
  ValidatedBackupPreview validateBackupJson(String rawJson) {
    if (rawJson.trim().isEmpty) {
      throw const BackupValidationException('Berkas backup kosong.');
    }

    Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const BackupValidationException(
        'Format berkas bukan JSON yang valid atau berkas rusak.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const BackupValidationException(
        'Struktur akar berkas backup tidak dikenali.',
      );
    }

    final format = decoded['format'] as String?;
    if (format != backupFormatId) {
      throw const BackupValidationException(
        'Berkas ini bukan berkas cadangan resmi LaundryKita.',
      );
    }

    final schemaVersion = (decoded['schema_version'] as num?)?.toInt() ?? 0;
    if (schemaVersion <= 0 || schemaVersion > AppConstants.databaseVersion) {
      throw BackupValidationException(
        'Versi skema backup ($schemaVersion) tidak kompatibel dengan aplikasi ini (v${AppConstants.databaseVersion}).',
      );
    }

    final expectedChecksum = (decoded['checksum_sha256'] as String? ?? '').trim();
    if (expectedChecksum.length != 64) {
      throw const BackupValidationException(
        'Checksum integritas SHA-256 tidak ditemukan pada berkas backup.',
      );
    }

    final rawTables = decoded['tables'];
    if (rawTables is! Map<String, dynamic>) {
      throw const BackupValidationException(
        'Data tabel tidak ditemukan di dalam berkas backup.',
      );
    }

    final parsedTables = <String, List<Map<String, Object?>>>{};
    int totalRecords = 0;

    for (final table in orderedTables) {
      final tableEntry = rawTables[table];
      if (tableEntry == null) {
        parsedTables[table] = const [];
        continue;
      }
      if (tableEntry is! List) {
        throw BackupValidationException(
          'Struktur tabel "$table" di dalam berkas backup rusak.',
        );
      }
      final rows = <Map<String, Object?>>[];
      for (final row in tableEntry) {
        if (row is! Map) {
          throw BackupValidationException(
            'Baris data pada tabel "$table" tidak valid.',
          );
        }
        rows.add(
          row.map((key, value) => MapEntry('$key', value as Object?)),
        );
      }
      parsedTables[table] = rows;
      totalRecords += rows.length;
    }

    if ((parsedTables[DatabaseTables.outlets] ?? const []).isEmpty ||
        (parsedTables[DatabaseTables.users] ?? const []).isEmpty) {
      throw const BackupValidationException(
        'Berkas backup ditolak karena tidak memiliki data Outlet atau Pengguna yang valid.',
      );
    }

    // Verifikasi Kriptografis SHA-256 atas kanonikalisasi seluruh isi tabel
    final actualChecksum = computeTablesSha256(parsedTables);
    if (actualChecksum.toLowerCase() != expectedChecksum.toLowerCase()) {
      throw const BackupValidationException(
        'Verifikasi keamanan gagal: Checksum SHA-256 tidak cocok! Berkas backup telah dimodifikasi atau korup.',
      );
    }

    final createdAtStr = decoded['created_at'] as String?;
    final createdAt = (createdAtStr != null
            ? DateTime.tryParse(createdAtStr)
            : null) ??
        DateTime.now().toUtc();
    final outletName =
        (decoded['outlet_name'] as String?) ?? 'LaundryKita Utama';

    return ValidatedBackupPreview(
      outletName: outletName,
      createdAt: createdAt,
      schemaVersion: schemaVersion,
      checksumSha256: actualChecksum,
      totalRecords: totalRecords,
      customersCount: parsedTables[DatabaseTables.customers]?.length ?? 0,
      ordersCount: parsedTables[DatabaseTables.orders]?.length ?? 0,
      paymentsCount: parsedTables[DatabaseTables.payments]?.length ?? 0,
      tables: parsedTables,
    );
  }

  /// Memulihkan database dari JSON backup di dalam SATU TRANSAKSI SQLITE ATOMIK.
  /// Jika terjadi satu saja pelanggaran constraint/FK di tengah jalan, seluruh transaksi
  /// otomatis di-rollback oleh SQLite sehingga data lama 100% utuh!
  Future<ValidatedBackupPreview> restoreFromJsonString(
    String rawJson, {
    DateTime? restoredAt,
  }) async {
    final preview = validateBackupJson(rawJson);
    final nowUtc = (restoredAt ?? DateTime.now()).toUtc();

    await _dbHelper.runInTransaction((txn) async {
      // 1. Bersihkan tabel dari anak ke induk agar tidak melanggar ON DELETE RESTRICT
      for (final table in orderedTables.reversed) {
        await txn.delete(table);
      }

      // 2. Masukkan kembali seluruh baris dari induk ke anak
      for (final table in orderedTables) {
        final rows = preview.tables[table] ?? const [];
        for (final row in rows) {
          await txn.insert(table, row);
        }
      }

      // 3. Catat penanda waktu pemulihan terakhir
      final outletId = await _resolvePrimaryOutletId(txn);
      await _upsertSetting(
        txn,
        outletId: outletId,
        key: 'last_restored_at',
        value: nowUtc.toIso8601String(),
        nowUtc: nowUtc,
      );
    });

    return preview;
  }

  /// Menghitung digest SHA-256 deterministik atas isi seluruh tabel.
  static String computeTablesSha256(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final canonicalTables = <String, Object?>{};
    for (final table in orderedTables) {
      final rows = tables[table] ?? const [];
      canonicalTables[table] = rows.map(_canonicalizeValue).toList();
    }
    final canonicalJson = jsonEncode(canonicalTables);
    return sha256.convert(utf8.encode(canonicalJson)).toString();
  }

  static Object? _canonicalizeValue(Object? value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => '$k').toList()..sort();
      final result = <String, Object?>{};
      for (final k in sortedKeys) {
        result[k] = _canonicalizeValue(value[k]);
      }
      return result;
    }
    if (value is List) {
      return value.map(_canonicalizeValue).toList();
    }
    return value;
  }

  Future<String?> _readSetting(DatabaseExecutor exec, String key) async {
    final rows = await exec.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: [key],
      orderBy: 'updated_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['setting_value'] as String?;
  }

  Future<String> _resolvePrimaryOutletId(DatabaseExecutor exec) async {
    final rows = await exec.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isNotEmpty) return rows.first['id'] as String;
    return InitialLocalSeeder.defaultOutletId;
  }

  Future<void> _upsertSetting(
    Transaction txn, {
    required String outletId,
    required String key,
    required String value,
    required DateTime nowUtc,
  }) async {
    final existing = await txn.query(
      DatabaseTables.settings,
      columns: ['id'],
      where: 'outlet_id = ? AND setting_key = ?',
      whereArgs: [outletId, key],
      limit: 1,
    );
    if (existing.isEmpty) {
      await txn.insert(DatabaseTables.settings, {
        'id': _uuid.v4(),
        'outlet_id': outletId,
        'setting_key': key,
        'setting_value': value,
        'created_at': nowUtc.toIso8601String(),
        'updated_at': nowUtc.toIso8601String(),
        'sync_status': SyncStatus.synced.dbValue,
        'sync_version': 1,
      });
    } else {
      await txn.update(
        DatabaseTables.settings,
        {
          'setting_value': value,
          'updated_at': nowUtc.toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    }
  }
}

class CreatedBackupMeta {
  const CreatedBackupMeta({
    required this.outletName,
    required this.createdAt,
    required this.totalRecords,
    required this.checksumSha256,
  });

  final String outletName;
  final DateTime createdAt;
  final int totalRecords;
  final String checksumSha256;
}
