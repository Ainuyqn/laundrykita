import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../database/seeders/initial_local_seeder.dart';
import '../models/models.dart';

/// Repository analitik dan pelaporan bisnis LaundryKita langsung dari SQLite lokal.
/// Seluruh angka dihitung dari database nyata tanpa data dummy.
class ReportRepository {
  const ReportRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<ComprehensiveReportBundle> generateReport({
    String? outletId,
    ReportFilterState filter = const ReportFilterState(),
    DateTime? referenceNow,
  }) async {
    final db = await _dbHelper.database;
    final refTime = (referenceNow ?? DateTime.now()).toLocal();

    // 1. Identitas Outlet
    final outletRows = (outletId != null && outletId.isNotEmpty)
        ? await db.query(
            DatabaseTables.outlets,
            where: 'id = ?',
            whereArgs: [outletId],
            limit: 1,
          )
        : await db.query(
            DatabaseTables.outlets,
            where: 'deleted_at IS NULL AND is_active = 1',
            orderBy: 'created_at ASC',
            limit: 1,
          );

    String targetOutletId = InitialLocalSeeder.defaultOutletId;
    String outletName = 'LaundryKita Utama';
    String outletAddress = '-';
    String outletPhone = '-';

    if (outletRows.isNotEmpty) {
      final outlet = OutletModel.fromMap(outletRows.first);
      targetOutletId = outlet.id;
      outletName = outlet.name;
      outletAddress = outlet.address ?? '-';
      outletPhone = outlet.phone ?? '-';
    }

    // 2. Rentang waktu periode (lokal -> ISO-8601 UTC)
    final (startLocal, endExclusiveLocal) = filter.resolveLocalRange(refTime);
    final endInclusiveLocal = endExclusiveLocal.subtract(
      const Duration(seconds: 1),
    );
    final startUtc = startLocal.toUtc().toIso8601String();
    final endUtc = endExclusiveLocal.toUtc().toIso8601String();

    // 3. Laporan Transaksi dalam periode
    final orderRows = await db.query(
      DatabaseTables.orders,
      where:
          'outlet_id = ? AND deleted_at IS NULL AND transaction_date >= ? AND transaction_date < ?',
      whereArgs: [targetOutletId, startUtc, endUtc],
      orderBy: 'transaction_date DESC, created_at DESC',
    );
    final periodOrders = orderRows.map(OrderModel.fromMap).toList();

    int grossOrderValueTotal = 0;
    int totalDiscountGiven = 0;
    int totalAdditionalFee = 0;
    for (final o in periodOrders) {
      grossOrderValueTotal += o.totalAmount;
      totalDiscountGiven += o.discountAmount;
      totalAdditionalFee += o.additionalFee;
    }

    // 4. Laporan Pendapatan & Pembayaran per Metode dalam periode
    final paymentAggRows = await db.rawQuery(
      '''
      SELECT payment_method, COUNT(*) AS tx_count, COALESCE(SUM(amount), 0) AS sum_amount
      FROM ${DatabaseTables.payments}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND payment_date >= ? AND payment_date < ?
      GROUP BY payment_method
      ''',
      [targetOutletId, startUtc, endUtc],
    );

    int revenueCollectedTotal = 0;
    final methodMap = <PaymentMethod, PaymentMethodReportBreakdown>{
      for (final m in PaymentMethod.values)
        m: PaymentMethodReportBreakdown(
          method: m,
          transactionsCount: 0,
          totalAmount: 0,
        ),
    };

    for (final row in paymentAggRows) {
      final method = PaymentMethod.fromDb(row['payment_method'] as String?);
      final count = (row['tx_count'] as num?)?.toInt() ?? 0;
      final sum = (row['sum_amount'] as num?)?.toInt() ?? 0;
      revenueCollectedTotal += sum;
      methodMap[method] = PaymentMethodReportBreakdown(
        method: method,
        transactionsCount: count,
        totalAmount: sum,
      );
    }

    // 5. Laporan Pengeluaran dalam periode
    final expenseRows = await db.query(
      DatabaseTables.expenses,
      where:
          'outlet_id = ? AND deleted_at IS NULL AND expense_date >= ? AND expense_date < ?',
      whereArgs: [targetOutletId, startUtc, endUtc],
      orderBy: 'expense_date DESC, created_at DESC',
    );
    final periodExpenses = expenseRows.map(ExpenseModel.fromMap).toList();
    final expenseTotal = periodExpenses.fold<int>(0, (s, e) => s + e.amount);

    // 6. Laporan Piutang (Seluruh tagihan aktif yang belum lunas pada outlet)
    final receivableRows = await db.query(
      DatabaseTables.orders,
      where:
          "outlet_id = ? AND deleted_at IS NULL AND payment_status IN ('unpaid', 'partial')",
      whereArgs: [targetOutletId],
      orderBy: 'remaining_amount DESC, transaction_date DESC',
    );
    final receivableOrders = receivableRows.map(OrderModel.fromMap).toList();
    final receivablesTotalAmount = receivableOrders.fold<int>(
      0,
      (s, o) => s + o.remainingAmount,
    );

    // 7. Laporan Layanan Paling Banyak Digunakan pada periode terpilih
    final topServiceRows = await db.rawQuery(
      '''
      SELECT i.service_id,
             i.service_name_snapshot AS service_name,
             i.unit_type,
             COUNT(i.id) AS usage_count,
             COALESCE(SUM(i.weight_kg), 0) AS sum_weight,
             COALESCE(SUM(i.quantity), 0) AS sum_qty,
             COALESCE(SUM(i.subtotal), 0) AS sum_subtotal
      FROM ${DatabaseTables.orderItems} i
      INNER JOIN ${DatabaseTables.orders} o ON o.id = i.order_id
      WHERE o.outlet_id = ? AND o.deleted_at IS NULL AND i.deleted_at IS NULL
        AND o.transaction_date >= ? AND o.transaction_date < ?
      GROUP BY i.service_id, i.service_name_snapshot, i.unit_type
      ORDER BY usage_count DESC, sum_subtotal DESC
      ''',
      [targetOutletId, startUtc, endUtc],
    );

    final topServices = topServiceRows.map((row) {
      return TopServiceReportItem(
        serviceId: row['service_id'] as String,
        serviceName: row['service_name'] as String,
        unitType: ServiceUnitType.fromDb(row['unit_type'] as String?),
        usageCount: (row['usage_count'] as num?)?.toInt() ?? 0,
        totalWeightKg: (row['sum_weight'] as num?)?.toDouble() ?? 0.0,
        totalQuantityPcs: (row['sum_qty'] as num?)?.toInt() ?? 0,
        totalSubtotalAmount: (row['sum_subtotal'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    // 8. Laporan Pelanggan Terbaik pada periode terpilih
    final topCustomerRows = await db.rawQuery(
      '''
      SELECT o.customer_id,
             o.customer_name_snapshot AS customer_name,
             o.customer_phone_snapshot AS customer_phone,
             COUNT(o.id) AS orders_count,
             COALESCE(SUM(o.total_amount), 0) AS sum_total,
             COALESCE(SUM(o.paid_amount), 0) AS sum_paid,
             COALESCE(SUM(o.remaining_amount), 0) AS sum_remaining
      FROM ${DatabaseTables.orders} o
      WHERE o.outlet_id = ? AND o.deleted_at IS NULL
        AND o.transaction_date >= ? AND o.transaction_date < ?
      GROUP BY o.customer_id, o.customer_name_snapshot, o.customer_phone_snapshot
      ORDER BY sum_total DESC, orders_count DESC
      ''',
      [targetOutletId, startUtc, endUtc],
    );

    final topCustomers = topCustomerRows.map((row) {
      return CustomerReportItem(
        customerId: row['customer_id'] as String,
        customerName: row['customer_name'] as String,
        customerPhone: row['customer_phone'] as String? ?? '',
        ordersCount: (row['orders_count'] as num?)?.toInt() ?? 0,
        totalOrderAmount: (row['sum_total'] as num?)?.toInt() ?? 0,
        totalPaidAmount: (row['sum_paid'] as num?)?.toInt() ?? 0,
        totalRemainingAmount: (row['sum_remaining'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    return ComprehensiveReportBundle(
      outletName: outletName,
      outletAddress: outletAddress,
      outletPhone: outletPhone,
      periodType: filter.periodType,
      periodStartLocal: startLocal,
      periodEndInclusiveLocal: endInclusiveLocal,
      generatedAt: refTime,
      ordersCount: periodOrders.length,
      grossOrderValueTotal: grossOrderValueTotal,
      totalDiscountGiven: totalDiscountGiven,
      totalAdditionalFee: totalAdditionalFee,
      revenueCollectedTotal: revenueCollectedTotal,
      expenseTotal: expenseTotal,
      netCashflow: revenueCollectedTotal - expenseTotal,
      receivablesCount: receivableOrders.length,
      receivablesTotalAmount: receivablesTotalAmount,
      paymentMethodBreakdowns: methodMap.values.toList(),
      topServices: topServices,
      topCustomers: topCustomers,
      periodOrders: periodOrders,
      receivableOrders: receivableOrders,
      periodExpenses: periodExpenses,
    );
  }
}
