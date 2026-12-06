import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Exception validasi bisnis pada modul Pembayaran.
class PaymentValidationException implements Exception {
  const PaymentValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Hasil pencatatan pembayaran baru (termasuk nominal kembalian jika tunai berlebih).
class RecordedPaymentResult {
  const RecordedPaymentResult({
    required this.payment,
    required this.updatedOrder,
    required this.changeAmount,
  });

  final PaymentModel payment;
  final OrderModel updatedOrder;
  final int changeAmount;
}

/// Item riwayat pembayaran yang diperkaya informasi nomor order & nama pelanggan.
class PaymentHistoryEntry {
  const PaymentHistoryEntry({
    required this.payment,
    required this.orderNumber,
    required this.customerName,
    required this.customerPhone,
    required this.orderTotalAmount,
    required this.orderRemainingAmount,
    required this.orderPaymentStatus,
  });

  final PaymentModel payment;
  final String orderNumber;
  final String customerName;
  final String customerPhone;
  final int orderTotalAmount;
  final int orderRemainingAmount;
  final PaymentStatus orderPaymentStatus;
}

/// Ringkasan agregat pembayaran per metode & sisa piutang belum lunas.
class PaymentOverviewSummary {
  const PaymentOverviewSummary({
    required this.totalReceivedAmount,
    required this.cashAmount,
    required this.transferAmount,
    required this.qrisAmount,
    required this.unpaidOrdersCount,
    required this.totalReceivableAmount,
  });

  final int totalReceivedAmount;
  final int cashAmount;
  final int transferAmount;
  final int qrisAmount;
  final int unpaidOrdersCount;
  final int totalReceivableAmount;
}

/// Repository Offline-First untuk buku besar `payments` (Append-Only).
/// Riwayat pembayaran tidak pernah dihapus ketika pesanan diedit.
class PaymentRepository {
  const PaymentRepository(this._dbHelper);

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

  /// Mencatat pembayaran baru (DP, Sebagian, Pelunasan, atau Lunas Langsung) secara atomik.
  Future<RecordedPaymentResult> recordPayment({
    required String orderId,
    required int tenderedAmount,
    required PaymentMethod paymentMethod,
    PaymentType? explicitType,
    DateTime? paymentDate,
    String? notes,
    String? staffUserId,
    required String staffName,
    String? deviceId,
  }) async {
    if (tenderedAmount <= 0) {
      throw const PaymentValidationException(
        'Nominal pembayaran harus lebih besar dari Rp0.',
      );
    }

    final now = DateTime.now().toUtc();
    final effectiveDate = (paymentDate ?? now).toUtc();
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
        throw const PaymentValidationException('Data pesanan tidak ditemukan.');
      }

      final order = OrderModel.fromMap(orderRows.first);

      // Hitung akumulasi pembayaran aktif yang sudah ada di buku besar `payments`
      final sumRows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS paid_sum FROM ${DatabaseTables.payments} WHERE order_id = ? AND deleted_at IS NULL',
        [orderId],
      );
      final currentPaid = (sumRows.first['paid_sum'] as num?)?.toInt() ?? 0;
      final currentRemaining = math.max(0, order.totalAmount - currentPaid);

      if (currentRemaining <= 0) {
        throw PaymentValidationException(
          'Pesanan ${order.orderNumber} sudah berstatus Lunas.',
        );
      }

      final recordedAmount = math.min(tenderedAmount, currentRemaining);
      final changeAmount = math.max(0, tenderedAmount - currentRemaining);
      final newPaidTotal = currentPaid + recordedAmount;
      final newRemaining = math.max(0, order.totalAmount - newPaidTotal);
      final newPaymentStatus = PaymentStatus.fromAmounts(
        totalAmount: order.totalAmount,
        paidAmount: newPaidTotal,
      );

      final PaymentType resolvedType;
      if (explicitType != null) {
        resolvedType = explicitType;
      } else if (currentPaid == 0 && newRemaining == 0) {
        resolvedType = PaymentType.full;
      } else if (currentPaid == 0 && newRemaining > 0) {
        resolvedType = PaymentType.dp;
      } else if (newRemaining == 0) {
        resolvedType = PaymentType.settlement;
      } else {
        resolvedType = PaymentType.partial;
      }

      final effectiveDevice =
          deviceId ?? order.deviceId ?? AppConstants.defaultDeviceCode;

      final payment = PaymentModel(
        id: _uuid.v4(),
        outletId: order.outletId,
        orderId: order.id,
        amount: recordedAmount,
        paymentMethod: paymentMethod,
        paymentType: resolvedType,
        paymentDate: effectiveDate,
        receivedBy: staffUserId,
        receivedByName: staffName,
        notes: cleanNotes,
        createdAt: now,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: 1,
        deviceId: effectiveDevice,
      );

