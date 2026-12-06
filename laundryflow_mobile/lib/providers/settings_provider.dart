import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../repositories/settings_repository.dart';
import 'dashboard_provider.dart';
import 'database_provider.dart';
import 'report_provider.dart';
import 'session_provider.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return SettingsRepository(dbHelper);
});

/// Profil identitas usaha & pengaturan nota yang aktif di SQLite lokal.
final businessReceiptProfileProvider =
    FutureProvider<BusinessReceiptProfile>((ref) async {
  final repo = ref.watch(settingsRepositoryProvider);
  return repo.loadBusinessReceiptProfile();
});

class SettingsController {
  const SettingsController(this._ref);
  final Ref _ref;

  Future<BusinessReceiptProfile> updateBusinessProfile({
    required String businessName,
    required String businessAddress,
    required String businessPhone,
    required String receiptFooter,
    String? logoPath,
  }) async {
    final updated = await _ref
        .read(settingsRepositoryProvider)
        .updateBusinessReceiptProfile(
          businessName: businessName,
          businessAddress: businessAddress,
          businessPhone: businessPhone,
          receiptFooter: receiptFooter,
          logoPath: logoPath,
        );

    _ref.invalidate(businessReceiptProfileProvider);
    _ref.invalidate(activeSessionProvider);
    _ref.invalidate(dashboardSummaryProvider);
    _ref.invalidate(comprehensiveReportProvider);
    _ref.invalidate(databaseHealthProvider);
    return updated;
  }
}

final settingsControllerProvider = Provider<SettingsController>((ref) {
  return SettingsController(ref);
});
