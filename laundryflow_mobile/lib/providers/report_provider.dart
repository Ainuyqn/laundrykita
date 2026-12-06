import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/report_repository.dart';
import 'database_provider.dart';
import 'expense_provider.dart';
import 'order_provider.dart';
import 'payment_provider.dart';

final reportRepositoryProvider = Provider<ReportRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return ReportRepository(dbHelper);
});

final reportFilterProvider =
    NotifierProvider<ReportFilterNotifier, ReportFilterState>(
      ReportFilterNotifier.new,
    );

class ReportFilterNotifier extends Notifier<ReportFilterState> {
  @override
  ReportFilterState build() => const ReportFilterState(
        periodType: ReportPeriodType.monthly,
      );

  void setPeriodType(ReportPeriodType type) {
    state = state.copyWith(periodType: type);
  }

  void setCustomRange(DateTime start, DateTime end) {
    state = state.copyWith(
      periodType: ReportPeriodType.custom,
      customStart: start,
      customEnd: end,
    );
  }
}

/// Provider laporan komprehensif yang ikut menyegarkan diri saat transaksi,
/// pembayaran, atau pengeluaran mengalami perubahan.
final comprehensiveReportProvider =
    FutureProvider<ComprehensiveReportBundle>((ref) async {
  ref.watch(ordersListProvider);
  ref.watch(paymentOverviewProvider);
  ref.watch(expenseReportProvider);

  final repo = ref.watch(reportRepositoryProvider);
  final filter = ref.watch(reportFilterProvider);
  return repo.generateReport(filter: filter);
});