      await txn.insert(DatabaseTables.payments, payment.toMap());
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.payments,
        entityId: payment.id,
        action: 'upsert',
        payload: payment.toMap(),
      );

      final updatedOrder = order.copyWith(
        paidAmount: newPaidTotal,
        remainingAmount: newRemaining,
        paymentStatus: newPaymentStatus,
        updatedAt: now,
        syncStatus: SyncStatus.pending,
        syncVersion: order.syncVersion + 1,
      );

      await txn.update(
        DatabaseTables.orders,
        updatedOrder.toMap(),
        where: 'id = ?',
        whereArgs: [order.id],
      );
      await _dbHelper.enqueueSyncOperation(
        executor: txn,
        entityType: DatabaseTables.orders,
        entityId: updatedOrder.id,
        action: 'upsert',
        payload: updatedOrder.toMap(),
      );

      return RecordedPaymentResult(
        payment: payment,
        updatedOrder: updatedOrder,
        changeAmount: changeAmount,
      );
    });
  }

  /// Mengambil daftar pesanan yang belum lunas (`unpaid` atau `partial`).
  Future<List<OrderModel>> getUnpaidOrders({
    String? outletId,
    String searchQuery = '',
    PaymentStatus? statusFilter,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final whereParts = <String>['outlet_id = ?', 'deleted_at IS NULL'];
    final args = <Object?>[targetOutletId];

    if (statusFilter != null && statusFilter != PaymentStatus.paid) {
      whereParts.add('payment_status = ?');
      args.add(statusFilter.dbValue);
    } else {
      whereParts.add("payment_status IN ('unpaid', 'partial')");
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
      orderBy: 'remaining_amount DESC, transaction_date DESC',
    );
    return rows.map(OrderModel.fromMap).toList();
  }

  /// Mengambil riwayat pembayaran lengkap beserta konteks pesanan & pelanggan.
  Future<List<PaymentHistoryEntry>> getPaymentHistory({
    String? outletId,
    String searchQuery = '',
    PaymentMethod? methodFilter,
  }) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final whereParts = <String>[
      'p.outlet_id = ?',
      'p.deleted_at IS NULL',
      'o.deleted_at IS NULL',
    ];
    final args = <Object?>[targetOutletId];

    if (methodFilter != null) {
      whereParts.add('p.payment_method = ?');
      args.add(methodFilter.dbValue);
    }

    final keyword = searchQuery.trim();
    if (keyword.isNotEmpty) {
      final pattern = '%$keyword%';
      whereParts.add(
        '(o.order_number LIKE ? OR o.customer_name_snapshot LIKE ? OR COALESCE(p.notes, \'\') LIKE ?)',
      );
      args.addAll([pattern, pattern, pattern]);
    }

    final rows = await db.rawQuery(
      '''
      SELECT p.*,
             o.order_number,
             o.customer_name_snapshot,
             o.customer_phone_snapshot,
             o.total_amount AS order_total_amount,
             o.remaining_amount AS order_remaining_amount,
             o.payment_status AS order_payment_status
      FROM ${DatabaseTables.payments} p
      INNER JOIN ${DatabaseTables.orders} o ON o.id = p.order_id
      WHERE ${whereParts.join(' AND ')}
      ORDER BY p.payment_date DESC, p.created_at DESC
      ''',
      args,
    );

    return rows.map((row) {
      return PaymentHistoryEntry(
        payment: PaymentModel.fromMap(row),
        orderNumber: row['order_number'] as String,
        customerName: row['customer_name_snapshot'] as String,
        customerPhone: row['customer_phone_snapshot'] as String? ?? '',
        orderTotalAmount: (row['order_total_amount'] as num).toInt(),
        orderRemainingAmount: (row['order_remaining_amount'] as num).toInt(),
        orderPaymentStatus: PaymentStatus.fromDb(
          row['order_payment_status'] as String?,
        ),
      );
    }).toList();
  }

  /// Menghitung ringkasan total uang diterima per metode & total piutang belum lunas.
  Future<PaymentOverviewSummary> getOverviewSummary({String? outletId}) async {
    final db = await _dbHelper.database;
    final targetOutletId = await _resolveOutletId(outletId);

    final methodRows = await db.rawQuery(
      '''
      SELECT payment_method, COALESCE(SUM(amount), 0) AS total_amount
      FROM ${DatabaseTables.payments}
      WHERE outlet_id = ? AND deleted_at IS NULL
      GROUP BY payment_method
      ''',
      [targetOutletId],
    );

    int cash = 0;
    int transfer = 0;
    int qris = 0;
    for (final row in methodRows) {
      final method = PaymentMethod.fromDb(row['payment_method'] as String?);
      final amt = (row['total_amount'] as num?)?.toInt() ?? 0;
      switch (method) {
        case PaymentMethod.cash:
          cash += amt;
        case PaymentMethod.transfer:
          transfer += amt;
        case PaymentMethod.qris:
          qris += amt;
      }
    }

    final unpaidAgg = await db.rawQuery(
      '''
      SELECT COUNT(*) AS cnt, COALESCE(SUM(remaining_amount), 0) AS rem_sum
      FROM ${DatabaseTables.orders}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND payment_status IN ('unpaid', 'partial')
      ''',
      [targetOutletId],
    );

    return PaymentOverviewSummary(
      totalReceivedAmount: cash + transfer + qris,
      cashAmount: cash,
      transferAmount: transfer,
      qrisAmount: qris,
      unpaidOrdersCount: (unpaidAgg.first['cnt'] as num?)?.toInt() ?? 0,
      totalReceivableAmount: (unpaidAgg.first['rem_sum'] as num?)?.toInt() ?? 0,
    );
  }
}
