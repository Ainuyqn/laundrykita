import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/formatters.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';
import '../services/order_pricing_calculator.dart';

/// Kriteria pencarian dan pemfilteran daftar pesanan laundry.
class OrderFilterCriteria {
  const OrderFilterCriteria({
    this.searchQuery = '',
    this.laundryStatus,
    this.paymentStatus,
  });

  final String searchQuery;
  final LaundryStatus? laundryStatus;
  final PaymentStatus? paymentStatus;

  OrderFilterCriteria copyWith({
    String? searchQuery,
    LaundryStatus? laundryStatus,
    bool clearLaundryStatus = false,
    PaymentStatus? paymentStatus,
    bool clearPaymentStatus = false,
  }) {
    return OrderFilterCriteria(
      searchQuery: searchQuery ?? this.searchQuery,
      laundryStatus: clearLaundryStatus
          ? null
          : (laundryStatus ?? this.laundryStatus),
      paymentStatus: clearPaymentStatus
          ? null
          : (paymentStatus ?? this.paymentStatus),
    );
  }
}

/// Repository Offline-First untuk transaksi pesanan laundry (`orders`, `order_items`,
/// `order_status_histories` awal, dan `payments` awal) di SQLite lokal.
class OrderRepository {
  const OrderRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;
  static const Uuid _uuid = Uuid();

