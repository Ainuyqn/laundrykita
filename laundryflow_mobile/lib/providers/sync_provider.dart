import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'customer_provider.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'expense_provider.dart';
import 'order_provider.dart';
import 'payment_provider.dart';
import 'process_provider.dart';
import 'report_provider.dart';
import 'service_provider.dart';
import 'session_provider.dart';
import 'settings_provider.dart';
import '../services/sync_engine_service.dart';

export '../services/sync_engine_service.dart'
    show SyncEngineService, SyncOverviewStats, SyncRunSummary;

/// Instance tunggal `SyncEngineService` berbasis SQLite + Dio Sanctum Client.
final syncEngineServiceProvider = Provider<SyncEngineService>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  final apiClient = ref.watch(apiClientServiceProvider);
  return SyncEngineService(
    dbHelper: dbHelper,
    apiClient: apiClient,
  );
});

/// Ringkasan metrik sinkronisasi (jumlah pending/failed, waktu terakhir, kesiapan cloud, & 15 log terbaru).
final syncOverviewStatsProvider = FutureProvider<SyncOverviewStats>((ref) async {
  final engine = ref.watch(syncEngineServiceProvider);
  return engine.getOverviewStats();
});

/// Notifier reaktif untuk menjalankan sinkronisasi manual maupun otomatis saat perangkat kembali online.
class SyncControllerNotifier extends AsyncNotifier<SyncRunSummary?> {
  @override
  Future<SyncRunSummary?> build() async => null;

  Future<SyncRunSummary> syncNow({bool forceManualRetry = true}) async {
    state = const AsyncLoading();
    try {
      final engine = ref.read(syncEngineServiceProvider);
      final result = await engine.synchronize(
        forceManualRetry: forceManualRetry,
      );
      state = AsyncData(result);
      _invalidateDependentProviders();
      return result;
    } catch (err, st) {
      state = AsyncError(err, st);
      rethrow;
    }
  }

  Future<bool> updateAndTestServerUrl(String url) async {
    final authRepo = ref.read(authRepositoryProvider);
    final apiClient = ref.read(apiClientServiceProvider);
    await authRepo.saveApiBaseUrl(url);
    final healthy = url.trim().isEmpty
        ? false
        : await apiClient.checkServerHealth(url);
    ref.invalidate(configuredApiBaseUrlProvider);
    ref.invalidate(syncOverviewStatsProvider);
    return healthy;
  }

  void _invalidateDependentProviders() {
    ref.invalidate(databaseHealthProvider);
    ref.invalidate(syncOverviewStatsProvider);
    ref.invalidate(dashboardSummaryProvider);
    ref.invalidate(customersListProvider);
    ref.invalidate(servicesListProvider);
    ref.invalidate(ordersListProvider);
    ref.invalidate(workshopOrdersProvider);
    ref.invalidate(laundryStatusCountsProvider);
    ref.invalidate(paymentOverviewProvider);
    ref.invalidate(unpaidOrdersProvider);
    ref.invalidate(paymentHistoryListProvider);
    ref.invalidate(expenseReportProvider);
    ref.invalidate(comprehensiveReportProvider);
    ref.invalidate(businessReceiptProfileProvider);
  }
}

final syncControllerProvider =
    AsyncNotifierProvider<SyncControllerNotifier, SyncRunSummary?>(
  SyncControllerNotifier.new,
);
