import 'package:intl/intl.dart';

import '../database/database_helper.dart';
import '../database/database_tables.dart';
import '../models/models.dart';

/// Repository agregasi data nyata Dashboard langsung dari SQLite.
/// Tidak menggunakan data dummy sama sekali.
class DashboardRepository {
  const DashboardRepository(this._dbHelper);

  final DatabaseHelper _dbHelper;

  Future<DashboardSummaryData> loadSummary({
    String? outletId,
    DateTime? referenceNow,
  }) async {
    final db = await _dbHelper.database;
    final nowLocal = (referenceNow ?? DateTime.now()).toLocal();

    // Resolusi outlet aktif jika outletId tidak diberikan
    String activeOutletId = outletId ?? '';
    String outletName = 'LaundryKita Utama';

    final outletRows = activeOutletId.isEmpty
        ? await db.query(
            DatabaseTables.outlets,
            where: 'deleted_at IS NULL AND is_active = 1',
            orderBy: 'created_at ASC',
            limit: 1,
          )
        : await db.query(
            DatabaseTables.outlets,
            where: 'id = ?',
            whereArgs: [activeOutletId],
            limit: 1,
          );

    if (outletRows.isNotEmpty) {
      final outlet = OutletModel.fromMap(outletRows.first);
      activeOutletId = outlet.id;
      outletName = outlet.name;
    }

    // Rentang waktu hari ini (00:00 lokal s/d 24:00 lokal) dikonversi ke ISO-8601 UTC
    // agar perbandingan leksikografis pada indeks SQLite akurat lintas zona waktu.
    final todayStartLocal = DateTime(nowLocal.year, nowLocal.month, nowLocal.day);
    final tomorrowStartLocal = todayStartLocal.add(const Duration(days: 1));
    final sevenDaysStartLocal = todayStartLocal.subtract(const Duration(days: 6));

    final todayStartUtc = todayStartLocal.toUtc().toIso8601String();
    final tomorrowStartUtc = tomorrowStartLocal.toUtc().toIso8601String();
    final sevenDaysStartUtc = sevenDaysStartLocal.toUtc().toIso8601String();

    // 1. Transaksi hari ini & nilai order hari ini
    final todayOrderAgg = await db.rawQuery(
      '''
      SELECT COUNT(*) AS tx_count, COALESCE(SUM(total_amount), 0) AS tx_total
      FROM ${DatabaseTables.orders}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND transaction_date >= ? AND transaction_date < ?
      ''',
      [activeOutletId, todayStartUtc, tomorrowStartUtc],
    );
    final todayTransactionsCount =
        (todayOrderAgg.first['tx_count'] as num?)?.toInt() ?? 0;
    final todayOrderValueTotal =
        (todayOrderAgg.first['tx_total'] as num?)?.toInt() ?? 0;

    // 2. Pendapatan hari ini (akumulasi pembayaran nyata yang diterima hari ini)
    final todayPaymentAgg = await db.rawQuery(
      '''
      SELECT COALESCE(SUM(amount), 0) AS revenue_today
      FROM ${DatabaseTables.payments}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND payment_date >= ? AND payment_date < ?
      ''',
      [activeOutletId, todayStartUtc, tomorrowStartUtc],
    );
    final todayRevenueAmount =
        (todayPaymentAgg.first['revenue_today'] as num?)?.toInt() ?? 0;

    // 3. Pengeluaran hari ini
    final todayExpenseAgg = await db.rawQuery(
      '''
      SELECT COALESCE(SUM(amount), 0) AS expense_today
      FROM ${DatabaseTables.expenses}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND expense_date >= ? AND expense_date < ?
      ''',
      [activeOutletId, todayStartUtc, tomorrowStartUtc],
    );
    final todayExpenseAmount =
        (todayExpenseAgg.first['expense_today'] as num?)?.toInt() ?? 0;

    // 4. Jumlah pesanan berdasarkan kelompok status pengerjaan
    final statusRows = await db.rawQuery(
      '''
      SELECT laundry_status, COUNT(*) AS total
      FROM ${DatabaseTables.orders}
      WHERE outlet_id = ? AND deleted_at IS NULL
      GROUP BY laundry_status
      ''',
      [activeOutletId],
    );

    int incomingCount = 0;
    int processingCount = 0;
    int readyCount = 0;
    int pickedUpCount = 0;

    for (final row in statusRows) {
      final status = LaundryStatus.fromDb(row['laundry_status'] as String?);
      final count = (row['total'] as num?)?.toInt() ?? 0;
      switch (status) {
        case LaundryStatus.received:
        case LaundryStatus.queued:
          incomingCount += count;
        case LaundryStatus.washing:
        case LaundryStatus.drying:
        case LaundryStatus.ironing:
        case LaundryStatus.packing:
          processingCount += count;
        case LaundryStatus.readyForPickup:
          readyCount += count;
        case LaundryStatus.pickedUp:
        case LaundryStatus.completed:
          pickedUpCount += count;
      }
    }

    // 5. Jumlah tagihan belum lunas & total nominal sisa piutang
    final unpaidAgg = await db.rawQuery(
      '''
      SELECT COUNT(*) AS unpaid_count, COALESCE(SUM(remaining_amount), 0) AS unpaid_total
      FROM ${DatabaseTables.orders}
      WHERE outlet_id = ? AND deleted_at IS NULL
        AND payment_status IN ('unpaid', 'partial')
      ''',
      [activeOutletId],
    );
    final unpaidOrdersCount =
        (unpaidAgg.first['unpaid_count'] as num?)?.toInt() ?? 0;
    final unpaidRemainingTotal =
        (unpaidAgg.first['unpaid_total'] as num?)?.toInt() ?? 0;

    // 6. Status antrean sinkronisasi & waktu sinkron terakhir
    final syncRows = await db.rawQuery(
      '''
      SELECT status, COUNT(*) AS total
      FROM ${DatabaseTables.syncQueue}
      GROUP BY status
      ''',
    );
    int pendingSyncCount = 0;
    int failedSyncCount = 0;
    for (final row in syncRows) {
      final st = row['status'] as String?;
      final count = (row['total'] as num?)?.toInt() ?? 0;
      if (st == SyncStatus.pending.dbValue || st == SyncStatus.syncing.dbValue) {
        pendingSyncCount += count;
      } else if (st == SyncStatus.failed.dbValue) {
        failedSyncCount += count;
      }
    }

    DateTime? lastSyncedAt;
    final lastSyncSetting = await db.query(
      DatabaseTables.settings,
      columns: ['setting_value'],
      where: 'outlet_id = ? AND setting_key = ?',
      whereArgs: [activeOutletId, 'last_synced_at'],
      limit: 1,
    );
    if (lastSyncSetting.isNotEmpty) {
      final raw = (lastSyncSetting.first['setting_value'] as String? ?? '').trim();
      if (raw.isNotEmpty) {
        lastSyncedAt = DateTime.tryParse(raw);
      }
    }

    // 7. Grafik Pendapatan & Pengeluaran 7 Hari Terakhir
    final payments7dRows = await db.query(
      DatabaseTables.payments,
      columns: ['payment_date', 'amount'],
      where:
          'outlet_id = ? AND deleted_at IS NULL AND payment_date >= ? AND payment_date < ?',
      whereArgs: [activeOutletId, sevenDaysStartUtc, tomorrowStartUtc],
    );
    final expenses7dRows = await db.query(
      DatabaseTables.expenses,
      columns: ['expense_date', 'amount'],
      where:
          'outlet_id = ? AND deleted_at IS NULL AND expense_date >= ? AND expense_date < ?',
      whereArgs: [activeOutletId, sevenDaysStartUtc, tomorrowStartUtc],
    );

    final revenueBuckets = <String, int>{};
    final expenseBuckets = <String, int>{};
    String dayKey(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    for (final row in payments7dRows) {
      final dt = DateTime.parse(row['payment_date'] as String).toLocal();
      final key = dayKey(dt);
      revenueBuckets[key] =
          (revenueBuckets[key] ?? 0) + ((row['amount'] as num).toInt());
    }
    for (final row in expenses7dRows) {
      final dt = DateTime.parse(row['expense_date'] as String).toLocal();
      final key = dayKey(dt);
      expenseBuckets[key] =
          (expenseBuckets[key] ?? 0) + ((row['amount'] as num).toInt());
    }

    final dayFormatter = DateFormat('EEE', 'id_ID');
    final last7DaysRevenue = <DailyRevenuePoint>[];
    for (int i = 0; i < 7; i++) {
      final d = sevenDaysStartLocal.add(Duration(days: i));
      final key = dayKey(d);
      last7DaysRevenue.add(
        DailyRevenuePoint(
          date: d,
          shortDayLabel: dayFormatter.format(d),
          revenueAmount: revenueBuckets[key] ?? 0,
          expenseAmount: expenseBuckets[key] ?? 0,
        ),
      );
    }

    // 8. Ringkasan 5 Pesanan Terbaru
    final recentOrderRows = await db.query(
      DatabaseTables.orders,
      where: 'outlet_id = ? AND deleted_at IS NULL',
      whereArgs: [activeOutletId],
      orderBy: 'transaction_date DESC, created_at DESC',
      limit: 5,
    );
    final recentOrders = recentOrderRows.map(OrderModel.fromMap).toList();

    // 9. Aktivitas Terbaru (Gabungan Pembayaran, Perubahan Status Proses, & Pengeluaran)
    final activities = <DashboardActivityItem>[];

    final recentPaymentRows = await db.rawQuery(
      '''
      SELECT p.id, p.amount, p.payment_method, p.payment_type, p.payment_date,
             p.received_by_name, o.order_number, o.customer_name_snapshot
      FROM ${DatabaseTables.payments} p
      INNER JOIN ${DatabaseTables.orders} o ON o.id = p.order_id
      WHERE p.outlet_id = ? AND p.deleted_at IS NULL
      ORDER BY p.payment_date DESC
      LIMIT 5
      ''',
      [activeOutletId],
    );
    for (final row in recentPaymentRows) {
      final method = PaymentMethod.fromDb(row['payment_method'] as String?);
      final type = PaymentType.fromDb(row['payment_type'] as String?);
      activities.add(
        DashboardActivityItem(
          id: 'pay-${row['id']}',
          type: DashboardActivityType.payment,
          title: '${type.label} • ${row['order_number']}',
          subtitle:
              '${row['customer_name_snapshot']} via ${method.label} (${row['received_by_name']})',
          amount: (row['amount'] as num).toInt(),
          timestamp: DateTime.parse(row['payment_date'] as String),
        ),
      );
    }

    final recentStatusRows = await db.rawQuery(
      '''
      SELECT h.id, h.new_status, h.changed_by_name, h.changed_at,
             o.order_number, o.customer_name_snapshot
      FROM ${DatabaseTables.orderStatusHistories} h
      INNER JOIN ${DatabaseTables.orders} o ON o.id = h.order_id
      WHERE o.outlet_id = ? AND o.deleted_at IS NULL
      ORDER BY h.changed_at DESC
      LIMIT 5
      ''',
      [activeOutletId],
    );
    for (final row in recentStatusRows) {
      final st = LaundryStatus.fromDb(row['new_status'] as String?);
      activities.add(
        DashboardActivityItem(
          id: 'st-${row['id']}',
          type: DashboardActivityType.orderStatus,
          title: '${row['order_number']} → ${st.label}',
          subtitle:
              'Pelanggan: ${row['customer_name_snapshot']} • Oleh ${row['changed_by_name']}',
          timestamp: DateTime.parse(row['changed_at'] as String),
        ),
      );
    }

    final recentExpenseRows = await db.query(
      DatabaseTables.expenses,
      where: 'outlet_id = ? AND deleted_at IS NULL',
      whereArgs: [activeOutletId],
      orderBy: 'expense_date DESC',
      limit: 5,
    );
    for (final row in recentExpenseRows) {
      final exp = ExpenseModel.fromMap(row);
      activities.add(
        DashboardActivityItem(
          id: 'exp-${exp.id}',
          type: DashboardActivityType.expense,
          title: 'Pengeluaran: ${exp.title}',
          subtitle: '${exp.category.label} • Oleh ${exp.recordedByName}',
          amount: exp.amount,
          timestamp: exp.expenseDate,
        ),
      );
    }

    activities.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final topActivities = activities.take(8).toList(growable: false);

    return DashboardSummaryData(
      outletName: outletName,
      generatedAt: nowLocal,
      todayTransactionsCount: todayTransactionsCount,
      todayOrderValueTotal: todayOrderValueTotal,
      todayRevenueAmount: todayRevenueAmount,
      todayExpenseAmount: todayExpenseAmount,
      incomingOrdersCount: incomingCount,
      processingOrdersCount: processingCount,
      readyForPickupCount: readyCount,
      pickedUpCount: pickedUpCount,
      unpaidOrdersCount: unpaidOrdersCount,
      unpaidRemainingTotal: unpaidRemainingTotal,
      pendingSyncCount: pendingSyncCount,
      failedSyncCount: failedSyncCount,
      lastSyncedAt: lastSyncedAt,
      last7DaysRevenue: last7DaysRevenue,
      recentOrders: recentOrders,
      recentActivities: topActivities,
    );
  }
}
