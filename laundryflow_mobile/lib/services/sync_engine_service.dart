import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import 'api_client_service.dart';

/// Ringkasan statistik antrean dan riwayat sinkronisasi lokal.
class SyncOverviewStats {
  const SyncOverviewStats({
    required this.pendingCount,
    required this.failedCount,
    required this.syncedCount,
    required this.lastSyncedAt,
    required this.configuredServerUrl,
    required this.hasRemoteToken,
    required this.deviceCode,
    required this.recentLogs,
  });

  final int pendingCount;
  final int failedCount;
  final int syncedCount;
  final DateTime? lastSyncedAt;
  final String configuredServerUrl;
  final bool hasRemoteToken;
  final String deviceCode;
  final List<SyncLogModel> recentLogs;

  int get totalUnsynced => pendingCount + failedCount;
  bool get isCloudReady => configuredServerUrl.isNotEmpty && hasRemoteToken;
}

/// Hasil eksekusi satu siklus sinkronisasi (Outbox Push + Delta Pull).
class SyncRunSummary {
  const SyncRunSummary({
    required this.executed,
    this.skippedReason,
    this.pushedCount = 0,
    this.conflictResolvedCount = 0,
    this.failedCount = 0,
    this.pulledCount = 0,
    this.networkErrorMessage,
    required this.completedAt,
  });

  final bool executed;
  final String? skippedReason;
  final int pushedCount;
  final int conflictResolvedCount;
  final int failedCount;
  final int pulledCount;
  final String? networkErrorMessage;
  final DateTime completedAt;

  bool get hasErrors => failedCount > 0 || networkErrorMessage != null;

  String get humanReadableSummary {
    if (!executed) {
      return skippedReason ?? 'Sinkronisasi dilewati.';
    }
    if (networkErrorMessage != null) {
      return 'Koneksi terputus saat sinkronisasi ($pushedCount terkirim, $failedCount dijadwalkan ulang). Data lokal tetap aman.';
    }
    if (failedCount > 0) {
      return 'Sinkronisasi selesai sebagian: $pushedCount terkirim, $pulledCount diperbarui dari server, $failedCount gagal (akan dicoba ulang otomatis).';
    }
    return 'Sinkronisasi berhasil: $pushedCount perubahan terkirim, $pulledCount pembaruan diterima dari server.';
  }
}

/// Mesin Sinkronisasi Dua Arah Offline-Online:
/// 1. Outbox Push berurutan sesuai hierarki Foreign Key dengan `idempotency_key` & Exponential Backoff.
/// 2. Delta Pull inkremental (`since`) dalam transaksi SQLite atomik tanpa menimpa data lokal `pending`.
class SyncEngineService {
  SyncEngineService({
    required this._dbHelper,
    required this._apiClient,
  });

  final DatabaseHelper _dbHelper;
  final ApiClientService _apiClient;
  bool _isSyncing = false;

  static const Uuid _uuid = Uuid();

  /// Urutan prioritas tabel berdasarkan ketergantungan Foreign Key (induk -> anak).
  static const Map<String, int> _entityPriority = {
    DatabaseTables.outlets: 1,
    DatabaseTables.customers: 2,
    DatabaseTables.services: 3,
    DatabaseTables.orders: 4,
    DatabaseTables.orderItems: 5,
    DatabaseTables.orderStatusHistories: 6,
    DatabaseTables.payments: 7,
    DatabaseTables.expenses: 8,
    DatabaseTables.settings: 9,
  };

  /// Pengaturan lokal murni perangkat yang tidak boleh ditimpa oleh Delta Pull server.
  static const Set<String> _localOnlySettingKeys = {
    'api_base_url',
    'last_synced_at',
    'last_backup_at',
    'require_pin_change_hint',
    'device_code',
  };

  bool get isSyncing => _isSyncing;

  /// Menghitung jeda percobaan ulang (Exponential Backoff): 5s, 15s, 45s, 120s, maks 300s.
  static Duration calculateBackoffDelay(int retryCount) {
    if (retryCount <= 1) return const Duration(seconds: 5);
    if (retryCount == 2) return const Duration(seconds: 15);
    if (retryCount == 3) return const Duration(seconds: 45);
    if (retryCount == 4) return const Duration(seconds: 120);
    return const Duration(seconds: 300);
  }