  Future<String> _resolveOutletId(String? outletId) async {
    if (outletId != null && outletId.isNotEmpty) {
      return outletId;
    }
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.outlets,
      columns: ['id'],
      where: 'deleted_at IS NULL AND is_active = 1',
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return rows.first['id'] as String;
    }
    return InitialLocalSeeder.defaultOutletId;
  }

  Future<(String deviceCode, bool multiDeviceOrderCode)> _loadOrderCodeConfig(
    String outletId,
  ) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      DatabaseTables.settings,
      where: 'outlet_id = ? AND setting_key IN (?, ?)',
      whereArgs: [outletId, 'device_code', 'multi_device_order_code'],
    );
    String deviceCode = AppConstants.defaultDeviceCode;
    bool multiDevice = false;
    for (final row in rows) {
      final key = row['setting_key'] as String?;
      final val = (row['setting_value'] as String? ?? '').trim();
      if (key == 'device_code' && val.isNotEmpty) {
        deviceCode = val.toUpperCase();
      } else if (key == 'multi_device_order_code') {
        multiDevice = val.toLowerCase() == 'true';
      }
    }
    return (deviceCode, multiDevice);
  }

  /// Menampilkan pratinjau nomor order berikutnya tanpa mengubah sequence di database.
  Future<String> previewNextOrderNumber({
    String? outletId,
    DateTime? transactionDate,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);
    final (deviceCode, multiDevice) = await _loadOrderCodeConfig(targetOutletId);
    final dt = transactionDate ?? DateTime.now();
    final dateToken = AppFormatters.orderDateToken(dt);

    final rows = await db.query(
      DatabaseTables.orderSequences,
      columns: ['last_sequence'],
      where: 'outlet_id = ? AND device_code = ? AND date_token = ?',
      whereArgs: [targetOutletId, deviceCode, dateToken],
      limit: 1,
    );

    final nextSeq = rows.isEmpty
        ? 1
        : ((rows.first['last_sequence'] as num).toInt() + 1);
    final seqPart = nextSeq.toString().padLeft(4, '0');
    if (multiDevice) {
      return '${AppConstants.orderPrefix}-$dateToken-$deviceCode-$seqPart';
    }
    return '${AppConstants.orderPrefix}-$dateToken-$seqPart';
  }

  /// Menyimpan transaksi laundry baru secara atomik ke SQLite + antrean sinkronisasi.
  Future<OrderDetailBundle> createOrder({
    String? outletId,
    required CustomerModel customer,
    required List<DraftOrderItemInput> items,
    int additionalFee = 0,
    String? additionalFeeNote,
    int discountAmount = 0,
    int initialPaymentAmount = 0,
    PaymentMethod paymentMethod = PaymentMethod.cash,
    String? paymentNotes,
    DateTime? transactionDate,
    DateTime? estimatedCompletionAt,
    String? notes,
    String? staffUserId,
    String staffName = 'Kasir',
  }) async {
    final calc = OrderPricingCalculator.validateAndCalculate(
      customer: customer,
      items: items,
      additionalFee: additionalFee,
      discountAmount: discountAmount,
      initialPaymentAmount: initialPaymentAmount,
    );

    final targetOutletId = await _resolveOutletId(outletId ?? customer.outletId);
    final (deviceCode, multiDevice) = await _loadOrderCodeConfig(targetOutletId);
    final txDate = (transactionDate ?? DateTime.now()).toUtc();
    final estDate = (estimatedCompletionAt ??
            txDate.add(Duration(hours: calc.maxEstimatedHours)))
        .toUtc();
    final now = DateTime.now().toUtc();

    final cleanAddFeeNote =
        (additionalFeeNote == null || additionalFeeNote.trim().isEmpty)
            ? null
            : additionalFeeNote.trim();
    final cleanOrderNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();
    final cleanPayNotes =
        (paymentNotes == null || paymentNotes.trim().isEmpty)
            ? null
            : paymentNotes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final orderNumber = await _dbHelper.generateNextOrderNumber(
        executor: txn,
        outletId: targetOutletId,
        deviceCode: deviceCode,
        transactionDate: txDate,
        includeDeviceCode: multiDevice,
      );

      final orderId = _uuid.v4();
      final order = OrderModel(
        id: orderId,
        outletId: targetOutletId,
        orderNumber: orderNumber,
        customerId: customer.id,
        customerNameSnapshot: customer.name,
        customerPhoneSnapshot: customer.phone,
        createdBy: staffUserId,
        createdByName: staffName,
        transactionDate: txDate,
        estimatedCompletionAt: estDate,
        laundryStatus: LaundryStatus.received,
        subtotalAmount: calc.servicesSubtotal,
        additionalFee: calc.additionalFee,
        additionalFeeNote: cleanAddFeeNote,
        discountAmount: calc.discountAmount,
        totalAmount: calc.grandTotal,
        paidAmount: calc.recordedPaidAmount,
        remainingAmount: calc.remainingAmount,
        paymentStatus: calc.paymentStatus,
        notes: cleanOrderNotes,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
        deviceId: deviceCode,
      );

      await txn.insert(DatabaseTables.orders, order.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orders,
        entityId: order.id,
        action: 'upsert',
        payload: order.toMap(),
      );

      final savedItems = <OrderItemModel>[];
      for (var i = 0; i < items.length; i++) {
        final draft = items[i];
        final itemModel = OrderItemModel(
          id: _uuid.v4(),
          orderId: orderId,
          serviceId: draft.service.id,
          serviceNameSnapshot: draft.service.name,
          unitType: draft.service.unitType,
          weightKg: draft.service.unitType == ServiceUnitType.kg
              ? draft.weightKg
              : 0.0,
          quantity: draft.service.unitType == ServiceUnitType.pcs
              ? draft.quantity
              : draft.quantity,
          unitPrice: draft.service.price,
          subtotal: calc.itemSubtotals[i],
          notes: (draft.notes == null || draft.notes!.trim().isEmpty)
              ? null
              : draft.notes!.trim(),
          createdAt: now,
          updatedAt: now,
          syncStatus: SyncStatus.pending,
          syncVersion: 1,
        );
        await txn.insert(DatabaseTables.orderItems, itemModel.toMap());
        await _dbHelper.enqueueSyncOperation(
          executor: txn,
          entityType: DatabaseTables.orderItems,
          entityId: itemModel.id,
          action: 'upsert',
          payload: itemModel.toMap(),
        );
        savedItems.add(itemModel);
      }

      final initialHistory = OrderStatusHistoryModel(
        id: _uuid.v4(),
        orderId: orderId,
        previousStatus: null,
        newStatus: LaundryStatus.received,
        changedBy: staffUserId,
        changedByName: staffName,
        notes: 'Pesanan diterima di kasir',
        changedAt: txDate,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        deviceId: deviceCode,
      );
      await txn.insert(
        DatabaseTables.orderStatusHistories,
        initialHistory.toMap(),
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orderStatusHistories,
        entityId: initialHistory.id,
        action: 'upsert',
        payload: initialHistory.toMap(),
      );

      final savedPayments = <PaymentModel>[];
      if (calc.recordedPaidAmount > 0) {
        final payment = PaymentModel(
          id: _uuid.v4(),
          outletId: targetOutletId,
          orderId: orderId,
          amount: calc.recordedPaidAmount,
          paymentMethod: paymentMethod,
          paymentType: calc.suggestedPaymentType,
          paymentDate: txDate,
          receivedBy: staffUserId,
          receivedByName: staffName,
          notes: cleanPayNotes ?? 'Pembayaran awal transaksi',
          createdAt: now,
          updatedAt: now,
          syncStatus: SyncStatus.pending,
          syncVersion: 1,
          deviceId: deviceCode,
        );
        await txn.insert(DatabaseTables.payments, payment.toMap());
        await _dbHelper.enqueueSyncOperation(
          executor: txn,
          entityType: DatabaseTables.payments,
          entityId: payment.id,
          action: 'upsert',
          payload: payment.toMap(),
        );
        savedPayments.add(payment);
      }

      return OrderDetailBundle(
        order: order,
        items: savedItems,
        statusHistories: [initialHistory],
        payments: savedPayments,
      );
    });
  }

  /// Mengambil daftar pesanan berdasarkan filter pencarian, status proses, dan status pembayaran.
  Future<List<OrderModel>> getOrders({
    String? outletId,
    OrderFilterCriteria filter = const OrderFilterCriteria(),
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final whereParts = <String>['outlet_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[targetOutletId];

    if (filter.laundryStatus != null) {
      whereParts.add('laundry_status = ?');
      args.add(filter.laundryStatus!.dbValue);
    }
    if (filter.paymentStatus != null) {
      whereParts.add('payment_status = ?');
      args.add(filter.paymentStatus!.dbValue);
    }

    final keyword = filter.searchQuery.trim();
    if (keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      whereParts.add(
        '(order_number LIKE ? OR customer_name_snapshot LIKE ? OR customer_phone_snapshot LIKE ?)',
      );
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.query(
      DatabaseTables.orders,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'transaction_date DESC, created_at DESC',
    );

    return rows.map(OrderModel.fromMap).toList();
  }

  /// Mengambil detail pesanan lengkap beserta item, histori status, dan riwayat pembayarannya.
  Future<OrderDetailBundle?> getOrderDetail(String orderId) async {
    final db = await _dbHelper.database;

    final orderRows = await db.query(
      DatabaseTables.orders,
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [orderId],
      limit: 1,
    );
    if (orderRows.isEmpty) return null;

    final order = OrderModel.fromMap(orderRows.first);

    final itemRows = await db.query(
      DatabaseTables.orderItems,
      where: 'order_id = ? AND deleted_at IS NULL',
      whereArgs: [orderId],
      orderBy: 'created_at ASC',
    );
    final historyRows = await db.query(
      DatabaseTables.orderStatusHistories,
      where: 'order_id = ?',
      whereArgs: [orderId],
      orderBy: 'changed_at DESC, created_at DESC',
    );
    final paymentRows = await db.query(
      DatabaseTables.payments,
      where: 'order_id = ? AND deleted_at IS NULL',
      whereArgs: [orderId],
      orderBy: 'payment_date ASC, created_at ASC',
    );

    return OrderDetailBundle(
      order: order,
      items: itemRows.map(OrderItemModel.fromMap).toList(),
      statusHistories: historyRows.map(OrderStatusHistoryModel.fromMap).toList(),
      payments: paymentRows.map(PaymentModel.fromMap).toList(),
    );
  }

  /// Mengedit biaya tambahan, diskon, estimasi selesai, atau catatan pesanan
  /// TANPA PERNAH menghapus riwayat pembayaran (`payments`) yang sudah ada!
  Future<OrderModel> updateOrderDetails({
    required String orderId,
    required int additionalFee,
    String? additionalFeeNote,
    required int discountAmount,
    required DateTime estimatedCompletionAt,
    String? notes,
  }) async {
    if (additionalFee < 0 || discountAmount < 0) {
      throw const OrderValidationException(
        'Biaya tambahan dan diskon tidak boleh negatif.',
      );
    }

    final now = DateTime.now().toUtc();
    final cleanAddNote =
        (additionalFeeNote == null || additionalFeeNote.trim().isEmpty)
            ? null
            : additionalFeeNote.trim();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    return _dbHelper.runInTransaction((txn) async {
      final orderRows = await txn.query(
        DatabaseTables.orders,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) {
        throw const OrderValidationException('Pesanan tidak ditemukan.');
      }
      final existing = OrderModel.fromMap(orderRows.first);

      if (discountAmount > (existing.subtotalAmount + additionalFee)) {
        throw const OrderValidationException(
          'Diskon tidak boleh melebihi total layanan ditambah biaya tambahan.',
        );
      }

      final newGrandTotal =
          existing.subtotalAmount + additionalFee - discountAmount;
      if (newGrandTotal <= 0) {
        throw const OrderValidationException(
          'Total tagihan pesanan harus lebih dari Rp0.',
        );
      }

      // Hitung ulang total pembayaran dari tabel `payments` yang TIDAK DIHAPUS
      final payAgg = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS total_paid FROM ${DatabaseTables.payments} WHERE order_id = ? AND deleted_at IS NULL',
        [orderId],
      );
      final actualPaid = (payAgg.first['total_paid'] as num?)?.toInt() ?? 0;
      final newRemaining = math.max(0, newGrandTotal - actualPaid);
      final newPayStatus = PaymentStatus.fromAmounts(
        totalAmount: newGrandTotal,
        paidAmount: actualPaid,
      );

      final updated = existing.copyWith(
        additionalFee: additionalFee,
        additionalFeeNote: cleanAddNote,
        discountAmount: discountAmount,
        totalAmount: newGrandTotal,
        paidAmount: actualPaid,
        remainingAmount: newRemaining,
        paymentStatus: newPayStatus,
        estimatedCompletionAt: estimatedCompletionAt.toUtc(),
        notes: cleanNotes,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.orders,
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [orderId],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orders,
        entityId: updated.id,
        action: 'upsert',
        payload: updated.toMap(),
      );

      return updated;
    });
  }

  /// Membaca konfigurasi apakah transisi status wajib berurutan ketat (+1 tahap).
  Future<bool> isStrictStatusTransitionEnabled({String? outletId}) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);
    final rows = await db.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'outlet_id = ? AND setting_key = ?',
      whereArgs: [targetOutletId, 'strict_status_transition'],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    return (rows.first['setting_value'] as String? ?? '')
            .trim()
            .toLowerCase() ==
        'true';
  }

  /// Mengubah konfigurasi aturan transisi status berurutan ketat di SQLite `settings`.
  Future<void> setStrictStatusTransition({
    String? outletId,
    required bool enabled,
  }) async {
    final targetOutletId = await _resolveOutletId(outletId);
    final now = DateTime.now().toUtc();

    await _dbHelper.runInTransaction((txn) async {
      final existing = await txn.query(
        DatabaseTables.settings,
        where: 'outlet_id = ? AND setting_key = ?',
        whereArgs: [targetOutletId, 'strict_status_transition'],
        limit: 1,
      );

      if (existing.isEmpty) {
        final model = SettingModel(
          id: _uuid.v4(),
          outletId: targetOutletId,
          settingKey: 'strict_status_transition',
          settingValue: enabled ? 'true' : 'false',
          createdAt: now,
          updatedAt: now,
          syncStatus: SyncStatus.pending,
        );
        await txn.insert(DatabaseTables.settings, model.toMap());
      } else {
        final prev = SettingModel.fromMap(existing.first);
        final updatedMap = {
          'setting_value': enabled ? 'true' : 'false',
          'updated_at': now.toIso8601String(),
          'sync_status': SyncStatus.pending.dbValue,
          'sync_version': prev.syncVersion + 1,
        };
        await txn.update(
          DatabaseTables.settings,
          updatedMap,
          where: 'id = ?',
          whereArgs: [prev.id],
        );
      }
    });
  }

  /// Menghitung daftar target status pengerjaan yang diizinkan berdasarkan aturan transisi & role.
  static List<LaundryStatus> getAllowedNextStatuses(
    LaundryStatus current, {
    required bool strictSequential,
    UserRole role = UserRole.owner,
  }) {
    if (current == LaundryStatus.completed) {
      return const [];
    }

    List<LaundryStatus> candidates;
    if (strictSequential) {
      candidates = LaundryStatus.values
          .where((target) => target.stepOrder == current.stepOrder + 1)
          .toList();
    } else {
      final forward = LaundryStatus.values.where(
        (target) => target.stepOrder > current.stepOrder,
      );
      final backwardCorrection =
          current.stepOrder < LaundryStatus.pickedUp.stepOrder
              ? LaundryStatus.values.where(
                  (target) => target.stepOrder == current.stepOrder - 1,
                )
              : const <LaundryStatus>[];
      // Utamakan langkah maju (+1 dst.) di urutan pertama, baru koreksi mundur di akhir
      candidates = [...forward, ...backwardCorrection];
    }

    // Kasir berfokus pada penyerahan di meja depan (Siap Diambil -> Sudah Diambil -> Selesai)
    if (role == UserRole.kasir) {
      candidates = candidates
          .where((t) => t.stepOrder >= LaundryStatus.readyForPickup.stepOrder)
          .toList();
    }

    return List.unmodifiable(candidates);
  }

  /// Memperbarui status pengerjaan laundry secara atomik, mencatat `order_status_histories`,
  /// dan menjaga status pembayaran tetap terpisah 100%.
  Future<OrderDetailBundle> updateLaundryStatus({
    required String orderId,
    required LaundryStatus newStatus,
    String? notes,
    String? staffUserId,
    required String staffName,
    UserRole staffRole = UserRole.owner,
    DateTime? changedAt,
  }) async {
    final now = DateTime.now().toUtc();
    final effectiveChangedAt = (changedAt ?? now).toUtc();
    final cleanNotes =
        (notes == null || notes.trim().isEmpty) ? null : notes.trim();

    await _dbHelper.runInTransaction((txn) async {
      final orderRows = await txn.query(
        DatabaseTables.orders,
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [orderId],
        limit: 1,
      );
      if (orderRows.isEmpty) {
        throw const OrderValidationException('Pesanan tidak ditemukan.');
      }

      final existing = OrderModel.fromMap(orderRows.first);

      final settingRows = await txn.query(
        DatabaseTables.settings,
        columns: ['setting_value'],
        where: 'outlet_id = ? AND setting_key = ?',
        whereArgs: [existing.outletId, 'strict_status_transition'],
        limit: 1,
      );
      final strict = settingRows.isNotEmpty &&
          (settingRows.first['setting_value'] as String? ?? '')
                  .trim()
                  .toLowerCase() ==
              'true';

      final allowed = getAllowedNextStatuses(
        existing.laundryStatus,
        strictSequential: strict,
        role: staffRole,
      );
      if (!allowed.contains(newStatus)) {
        throw OrderValidationException(
          strict
              ? 'Transisi dari "${existing.laundryStatus.label}" ke "${newStatus.label}" tidak diizinkan pada mode berurutan ketat.'
              : 'Transisi dari "${existing.laundryStatus.label}" ke "${newStatus.label}" tidak diizinkan.',
        );
      }

      final DateTime? newPickedUpAt =
          (newStatus == LaundryStatus.pickedUp ||
                  newStatus == LaundryStatus.completed)
              ? (existing.pickedUpAt ?? effectiveChangedAt)
              : existing.pickedUpAt;

      final updatedOrder = existing.copyWith(
        laundryStatus: newStatus,
        pickedUpAt: newPickedUpAt,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: existing.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.orders,
        updatedOrder.toMap(),
        where: 'id = ?',
        whereArgs: [orderId],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orders,
        entityId: updatedOrder.id,
        action: 'upsert',
        payload: updatedOrder.toMap(),
      );

      final history = OrderStatusHistoryModel(
        id: _uuid.v4(),
        orderId: orderId,
        previousStatus: existing.laundryStatus,
        newStatus: newStatus,
        changedBy: staffUserId,
        changedByName: staffName,
        notes: cleanNotes,
        changedAt: effectiveChangedAt,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        deviceId: existing.deviceId ?? AppConstants.defaultDeviceCode,
      );

      await txn.insert(DatabaseTables.orderStatusHistories, history.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orderStatusHistories,
        entityId: history.id,
        action: 'upsert',
        payload: history.toMap(),
      );
    });

    return (await getOrderDetail(orderId))!;
  }

  /// Mengambil daftar pesanan untuk papan Proses Laundry (diurutkan berdasarkan estimasi selesai terdekat).
  Future<List<OrderModel>> getWorkshopOrders({
    String? outletId,
    String searchQuery = '',
    LaundryStatus? statusFilter,
    bool includeCompleted = false,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final whereParts = <String>['outlet_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[targetOutletId];

    if (statusFilter != null) {
      whereParts.add('laundry_status = ?');
      args.add(statusFilter.dbValue);
    } else if (!includeCompleted) {
      whereParts.add("laundry_status NOT IN ('picked_up', 'completed')");
    }

    final keyword = searchQuery.trim();
    if (keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      whereParts.add(
        '(order_number LIKE ? OR customer_name_snapshot LIKE ? OR customer_phone_snapshot LIKE ?)',
      );
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.query(
      DatabaseTables.orders,
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'estimated_completion_at ASC, transaction_date ASC',
    );

    return rows.map(OrderModel.fromMap).toList();
  }

  /// Menghitung jumlah pesanan pada masing-masing dari 9 tahapan proses laundry.
  Future<Map<LaundryStatus, int>> getLaundryStatusCounts({
    String? outletId,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final rows = await db.rawQuery(
      '''
      SELECT laundry_status, COUNT(*) AS total
      FROM ${DatabaseTables.orders}
      WHERE outlet_id = ? AND deleted_at IS NULL
      GROUP BY laundry_status
      ''',
      [targetOutletId],
    );

    final counts = <LaundryStatus, int>{
      for (final s in LaundryStatus.values) s: 0,
    };
    for (final row in rows) {
      final st = LaundryStatus.fromDb(row['laundry_status'] as String?);
      counts[st] = (row['total'] as num?)?.toInt() ?? 0;
    }
    return counts;
  }
}
