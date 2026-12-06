import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/platform_bridge.dart';
import '../core/utils/formatters.dart';
import '../models/models.dart';
import 'database_tables.dart';
import 'migrations/migration_v1.dart';
import 'seeders/initial_local_seeder.dart';

/// Ringkasan kondisi database lokal SQLite.
class DatabaseHealthSummary {
  const DatabaseHealthSummary({
    required this.tableCount,
    required this.servicesCount,
    required this.customersCount,
    required this.ordersCount,
    required this.pendingSyncCount,
  });

  final int tableCount;
  final int servicesCount;
  final int customersCount;
  final int ordersCount;
  final int pendingSyncCount;
}

/// Pengelola koneksi, migrasi, transaksi atomik, dan antrean sinkronisasi SQLite.
class DatabaseHelper {
  DatabaseHelper._({
    this._customFactory,
    this._customPath,
  });

  static final DatabaseHelper instance = DatabaseHelper._();

  final DatabaseFactory? _customFactory;
  final String? _customPath;
  Database? _database;

  static const Uuid _uuid = Uuid();

  /// Membuka instance SQLite kustom (misalnya untuk unit test FFI in-memory atau restore backup).
  static Future<DatabaseHelper> openCustom({
    required DatabaseFactory factory,
    required String path,
  }) async {
    final helper = DatabaseHelper._(
      customFactory: factory,
      customPath: path,
    );
    await helper.database;
    return helper;
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final factory = _customFactory ?? databaseFactory;
    final dbPath = _customPath ??
        await PlatformBridge.resolveDefaultDatabasePath(
          factory,
          AppConstants.databaseName,
        );

    return factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: AppConstants.databaseVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await db.transaction((txn) async {
            await MigrationV1.execute(txn);
            await InitialLocalSeeder.seed(txn);
          });
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.transaction((txn) async {
              await txn.update(
                DatabaseTables.outlets,
                {'name': 'LaundryKita Utama'},
                where: 'name = ?',
                whereArgs: ['LaundryFlow Utama'],
              );
              await txn.update(
                DatabaseTables.settings,
                {'setting_value': 'LaundryKita Utama'},
                where: 'setting_key = ? AND setting_value = ?',
                whereArgs: ['business_name', 'LaundryFlow Utama'],
              );
              await txn.update(
                DatabaseTables.users,
                {'email': 'owner@laundrykita.local'},
                where: 'email = ?',
                whereArgs: ['owner@laundryflow.local'],
              );
            });
          }
        },
      ),
    );
  }

  /// Menjalankan operasi multi-tabel secara atomik dalam satu transaksi SQLite.
  Future<T> runInTransaction<T>(
    Future<T> Function(Transaction txn) action,
  ) async {
    final db = await database;
    return db.transaction(action);
  }

  /// Menghasilkan nomor order unik yang aman untuk mode offline.
  /// Format standar: `LF-20261126-0001`
  /// Format multi-perangkat: `LF-20261126-K1-0001`
  Future<String> generateNextOrderNumber({
    DatabaseExecutor? executor,
    required String outletId,
    required String deviceCode,
    required DateTime transactionDate,
    bool includeDeviceCode = false,
  }) async {
    Future<String> compute(DatabaseExecutor exec) async {
      final dateToken = AppFormatters.orderDateToken(transactionDate);
      final normalizedDevice = deviceCode.trim().toUpperCase().isEmpty
          ? AppConstants.defaultDeviceCode
          : deviceCode.trim().toUpperCase();

      final rows = await exec.query(
        DatabaseTables.orderSequences,
        columns: ['last_sequence'],
        where: 'outlet_id = ? AND device_code = ? AND date_token = ?',
        whereArgs: [outletId, normalizedDevice, dateToken],
        limit: 1,
      );

      final nextSeq = rows.isEmpty
          ? 1
          : ((rows.first['last_sequence'] as num).toInt() + 1);

      if (rows.isEmpty) {
        await exec.insert(DatabaseTables.orderSequences, {
          'outlet_id': outletId,
          'device_code': normalizedDevice,
          'date_token': dateToken,
          'last_sequence': nextSeq,
        });
      } else {
        await exec.update(
          DatabaseTables.orderSequences,
          {'last_sequence': nextSeq},
          where: 'outlet_id = ? AND device_code = ? AND date_token = ?',
          whereArgs: [outletId, normalizedDevice, dateToken],
        );
      }

      final seqPart = nextSeq.toString().padLeft(4, '0');
      if (includeDeviceCode) {
        return '${AppConstants.orderPrefix}-$dateToken-$normalizedDevice-$seqPart';
      }
      return '${AppConstants.orderPrefix}-$dateToken-$seqPart';
    }

    if (executor != null) {
      return compute(executor);
    }
    return runInTransaction((txn) => compute(txn));
  }

  /// Mencatat mutasi data lokal ke antrean Outbox `sync_queue` secara atomik.
  Future<SyncQueueItemModel> enqueueSyncOperation({
    required DatabaseExecutor executor,
    required String entityType,
    required String entityId,
    required String action,
    required Map<String, Object?> payload,
  }) async {
    final now = DateTime.now().toUtc();
    final item = SyncQueueItemModel(
      id: _uuid.v4(),
      idempotencyKey: _uuid.v4(),
      entityType: entityType,
      entityId: entityId,
      action: action,
      payloadJson: jsonEncode(payload),
      status: SyncStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    await executor.insert(
      DatabaseTables.syncQueue,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return item;
  }

  /// Mengambil ringkasan cepat isi database lokal.
  Future<DatabaseHealthSummary> getHealthSummary() async {
    final db = await database;

    Future<int> countQuery(String sql, [List<Object?>? args]) async {
      final result = await db.rawQuery(sql, args);
      return (result.first.values.first as num?)?.toInt() ?? 0;
    }

    final tableCount = await countQuery(
      "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'",
    );
    final servicesCount = await countQuery(
      'SELECT COUNT(*) FROM ${DatabaseTables.services} WHERE deleted_at IS NULL',
    );
    final customersCount = await countQuery(
      'SELECT COUNT(*) FROM ${DatabaseTables.customers} WHERE deleted_at IS NULL',
    );
    final ordersCount = await countQuery(
      'SELECT COUNT(*) FROM ${DatabaseTables.orders} WHERE deleted_at IS NULL',
    );
    final pendingSyncCount = await countQuery(
      'SELECT COUNT(*) FROM ${DatabaseTables.syncQueue} WHERE status IN (?, ?)',
      [SyncStatus.pending.dbValue, SyncStatus.failed.dbValue],
    );

    return DatabaseHealthSummary(
      tableCount: tableCount,
      servicesCount: servicesCount,
      customersCount: customersCount,
      ordersCount: ordersCount,
      pendingSyncCount: pendingSyncCount,
    );
  }

  Future<void> close() async {
    final db = _database;
    if (db != null && db.isOpen) {
      await db.close();
    }
    _database = null;
  }
}
