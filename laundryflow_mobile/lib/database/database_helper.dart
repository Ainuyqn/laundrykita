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
          if (oldVersion < 3) {
            await db.transaction((txn) async {
              await txn.execute('''
                CREATE TABLE IF NOT EXISTS ${DatabaseTables.securityAuditLogs} (
                  id TEXT PRIMARY KEY,
                  event_type TEXT NOT NULL,
                  severity TEXT NOT NULL,
                  description TEXT NOT NULL,
                  actor_email TEXT,
                  created_at TEXT NOT NULL
                )
              ''');

              // Sistem OWNER ONLY: hapus akun non-owner peninggalan versi lama jika ada
              await txn.delete(
                DatabaseTables.users,
                where: 'role != ?',
                whereArgs: ['owner'],
              );

              // Periksa apakah akun Owner masih memakai PIN awal lama (require_pin_change_hint == 'true')
              final hintRows = await txn.query(
                DatabaseTables.settings,
                columns: ['setting_value'],
                where: 'setting_key = ?',
                whereArgs: ['require_pin_change_hint'],
                limit: 1,
              );
              final stillUsingOldDefault = hintRows.isEmpty ||
                  (hintRows.first['setting_value'] as String? ?? 'true') ==
                      'true';

              if (stillUsingOldDefault) {
                await txn.update(
                  DatabaseTables.users,
                  {
                    'password_hash':
                        InitialLocalSeeder.uninitializedPasswordMarker,
                  },
                  where: 'role = ?',
                  whereArgs: ['owner'],
                );
              }

              final nowIso = DateTime.now().toUtc().toIso8601String();
              final setupVal = stillUsingOldDefault ? 'false' : 'true';
              final existingFlag = await txn.query(
                DatabaseTables.settings,
                columns: ['id'],
                where: 'setting_key = ?',
                whereArgs: ['owner_setup_completed'],
                limit: 1,
              );
              if (existingFlag.isEmpty) {
                await txn.insert(DatabaseTables.settings, {
                  'id': _uuid.v4(),
                  'outlet_id': InitialLocalSeeder.defaultOutletId,
                  'setting_key': 'owner_setup_completed',
                  'setting_value': setupVal,
                  'created_at': nowIso,
                  'updated_at': nowIso,
                  'sync_status': 'synced',
                  'sync_version': 1,
                });
              } else {
                await txn.update(
                  DatabaseTables.settings,
                  {
                    'setting_value': setupVal,
                    'updated_at': nowIso,
                  },
                  where: 'id = ?',
                  whereArgs: [existingFlag.first['id']],
                );
              }
            });
          }
          if (oldVersion < 4) {
            await db.transaction((txn) async {
              await txn.execute('''
                CREATE TABLE IF NOT EXISTS ${DatabaseTables.inventoryItems} (
                  id TEXT PRIMARY KEY,
                  outlet_id TEXT NOT NULL,
                  name TEXT NOT NULL,
                  category TEXT NOT NULL,
                  unit TEXT NOT NULL,
                  current_stock REAL NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
                  min_stock REAL NOT NULL DEFAULT 0 CHECK (min_stock >= 0),
                  unit_cost INTEGER NOT NULL DEFAULT 0 CHECK (unit_cost >= 0),
                  notes TEXT,
                  is_active INTEGER NOT NULL DEFAULT 1,
                  created_at TEXT NOT NULL,
                  updated_at TEXT NOT NULL,
                  deleted_at TEXT,
                  sync_status TEXT NOT NULL DEFAULT 'pending',
                  sync_version INTEGER NOT NULL DEFAULT 1,
                  FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT
                )
              ''');
              await txn.execute('''
                CREATE TABLE IF NOT EXISTS ${DatabaseTables.inventoryMovements} (
                  id TEXT PRIMARY KEY,
                  outlet_id TEXT NOT NULL,
                  item_id TEXT NOT NULL,
                  movement_type TEXT NOT NULL,
                  quantity_delta REAL NOT NULL,
                  stock_before REAL NOT NULL,
                  stock_after REAL NOT NULL CHECK (stock_after >= 0),
                  total_cost INTEGER NOT NULL DEFAULT 0 CHECK (total_cost >= 0),
                  notes TEXT,
                  recorded_by TEXT,
                  recorded_by_name TEXT NOT NULL,
                  created_at TEXT NOT NULL,
                  sync_status TEXT NOT NULL DEFAULT 'pending',
                  sync_version INTEGER NOT NULL DEFAULT 1,
                  FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT,
                  FOREIGN KEY (item_id) REFERENCES ${DatabaseTables.inventoryItems}(id) ON DELETE RESTRICT,
                  FOREIGN KEY (recorded_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
                )
              ''');
              await txn.execute(
                'CREATE INDEX IF NOT EXISTS idx_inventory_items_outlet_cat ON ${DatabaseTables.inventoryItems}(outlet_id, category, is_active)',
              );
              await txn.execute(
                'CREATE INDEX IF NOT EXISTS idx_inventory_movements_item_date ON ${DatabaseTables.inventoryMovements}(item_id, created_at)',
              );

              final outletRows = await txn.query(
                DatabaseTables.outlets,
                columns: ['id'],
                limit: 1,
              );
              final outletId = outletRows.isNotEmpty
                  ? outletRows.first['id'] as String
                  : InitialLocalSeeder.defaultOutletId;
              await InitialLocalSeeder.seedDefaultInventoryItems(
                txn,
                outletId: outletId,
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
