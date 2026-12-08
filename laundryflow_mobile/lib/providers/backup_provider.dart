import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/platform_bridge.dart';
import '../services/local_backup_service.dart';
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
import 'sync_provider.dart';

export '../services/local_backup_service.dart'
    show
        BackupValidationException,
        CreatedBackupResult,
        LocalBackupService,
        LocalBackupStatusOverview,
        SavedBackupFileEntry,
        ValidatedBackupPreview;

/// Instance layanan Backup & Restore lokal berbasis SQLite.
final localBackupServiceProvider = Provider<LocalBackupService>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return LocalBackupService(dbHelper);
});

/// Ringkasan waktu backup/restore terakhir dan daftar berkas cadangan lokal di perangkat.
final backupStatusOverviewProvider =
    FutureProvider<LocalBackupStatusOverview>((ref) async {
  final service = ref.watch(localBackupServiceProvider);
  return service.getStatusOverview();
});

/// Controller reaktif untuk operasi Buat Backup, Bagikan Backup, dan Pulihkan (Restore) Data.
class BackupControllerNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async => null;

  Future<CreatedBackupResult> createLocalBackup() async {
    state = const AsyncLoading();
    try {
      final service = ref.read(localBackupServiceProvider);
      final result = await service.createBackupFile();
      ref.invalidate(backupStatusOverviewProvider);
      state = AsyncData(result.file.path);
      return result;
    } catch (err, st) {
      state = AsyncError(err, st);
      rethrow;
    }
  }

  Future<CreatedBackupResult> createAndShareBackup() async {
    final result = await createLocalBackup();
    await ref.read(localBackupServiceProvider).shareBackupFile(result.file);
    return result;
  }

  Future<void> shareExistingFile(PlatformSavedFile file) async {
    await ref.read(localBackupServiceProvider).shareBackupFile(file);
  }

  Future<ValidatedBackupPreview> restoreFromRawJson(String rawJson) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(localBackupServiceProvider);
      final preview = await service.restoreFromJsonString(rawJson);
      _invalidateAllModuleProviders();
      state = const AsyncData('restored');
      return preview;
    } catch (err, st) {
      state = AsyncError(err, st);
      rethrow;
    }
  }

  void _invalidateAllModuleProviders() {
    ref.invalidate(backupStatusOverviewProvider);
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
    ref.invalidate(activeSessionProvider);
    ref.invalidate(ownerSystemControlProvider);
  }
}

final backupControllerProvider =
    AsyncNotifierProvider<BackupControllerNotifier, String?>(
  BackupControllerNotifier.new,
);
