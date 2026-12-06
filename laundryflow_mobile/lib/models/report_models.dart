import 'enums.dart';
import 'expense_model.dart';
import 'order_model.dart';

/// Periode laporan bisnis LaundryKita (Sesuai Bagian 14 Master Prompt).
enum ReportPeriodType {
  daily('Harian'),
  weekly('Mingguan'),
  monthly('Bulanan'),
  yearly('Tahunan'),
  custom('Rentang Kustom');

  const ReportPeriodType(this.label);
  final String label;
}

/// Filter aktif untuk modul Laporan.
class ReportFilterState {
  const ReportFilterState({
    this.periodType = ReportPeriodType.monthly,
    this.customStart,
    this.customEnd,
  });

  final ReportPeriodType periodType;
  final DateTime? customStart;
  final DateTime? customEnd;

  ReportFilterState copyWith({
    ReportPeriodType? periodType,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    return ReportFilterState(
      periodType: periodType ?? this.periodType,
      customStart: customStart ?? this.customStart,
      customEnd: customEnd ?? this.customEnd,
    );
  }

  /// Menghitung batas lokal `[startLocal, endExclusiveLocal)` untuk periode terpilih.
  (DateTime startLocal, DateTime endExclusiveLocal) resolveLocalRange(
    DateTime referenceNow,
  ) {
    final now = referenceNow.toLocal();
    final todayStart = DateTime(now.year, now.month, now.day);

    switch (periodType) {
      case ReportPeriodType.daily:
        return (todayStart, todayStart.add(const Duration(days: 1)));
      case ReportPeriodType.weekly:
        final start = todayStart.subtract(const Duration(days: 6));
        return (start, todayStart.add(const Duration(days: 1)));
      case ReportPeriodType.monthly:
        final start = DateTime(now.year, now.month, 1);
        final end = DateTime(now.year, now.month + 1, 1);
        return (start, end);
      case ReportPeriodType.yearly:
        final start = DateTime(now.year, 1, 1);
        final end = DateTime(now.year + 1, 1, 1);
        return (start, end);
      case ReportPeriodType.custom:
        final s = (customStart ?? todayStart).toLocal();
        final e = (customEnd ?? todayStart).toLocal();
        final start = DateTime(s.year, s.month, s.day);
        final end = DateTime(e.year, e.month, e.day).add(const Duration(days: 1));
        return (start, end.isAfter(start) ? end : start.add(const Duration(days: 1)));
    }
  }
}

/// Ranking layanan paling banyak digunakan pada periode laporan.
class TopServiceReportItem {
  const TopServiceReportItem({
    required this.serviceId,
    required this.serviceName,
    required this.unitType,
    required this.usageCount,
    required this.totalWeightKg,
    required this.totalQuantityPcs,
    required this.totalSubtotalAmount,
  });

  final String serviceId;
  final String serviceName;
  final ServiceUnitType unitType;
  final int usageCount;
  final double totalWeightKg;
  final int totalQuantityPcs;
  final int totalSubtotalAmount;
}

/// Ranking pelanggan berdasarkan aktivitas transaksi pada periode laporan.
class CustomerReportItem {
  const CustomerReportItem({
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.ordersCount,
    required this.totalOrderAmount,
    required this.totalPaidAmount,
    required this.totalRemainingAmount,
  });

  final String customerId;
  final String customerName;
  final String customerPhone;
  final int ordersCount;
  final int totalOrderAmount;
  final int totalPaidAmount;
  final int totalRemainingAmount;
}

/// Ringkasan pembayaran per metode dalam periode laporan.
class PaymentMethodReportBreakdown {
  const PaymentMethodReportBreakdown({
    required this.method,
    required this.transactionsCount,
    required this.totalAmount,
  });

  final PaymentMethod method;
  final int transactionsCount;
  final int totalAmount;
}

/// Paket lengkap seluruh dimensi Laporan Bisnis LaundryKita dari SQLite.
class ComprehensiveReportBundle {
  const ComprehensiveReportBundle({
    required this.outletName,
    required this.outletAddress,
    required this.outletPhone,
    required this.periodType,
    required this.periodStartLocal,
    required this.periodEndInclusiveLocal,
    required this.generatedAt,
    required this.ordersCount,
    required this.grossOrderValueTotal,
    required this.totalDiscountGiven,
    required this.totalAdditionalFee,
    required this.revenueCollectedTotal,
    required this.expenseTotal,
    required this.netCashflow,
    required this.receivablesCount,
    required this.receivablesTotalAmount,
    required this.paymentMethodBreakdowns,
    required this.topServices,
    required this.topCustomers,
    required this.periodOrders,
    required this.receivableOrders,
    required this.periodExpenses,
  });

  final String outletName;
  final String outletAddress;
  final String outletPhone;
  final ReportPeriodType periodType;
  final DateTime periodStartLocal;
  final DateTime periodEndInclusiveLocal;
  final DateTime generatedAt;

  // Ringkasan Transaksi, Pendapatan, Pengeluaran, Laba Kas, & Piutang
  final int ordersCount;
  final int grossOrderValueTotal;
  final int totalDiscountGiven;
  final int totalAdditionalFee;
  final int revenueCollectedTotal;
  final int expenseTotal;
  final int netCashflow;
  final int receivablesCount;
  final int receivablesTotalAmount;

  // Rincian Analitik
  final List<PaymentMethodReportBreakdown> paymentMethodBreakdowns;
  final List<TopServiceReportItem> topServices;
  final List<CustomerReportItem> topCustomers;
  final List<OrderModel> periodOrders;
  final List<OrderModel> receivableOrders;
  final List<ExpenseModel> periodExpenses;
}