  /// Membaca ringkasan status antrean, token, dan 15 log sinkronisasi terbaru dari SQLite.
  Future<SyncOverviewStats> getOverviewStats() async {
    final db = await _dbHelper.database;

    Future<int> countByStatus(String status) async {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) FROM ${DatabaseTables.syncQueue} WHERE status = ?',
        [status],
      );
      return (rows.first.values.first as num?)?.toInt() ?? 0;
    }

    final pendingCount = await countByStatus(SyncStatus.pending.dbValue);
    final failedCount = await countByStatus(SyncStatus.failed.dbValue);
    final syncedCount = await countByStatus(SyncStatus.synced.dbValue);

    final lastSyncedStr = await _readSettingValue(db, 'last_synced_at');
    final deviceCode =
        await _readSettingValue(db, 'device_code') ?? AppConstants.defaultDeviceCode;
    final configuredUrl = await _apiClient.getConfiguredBaseUrl();
    final token = await _apiClient.credentialStore.readApiToken();

    final logRows = await db.query(
      DatabaseTables.syncLogs,
      orderBy: 'updated_at DESC',
      limit: 15,
    );

    return SyncOverviewStats(
      pendingCount: pendingCount,
      failedCount: failedCount,
      syncedCount: syncedCount,
      lastSyncedAt: (lastSyncedStr != null && lastSyncedStr.isNotEmpty)
          ? DateTime.tryParse(lastSyncedStr)
          : null,
      configuredServerUrl: configuredUrl,
      hasRemoteToken: token != null && token.isNotEmpty,
      deviceCode: deviceCode,
      recentLogs: logRows.map(SyncLogModel.fromMap).toList(),
    );
  }

  /// Menjalankan siklus sinkronisasi penuh (Push antrean lokal -> Pull perubahan server).
  Future<SyncRunSummary> synchronize({
    bool forceManualRetry = false,
    DateTime? referenceNow,
  }) async {
    final nowUtc = (referenceNow ?? DateTime.now()).toUtc();

    if (_isSyncing) {
      return SyncRunSummary(
        executed: false,
        skippedReason: 'Sinkronisasi sedang berjalan.',
        completedAt: nowUtc,
      );
    }

    final pushUrl = await _apiClient.resolveEndpoint('/sync/push');
    final pullUrl = await _apiClient.resolveEndpoint('/sync/pull');
    if (pushUrl == null || pullUrl == null) {
      return SyncRunSummary(
        executed: false,
        skippedReason:
            'URL Server API belum diatur. Operasional tetap berjalan aman di SQLite lokal.',
        completedAt: nowUtc,
      );
    }

    final token = await _apiClient.credentialStore.readApiToken();
    if (token == null || token.isEmpty) {
      return SyncRunSummary(
        executed: false,
        skippedReason:
            'Token autentikasi server belum tersedia. Silakan login saat online untuk menyambungkan server.',
        completedAt: nowUtc,
      );
    }

    _isSyncing = true;
    int pushedCount = 0;
    int conflictResolvedCount = 0;
    int failedCount = 0;
    int pulledCount = 0;
    String? networkErrorMessage;

    try {
      final db = await _dbHelper.database;
      final outletId = await _resolvePrimaryOutletId(db);
      final deviceCode =
          await _readSettingValue(db, 'device_code') ?? AppConstants.defaultDeviceCode;

      // -----------------------------------------------------------------------
      // TAHAP 1: OUTBOX PUSH (Kirim antrean perubahan lokal ke server)
      // -----------------------------------------------------------------------
      final eligibleItems = await _loadEligibleQueueItems(
        db,
        nowUtc: nowUtc,
        forceManualRetry: forceManualRetry,
      );

      for (
        int offset = 0;
        offset < eligibleItems.length;
        offset += AppConstants.syncBatchSize
      ) {
        final batch = eligibleItems.sublist(
          offset,
          math.min(offset + AppConstants.syncBatchSize, eligibleItems.length),
        );

        await _markBatchSyncing(db, batch, nowUtc);

        final operationsPayload = <Map<String, dynamic>>[];
        for (final item in batch) {
          Map<String, dynamic> parsedPayload;
          try {
            final decoded = jsonDecode(item.payloadJson);
            parsedPayload = decoded is Map<String, dynamic>
                ? decoded
                : <String, dynamic>{};
          } catch (_) {
            parsedPayload = <String, dynamic>{};
          }
          operationsPayload.add({
            'idempotency_key': item.idempotencyKey,
            'entity_type': item.entityType,
            'entity_id': item.entityId,
            'action': item.action,
            'payload': parsedPayload,
          });
        }

        try {
          final response = await _apiClient.dio.post<Map<String, dynamic>>(
            pushUrl,
            data: {
              'device_id': deviceCode,
              'operations': operationsPayload,
            },
          );

          final body = response.data;
          final dataMap = (body?['data'] as Map<String, dynamic>?) ?? const {};
          final rawResults = (dataMap['results'] as List<dynamic>?) ?? const [];
          final resultsByKey = <String, Map<String, dynamic>>{};
          for (final entry in rawResults) {
            if (entry is Map<String, dynamic> &&
                entry['idempotency_key'] is String) {
              resultsByKey[entry['idempotency_key'] as String] = entry;
            }
          }

          await _dbHelper.runInTransaction((txn) async {
            for (final item in batch) {
              final serverRes = resultsByKey[item.idempotencyKey];
              final statusStr =
                  (serverRes?['status'] as String?) ?? 'failed';

              if (statusStr == 'synced' ||
                  statusStr == 'already_synced' ||
                  statusStr == 'conflict_resolved') {
                if (statusStr == 'conflict_resolved') {
                  conflictResolvedCount++;
                }
                pushedCount++;

                await txn.update(
                  DatabaseTables.syncQueue,
                  {
                    'status': SyncStatus.synced.dbValue,
                    'last_error': null,
                    'next_retry_at': null,
                    'updated_at': nowUtc.toIso8601String(),
                  },
                  where: 'id = ?',
                  whereArgs: [item.id],
                );

                await _markLocalEntitySyncedIfNoPendingQueue(
                  txn,
                  entityType: item.entityType,
                  entityId: item.entityId,
                );

                await _upsertSyncLog(
                  txn,
                  outletId: outletId,
                  deviceId: deviceCode,
                  item: item,
                  status: statusStr,
                  retryCount: item.retryCount,
                  errorMessage: null,
                  syncedAt: nowUtc,
                  nowUtc: nowUtc,
                );
              } else {
                failedCount++;
                final errMsg = (serverRes?['error'] as String?) ??
                    'Ditolak oleh validasi server.';
                await _markQueueItemFailedWithBackoff(
                  txn,
                  outletId: outletId,
                  deviceId: deviceCode,
                  item: item,
                  errorMessage: errMsg,
                  nowUtc: nowUtc,
                );
              }
            }
          });
        } on DioException catch (e) {
          networkErrorMessage = _describeDioError(e);
          await _dbHelper.runInTransaction((txn) async {
            for (final item in batch) {
              failedCount++;
              await _markQueueItemFailedWithBackoff(
                txn,
                outletId: outletId,
                deviceId: deviceCode,
                item: item,
                errorMessage: networkErrorMessage!,
                nowUtc: nowUtc,
              );
            }
          });
          // Hentikan batch berikutnya & jangan jalankan pull jika koneksi terputus
          break;
        }
      }

      // -----------------------------------------------------------------------
      // TAHAP 2: DELTA PULL (Tarik pembaruan server sejak last_synced_at)
      // -----------------------------------------------------------------------
      if (networkErrorMessage == null) {
        final sinceIso = await _readSettingValue(db, 'last_synced_at');
        try {
          final pullRes = await _apiClient.dio.get<Map<String, dynamic>>(
            pullUrl,
            queryParameters: (sinceIso != null && sinceIso.isNotEmpty)
                ? {'since': sinceIso}
                : null,
          );

          final body = pullRes.data;
          if (pullRes.statusCode == 200 &&
              body != null &&
              body['success'] == true &&
              body['data'] is Map<String, dynamic>) {
            final pullData = body['data'] as Map<String, dynamic>;
            pulledCount = await _applyDeltaPullAtomically(
              pullData: pullData,
              fallbackOutletId: outletId,
              nowUtc: nowUtc,
            );
          }
        } on DioException catch (e) {
          networkErrorMessage = _describeDioError(e);
        }
      }

      return SyncRunSummary(
        executed: true,
        pushedCount: pushedCount,
        conflictResolvedCount: conflictResolvedCount,
        failedCount: failedCount,
        pulledCount: pulledCount,
        networkErrorMessage: networkErrorMessage,
        completedAt: DateTime.now().toUtc(),
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<List<SyncQueueItemModel>> _loadEligibleQueueItems(
    Database db, {
    required DateTime nowUtc,
    required bool forceManualRetry,
  }) async {
    final rows = forceManualRetry
        ? await db.query(
            DatabaseTables.syncQueue,
            where: 'status IN (?, ?)',
            whereArgs: [
              SyncStatus.pending.dbValue,
              SyncStatus.failed.dbValue,
            ],
            orderBy: 'created_at ASC',
          )
        : await db.query(
            DatabaseTables.syncQueue,
            where:
                'status = ? OR (status = ? AND (next_retry_at IS NULL OR next_retry_at <= ?))',
            whereArgs: [
              SyncStatus.pending.dbValue,
              SyncStatus.failed.dbValue,
              nowUtc.toIso8601String(),
            ],
            orderBy: 'created_at ASC',
          );

    final items = rows.map(SyncQueueItemModel.fromMap).toList();
    items.sort((a, b) {
      final pa = _entityPriority[a.entityType] ?? 99;
      final pb = _entityPriority[b.entityType] ?? 99;
      if (pa != pb) return pa.compareTo(pb);
      return a.createdAt.compareTo(b.createdAt);
    });
    return items;
  }

  Future<void> _markBatchSyncing(
    Database db,
    List<SyncQueueItemModel> batch,
    DateTime nowUtc,
  ) async {
    await db.transaction((txn) async {
      for (final item in batch) {
        await txn.update(
          DatabaseTables.syncQueue,
          {
            'status': SyncStatus.syncing.dbValue,
            'updated_at': nowUtc.toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [item.id],
        );
      }
    });
  }

  Future<void> _markQueueItemFailedWithBackoff(
    Transaction txn, {
    required String outletId,
    required String deviceId,
    required SyncQueueItemModel item,
    required String errorMessage,
    required DateTime nowUtc,
  }) async {
    final nextRetryCount = item.retryCount + 1;
    final delay = calculateBackoffDelay(nextRetryCount);
    final nextRetryAt = nowUtc.add(delay);

    await txn.update(
      DatabaseTables.syncQueue,
      {
        'status': SyncStatus.failed.dbValue,
        'retry_count': nextRetryCount,
        'next_retry_at': nextRetryAt.toIso8601String(),
        'last_error': errorMessage,
        'updated_at': nowUtc.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );

    await _upsertSyncLog(
      txn,
      outletId: outletId,
      deviceId: deviceId,
      item: item,
      status: SyncStatus.failed.dbValue,
      retryCount: nextRetryCount,
      errorMessage: errorMessage,
      syncedAt: null,
      nowUtc: nowUtc,
    );
  }

  Future<void> _markLocalEntitySyncedIfNoPendingQueue(
    Transaction txn, {
    required String entityType,
    required String entityId,
  }) async {
    if (!_entityPriority.containsKey(entityType)) return;

    final remaining = await txn.query(
      DatabaseTables.syncQueue,
      columns: ['id'],
      where: 'entity_type = ? AND entity_id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        entityType,
        entityId,
        SyncStatus.pending.dbValue,
        SyncStatus.failed.dbValue,
        SyncStatus.syncing.dbValue,
      ],
      limit: 1,
    );

    if (remaining.isNotEmpty) return;

    await txn.update(
      entityType,
      {'sync_status': SyncStatus.synced.dbValue},
      where: 'id = ?',
      whereArgs: [entityId],
    );
  }

  Future<void> _upsertSyncLog(
    Transaction txn, {
    required String outletId,
    required String deviceId,
    required SyncQueueItemModel item,
    required String status,
    required int retryCount,
    required String? errorMessage,
    required DateTime? syncedAt,
    required DateTime nowUtc,
  }) async {
    final existing = await txn.query(
      DatabaseTables.syncLogs,
      columns: ['id', 'created_at'],
      where: 'idempotency_key = ?',
      whereArgs: [item.idempotencyKey],
      limit: 1,
    );

    if (existing.isEmpty) {
      final log = SyncLogModel(
        id: _uuid.v4(),
        outletId: outletId,
        deviceId: deviceId,
        entityType: item.entityType,
        entityId: item.entityId,
        action: item.action,
        idempotencyKey: item.idempotencyKey,
        status: status,
        retryCount: retryCount,
        errorMessage: errorMessage,
        payloadSnapshot: item.payloadJson,
        syncedAt: syncedAt,
        createdAt: nowUtc,
        updatedAt: nowUtc,
      );
      await txn.insert(DatabaseTables.syncLogs, log.toMap());
    } else {
      await txn.update(
        DatabaseTables.syncLogs,
        {
          'status': status,
          'retry_count': retryCount,
          'error_message': errorMessage,
          'synced_at': syncedAt?.toIso8601String(),
          'updated_at': nowUtc.toIso8601String(),
        },
        where: 'idempotency_key = ?',
        whereArgs: [item.idempotencyKey],
      );
    }
  }

  /// Menerapkan perubahan Delta Pull dari server secara atomik tanpa merusak FK maupun data lokal `pending`.
  Future<int> _applyDeltaPullAtomically({
    required Map<String, dynamic> pullData,
    required String fallbackOutletId,
    required DateTime nowUtc,
  }) async {
    int applied = 0;

    await _dbHelper.runInTransaction((txn) async {
      // Kumpulkan daftar entitas yang masih memiliki antrean lokal aktif agar tidak pernah tertimpa
      final activeQueueRows = await txn.query(
        DatabaseTables.syncQueue,
        columns: ['entity_type', 'entity_id'],
        where: 'status IN (?, ?, ?)',
        whereArgs: [
          SyncStatus.pending.dbValue,
          SyncStatus.failed.dbValue,
          SyncStatus.syncing.dbValue,
        ],
      );
      final unsyncedEntityKeys = <String>{
        for (final r in activeQueueRows)
          '${r['entity_type']}:${r['entity_id']}',
      };

      // Cache user ID lokal untuk memastikan kolom opsional *_by tidak melanggar FK
      final localUserRows = await txn.query(
        DatabaseTables.users,
        columns: ['id'],
      );
      final knownUserIds = <String>{
        for (final r in localUserRows) r['id'] as String,
      };

      bool hasUnsyncedLocal(
        String table,
        String id,
        Map<String, Object?>? existingRow,
      ) {
        if (unsyncedEntityKeys.contains('$table:$id')) return true;
        if (existingRow != null &&
            existingRow['sync_status'] == SyncStatus.pending.dbValue) {
          return true;
        }
        return false;
      }

      // 1. Outlet
      final remoteOutlet = pullData['outlet'];
      if (remoteOutlet is Map<String, dynamic> && remoteOutlet['id'] is String) {
        final id = remoteOutlet['id'] as String;
        final existing = await _findById(txn, DatabaseTables.outlets, id);
        if (!hasUnsyncedLocal(DatabaseTables.outlets, id, existing)) {
          final map = <String, Object?>{
            'id': id,
            'code': (remoteOutlet['code'] as String?) ?? 'OUT-01',
            'name': (remoteOutlet['name'] as String?) ?? 'LaundryKita Utama',
            'address': remoteOutlet['address'] as String?,
            'phone': remoteOutlet['phone'] as String?,
            'logo_path': remoteOutlet['logo_path'] as String?,
            'is_active': _toSqliteBool(remoteOutlet['is_active'], defaultVal: 1),
            'created_at': _isoOrNow(remoteOutlet['created_at'], nowUtc),
            'updated_at': _isoOrNow(remoteOutlet['updated_at'], nowUtc),
            'deleted_at': _nullableIso(remoteOutlet['deleted_at']),
            'sync_status': SyncStatus.synced.dbValue,
            'sync_version': _toInt(remoteOutlet['sync_version'], 1),
          };
          await _insertOrUpdateById(txn, DatabaseTables.outlets, id, existing, map);
          applied++;
        }
      }

      // 2. Customers
      for (final raw in _asMapList(pullData['customers'])) {
        final id = raw['id'] as String?;
        if (id == null) continue;
        final existing = await _findById(txn, DatabaseTables.customers, id);
        if (hasUnsyncedLocal(DatabaseTables.customers, id, existing)) continue;
        if (_isLocalVersionNewer(existing, raw)) continue;

        final map = <String, Object?>{
          'id': id,
          'outlet_id': (raw['outlet_id'] as String?) ?? fallbackOutletId,
          'name': (raw['name'] as String?) ?? 'Pelanggan',
          'phone': (raw['phone'] as String?) ?? '',
          'address': raw['address'] as String?,
          'notes': raw['notes'] as String?,
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
          'device_id': raw['device_id'] as String?,
        };
        await _insertOrUpdateById(txn, DatabaseTables.customers, id, existing, map);
        applied++;
      }

      // 3. Services
      for (final raw in _asMapList(pullData['services'])) {
        final id = raw['id'] as String?;
        if (id == null) continue;
        final existing = await _findById(txn, DatabaseTables.services, id);
        if (hasUnsyncedLocal(DatabaseTables.services, id, existing)) continue;
        if (_isLocalVersionNewer(existing, raw)) continue;

        final unitType = (raw['unit_type'] as String?) == 'pcs' ? 'pcs' : 'kg';
        final map = <String, Object?>{
          'id': id,
          'outlet_id': (raw['outlet_id'] as String?) ?? fallbackOutletId,
          'name': (raw['name'] as String?) ?? 'Layanan',
          'category': (raw['category'] as String?) ?? 'kiloan',
          'unit_type': unitType,
          'price': math.max(0, _toInt(raw['price'], 0)),
          'estimated_hours': math.max(1, _toInt(raw['estimated_hours'], 48)),
          'description': raw['description'] as String?,
          'is_active': _toSqliteBool(raw['is_active'], defaultVal: 1),
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
          'device_id': raw['device_id'] as String?,
        };
        await _insertOrUpdateById(txn, DatabaseTables.services, id, existing, map);
        applied++;
      }

      // 4. Orders
      for (final raw in _asMapList(pullData['orders'])) {
        final id = raw['id'] as String?;
        final customerId = raw['customer_id'] as String?;
        if (id == null || customerId == null) continue;

        final customerExists =
            await _findById(txn, DatabaseTables.customers, customerId) != null;
        if (!customerExists) continue;

        final existing = await _findById(txn, DatabaseTables.orders, id);
        if (hasUnsyncedLocal(DatabaseTables.orders, id, existing)) continue;
        if (_isLocalVersionNewer(existing, raw)) continue;

        final outletId = (raw['outlet_id'] as String?) ?? fallbackOutletId;
        var orderNumber =
            (raw['order_number'] as String?) ?? 'LK-SYNC-${id.substring(0, 8)}';

        // Cegah benturan UNIQUE (outlet_id, order_number) dengan order lokal berbeda UUID
        final dupOrderNum = await txn.query(
          DatabaseTables.orders,
          columns: ['id'],
          where: 'outlet_id = ? AND order_number = ? AND id != ?',
          whereArgs: [outletId, orderNumber, id],
          limit: 1,
        );
        if (dupOrderNum.isNotEmpty) {
          orderNumber = '$orderNumber-${id.substring(0, 4).toUpperCase()}';
        }

        final rawCreatedBy = raw['created_by'] as String?;
        final safeCreatedBy =
            (rawCreatedBy != null && knownUserIds.contains(rawCreatedBy))
                ? rawCreatedBy
                : null;

        final map = <String, Object?>{
          'id': id,
          'outlet_id': outletId,
          'order_number': orderNumber,
          'customer_id': customerId,
          'customer_name_snapshot':
              (raw['customer_name_snapshot'] as String?) ?? 'Pelanggan',
          'customer_phone_snapshot':
              (raw['customer_phone_snapshot'] as String?) ?? '',
          'created_by': safeCreatedBy,
          'created_by_name': (raw['created_by_name'] as String?) ?? 'Kasir',
          'transaction_date': _isoOrNow(raw['transaction_date'], nowUtc),
          'estimated_completion_at':
              _isoOrNow(raw['estimated_completion_at'], nowUtc),
          'picked_up_at': _nullableIso(raw['picked_up_at']),
          'laundry_status': (raw['laundry_status'] as String?) ?? 'received',
          'subtotal_amount': math.max(0, _toInt(raw['subtotal_amount'], 0)),
          'additional_fee': math.max(0, _toInt(raw['additional_fee'], 0)),
          'additional_fee_note': raw['additional_fee_note'] as String?,
          'discount_amount': math.max(0, _toInt(raw['discount_amount'], 0)),
          'total_amount': math.max(0, _toInt(raw['total_amount'], 0)),
          'paid_amount': math.max(0, _toInt(raw['paid_amount'], 0)),
          'remaining_amount': math.max(0, _toInt(raw['remaining_amount'], 0)),
          'payment_status':
              _normalizePaymentStatus(raw['payment_status'] as String?),
          'notes': raw['notes'] as String?,
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
          'device_id': raw['device_id'] as String?,
        };
        await _insertOrUpdateById(txn, DatabaseTables.orders, id, existing, map);
        applied++;
      }

      // 5. Order Items
      for (final raw in _asMapList(pullData['order_items'])) {
        final id = raw['id'] as String?;
        final orderId = raw['order_id'] as String?;
        final serviceId = raw['service_id'] as String?;
        if (id == null || orderId == null || serviceId == null) continue;

        final orderExists =
            await _findById(txn, DatabaseTables.orders, orderId) != null;
        final serviceExists =
            await _findById(txn, DatabaseTables.services, serviceId) != null;
        if (!orderExists || !serviceExists) continue;

        final existing = await _findById(txn, DatabaseTables.orderItems, id);
        if (hasUnsyncedLocal(DatabaseTables.orderItems, id, existing)) continue;

        final map = <String, Object?>{
          'id': id,
          'order_id': orderId,
          'service_id': serviceId,
          'service_name_snapshot':
              (raw['service_name_snapshot'] as String?) ?? 'Layanan',
          'unit_type': (raw['unit_type'] as String?) == 'pcs' ? 'pcs' : 'kg',
          'weight_kg': _toDouble(raw['weight_kg'], 0),
          'quantity': math.max(0, _toInt(raw['quantity'], 0)),
          'unit_price': math.max(0, _toInt(raw['unit_price'], 0)),
          'subtotal': math.max(0, _toInt(raw['subtotal'], 0)),
          'notes': raw['notes'] as String?,
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
        };
        await _insertOrUpdateById(
          txn,
          DatabaseTables.orderItems,
          id,
          existing,
          map,
        );
        applied++;
      }

      // 6. Order Status Histories (Append-Only berdasarkan UUID)
      for (final raw in _asMapList(pullData['order_status_histories'])) {
        final id = raw['id'] as String?;
        final orderId = raw['order_id'] as String?;
        if (id == null || orderId == null) continue;

        final existing =
            await _findById(txn, DatabaseTables.orderStatusHistories, id);
        if (existing != null) continue;

        final orderExists =
            await _findById(txn, DatabaseTables.orders, orderId) != null;
        if (!orderExists) continue;

        final rawChangedBy = raw['changed_by'] as String?;
        final safeChangedBy =
            (rawChangedBy != null && knownUserIds.contains(rawChangedBy))
                ? rawChangedBy
                : null;

        await txn.insert(DatabaseTables.orderStatusHistories, {
          'id': id,
          'order_id': orderId,
          'previous_status': raw['previous_status'] as String?,
          'new_status': (raw['new_status'] as String?) ?? 'received',
          'changed_by': safeChangedBy,
          'changed_by_name': (raw['changed_by_name'] as String?) ?? 'Petugas',
          'notes': raw['notes'] as String?,
          'changed_at': _isoOrNow(raw['changed_at'], nowUtc),
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'sync_status': SyncStatus.synced.dbValue,
          'device_id': raw['device_id'] as String?,
        });
        applied++;
      }

      // 7. Payments (Append-Only Ledger berdasarkan UUID + Rekonsiliasi Order)
      final touchedPaymentOrderIds = <String>{};
      for (final raw in _asMapList(pullData['payments'])) {
        final id = raw['id'] as String?;
        final orderId = raw['order_id'] as String?;
        if (id == null || orderId == null) continue;

        final existing = await _findById(txn, DatabaseTables.payments, id);
        if (existing != null) continue;

        final orderExists =
            await _findById(txn, DatabaseTables.orders, orderId) != null;
        if (!orderExists) continue;

        final amount = _toInt(raw['amount'], 0);
        if (amount <= 0) continue;

        final rawReceivedBy = raw['received_by'] as String?;
        final safeReceivedBy =
            (rawReceivedBy != null && knownUserIds.contains(rawReceivedBy))
                ? rawReceivedBy
                : null;

        await txn.insert(DatabaseTables.payments, {
          'id': id,
          'outlet_id': (raw['outlet_id'] as String?) ?? fallbackOutletId,
          'order_id': orderId,
          'amount': amount,
          'payment_method':
              _normalizePaymentMethod(raw['payment_method'] as String?),
          'payment_type':
              _normalizePaymentType(raw['payment_type'] as String?),
          'payment_date': _isoOrNow(raw['payment_date'], nowUtc),
          'received_by': safeReceivedBy,
          'received_by_name': (raw['received_by_name'] as String?) ?? 'Kasir',
          'notes': raw['notes'] as String?,
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
          'device_id': raw['device_id'] as String?,
        });
        touchedPaymentOrderIds.add(orderId);
        applied++;
      }

      for (final orderId in touchedPaymentOrderIds) {
        await _reconcileOrderPaymentsInTxn(txn, orderId);
      }

      // 8. Expenses
      for (final raw in _asMapList(pullData['expenses'])) {
        final id = raw['id'] as String?;
        if (id == null) continue;
        final existing = await _findById(txn, DatabaseTables.expenses, id);
        if (hasUnsyncedLocal(DatabaseTables.expenses, id, existing)) continue;
        if (_isLocalVersionNewer(existing, raw)) continue;

        final amount = _toInt(raw['amount'], 0);
        if (amount <= 0) continue;

        final rawRecordedBy = raw['recorded_by'] as String?;
        final safeRecordedBy =
            (rawRecordedBy != null && knownUserIds.contains(rawRecordedBy))
                ? rawRecordedBy
                : null;

        final map = <String, Object?>{
          'id': id,
          'outlet_id': (raw['outlet_id'] as String?) ?? fallbackOutletId,
          'title': (raw['title'] as String?) ?? 'Pengeluaran',
          'category': (raw['category'] as String?) ?? 'lainnya',
          'amount': amount,
          'expense_date': _isoOrNow(raw['expense_date'], nowUtc),
          'recorded_by': safeRecordedBy,
          'recorded_by_name':
              (raw['recorded_by_name'] as String?) ?? 'Pengelola',
          'notes': raw['notes'] as String?,
          'created_at': _isoOrNow(raw['created_at'], nowUtc),
          'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
          'deleted_at': _nullableIso(raw['deleted_at']),
          'sync_status': SyncStatus.synced.dbValue,
          'sync_version': _toInt(raw['sync_version'], 1),
          'device_id': raw['device_id'] as String?,
        };
        await _insertOrUpdateById(txn, DatabaseTables.expenses, id, existing, map);
        applied++;
      }

      // 9. Settings (Upsert aman berdasarkan (outlet_id, setting_key))
      for (final raw in _asMapList(pullData['settings'])) {
        final key = raw['setting_key'] as String?;
        if (key == null || _localOnlySettingKeys.contains(key)) continue;

        final outletId = (raw['outlet_id'] as String?) ?? fallbackOutletId;
        final existingRows = await txn.query(
          DatabaseTables.settings,
          where: 'outlet_id = ? AND setting_key = ?',
          whereArgs: [outletId, key],
          limit: 1,
        );
        final existing = existingRows.isNotEmpty ? existingRows.first : null;
        if (existing != null &&
            hasUnsyncedLocal(
              DatabaseTables.settings,
              existing['id'] as String,
              existing,
            )) {
          continue;
        }

        if (existing == null) {
          await txn.insert(DatabaseTables.settings, {
            'id': (raw['id'] as String?) ?? _uuid.v4(),
            'outlet_id': outletId,
            'setting_key': key,
            'setting_value': '${raw['setting_value'] ?? ''}',
            'created_at': _isoOrNow(raw['created_at'], nowUtc),
            'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
            'sync_status': SyncStatus.synced.dbValue,
            'sync_version': _toInt(raw['sync_version'], 1),
          });
        } else {
          await txn.update(
            DatabaseTables.settings,
            {
              'setting_value': '${raw['setting_value'] ?? ''}',
              'updated_at': _isoOrNow(raw['updated_at'], nowUtc),
              'sync_status': SyncStatus.synced.dbValue,
              'sync_version': _toInt(raw['sync_version'], 1),
            },
            where: 'id = ?',
            whereArgs: [existing['id']],
          );
        }
        applied++;
      }

      // 10. Simpan penanda waktu sinkronisasi terakhir (`last_synced_at`)
      final serverTimeIso = _isoOrNow(pullData['server_time'], nowUtc);
      await _writeSettingInTxn(
        txn,
        outletId: fallbackOutletId,
        key: 'last_synced_at',
        value: serverTimeIso,
        nowUtc: nowUtc,
      );
    });

    return applied;
  }

  Future<void> _reconcileOrderPaymentsInTxn(
    Transaction txn,
    String orderId,
  ) async {
    final orderRow = await _findById(txn, DatabaseTables.orders, orderId);
    if (orderRow == null) return;

    final sumRows = await txn.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS total_paid FROM ${DatabaseTables.payments} WHERE order_id = ? AND deleted_at IS NULL',
      [orderId],
    );
    final sumPaid = (sumRows.first['total_paid'] as num?)?.toInt() ?? 0;
    final totalAmount = (orderRow['total_amount'] as num?)?.toInt() ?? 0;
    final remaining = math.max(0, totalAmount - sumPaid);
    final payStatus = sumPaid <= 0
        ? PaymentStatus.unpaid.dbValue
        : (sumPaid >= totalAmount
              ? PaymentStatus.paid.dbValue
              : PaymentStatus.partial.dbValue);

    await txn.update(
      DatabaseTables.orders,
      {
        'paid_amount': sumPaid,
        'remaining_amount': remaining,
        'payment_status': payStatus,
      },
      where: 'id = ?',
      whereArgs: [orderId],
    );
  }

  Future<Map<String, Object?>?> _findById(
    DatabaseExecutor exec,
    String table,
    String id,
  ) async {
    final rows = await exec.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> _insertOrUpdateById(
    Transaction txn,
    String table,
    String id,
    Map<String, Object?>? existing,
    Map<String, Object?> values,
  ) async {
    if (existing == null) {
      await txn.insert(table, values);
    } else {
      final updateMap = Map<String, Object?>.from(values)..remove('id');
      await txn.update(
        table,
        updateMap,
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  Future<String?> _readSettingValue(DatabaseExecutor exec, String key) async {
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

  Future<void> _writeSettingInTxn(
    Transaction txn, {
    required String outletId,
    required String key,
    required String value,
    required DateTime nowUtc,
  }) async {
    final rows = await txn.query(
      DatabaseTables.settings,
      columns: ['id'],
      where: 'outlet_id = ? AND setting_key = ?',
      whereArgs: [outletId, key],
      limit: 1,
    );
    if (rows.isEmpty) {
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
          'sync_status': SyncStatus.synced.dbValue,
        },
        where: 'id = ?',
        whereArgs: [rows.first['id']],
      );
    }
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

  static List<Map<String, dynamic>> _asMapList(Object? raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map<String, dynamic>>().toList();
  }

  static bool _isLocalVersionNewer(
    Map<String, Object?>? existing,
    Map<String, dynamic> remote,
  ) {
    if (existing == null) return false;
    final localVer = (existing['sync_version'] as num?)?.toInt() ?? 1;
    final remoteVer = _toInt(remote['sync_version'], 1);
    return localVer > remoteVer;
  }

  static int _toInt(Object? raw, int fallback) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw) ?? fallback;
    return fallback;
  }

  static double _toDouble(Object? raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? fallback;
    return fallback;
  }

  static int _toSqliteBool(Object? raw, {required int defaultVal}) {
    if (raw is bool) return raw ? 1 : 0;
    if (raw is num) return raw != 0 ? 1 : 0;
    if (raw is String) {
      final lower = raw.toLowerCase();
      if (lower == 'true' || lower == '1') return 1;
      if (lower == 'false' || lower == '0') return 0;
    }
    return defaultVal;
  }

  static String _isoOrNow(Object? raw, DateTime fallbackUtc) {
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toUtc().toIso8601String();
    }
    return fallbackUtc.toIso8601String();
  }

  static String? _nullableIso(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toUtc().toIso8601String();
    }
    return null;
  }

  static String _normalizePaymentStatus(String? raw) {
    if (raw == 'paid' || raw == 'partial' || raw == 'unpaid') return raw!;
    return 'unpaid';
  }

  static String _normalizePaymentMethod(String? raw) {
    if (raw == 'cash' || raw == 'transfer' || raw == 'qris') return raw!;
    return 'cash';
  }

  static String _normalizePaymentType(String? raw) {
    if (raw == 'dp' ||
        raw == 'partial' ||
        raw == 'settlement' ||
        raw == 'full') {
      return raw!;
    }
    return 'partial';
  }

  static String _describeDioError(DioException e) {
    if (e.response?.statusCode == 401) {
      return 'Token sesi server kedaluwarsa (401). Silakan login ulang.';
    }
    if (e.response?.statusCode != null) {
      return 'Kesalahan respons server (HTTP ${e.response?.statusCode}).';
    }
    return 'Tidak dapat menjangkau server (${e.type.name}).';
  }
}
