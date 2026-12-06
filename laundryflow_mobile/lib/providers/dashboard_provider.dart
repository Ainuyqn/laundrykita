import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/dashboard_models.dart';
import '../repositories/dashboard_repository.dart';
import 'database_provider.dart';

/// Provider instance `DashboardRepository` yang terhubung ke SQLite lokal.
final dashboardRepositoryProvider = Provider<DashboardRepository>((ref) {
  final dbHelper = ref.watch(databaseHelperProvider);
  return DashboardRepository(dbHelper);
});

/// Provider data lengkap Dashboard dari database SQLite lokal.
final dashboardSummaryProvider = FutureProvider<DashboardSummaryData>((ref) async {
  final repo = ref.watch(dashboardRepositoryProvider);
  return repo.loadSummary();
});

/// Provider jam & tanggal real-time pada Dashboard (memperbarui tampilan setiap 30 detik).
final liveClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  await for (final _ in Stream<int>.periodic(const Duration(seconds: 30), (i) => i)) {
    yield DateTime.now();
  }
});
