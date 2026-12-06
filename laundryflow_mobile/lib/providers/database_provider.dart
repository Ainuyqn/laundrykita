import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_helper.dart';

/// Provider utama untuk akses singleton `DatabaseHelper` SQLite.
/// Dapat di-override dengan `DatabaseHelper.openInMemoryForTesting()` pada unit/widget test.
final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  return DatabaseHelper.instance;
});

/// Provider status kesehatan & jumlah tabel/katalog awal database lokal.
final databaseHealthProvider = FutureProvider<DatabaseHealthSummary>((ref) async {
  final helper = ref.watch(databaseHelperProvider);
  return helper.getHealthSummary();
});
