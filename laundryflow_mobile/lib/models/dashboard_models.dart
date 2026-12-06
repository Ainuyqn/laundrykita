import 'order_model.dart';

/// Jenis aktivitas operasional pada umpan Aktivitas Terbaru Dashboard.
enum DashboardActivityType {
  payment,
  orderStatus,
  expense,
}

/// Satu titik data harian untuk Grafik Pendapatan & Pengeluaran.
class DailyRevenuePoint {
  const DailyRevenuePoint({
    required this.date,
    required this.shortDayLabel,
    required this.revenueAmount,
    required this.expenseAmount,
  });

  final DateTime date;
  final String shortDayLabel;
  final int revenueAmount;
  final int expenseAmount;
}

/// Item kronologis untuk daftar Aktivitas Terbaru di Dashboard.
class DashboardActivityItem {
  const DashboardActivityItem({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.timestamp,
    this.amount,
  });

  final String id;
  final DashboardActivityType type;
  final String title;
  final String subtitle;
  final DateTime timestamp;
  final int? amount;
}

/// Kumpulan lengkap metrik & daftar nyata Dashboard LaundryKita dari SQLite.
class DashboardSummaryData {
  const DashboardSummaryData({
    required this.outletName,
    required this.generatedAt,
    required this.todayTransactionsCount,
    required this.todayOrderValueTotal,
    required this.todayRevenueAmount,
    required this.todayExpenseAmount,
    required this.incomingOrdersCount,
    required this.processingOrdersCount,
    required this.readyForPickupCount,
    required this.pickedUpCount,
    required this.unpaidOrdersCount,
    required this.unpaidRemainingTotal,
    required this.pendingSyncCount,
    required this.failedSyncCount,
    this.lastSyncedAt,
    required this.last7DaysRevenue,
    required this.recentOrders,
    required this.recentActivities,
  });

  final String outletName;
  final DateTime generatedAt;

  // Ringkasan Harian
  final int todayTransactionsCount;
  final int todayOrderValueTotal;
  final int todayRevenueAmount;
  final int todayExpenseAmount;

  // Ringkasan Antrean Proses Laundry
  final int incomingOrdersCount;
  final int processingOrdersCount;
  final int readyForPickupCount;
  final int pickedUpCount;

  // Ringkasan Piutang / Belum Lunas
  final int unpaidOrdersCount;
  final int unpaidRemainingTotal;

  // Ringkasan Sinkronisasi
  final int pendingSyncCount;
  final int failedSyncCount;
  final DateTime? lastSyncedAt;

  // Grafik & Daftar Terbaru
  final List<DailyRevenuePoint> last7DaysRevenue;
  final List<OrderModel> recentOrders;
  final List<DashboardActivityItem> recentActivities;

  int get total7DaysRevenue =>
      last7DaysRevenue.fold(0, (sum, item) => sum + item.revenueAmount);
}
