import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database_provider.dart';

/// Representasi status koneksi perangkat (Offline-First aware).
class ConnectionStateInfo {
  const ConnectionStateInfo({
    required this.isOnline,
    required this.connectionLabel,
  });

  final bool isOnline;
  final String connectionLabel;

  static const offline = ConnectionStateInfo(
    isOnline: false,
    connectionLabel: 'Offline',
  );

  static const onlineWifi = ConnectionStateInfo(
    isOnline: true,
    connectionLabel: 'Online (Wi-Fi)',
  );
}

ConnectionStateInfo _mapConnectivityResults(List<ConnectivityResult> results) {
  if (results.isEmpty ||
      results.every((r) => r == ConnectivityResult.none)) {
    return ConnectionStateInfo.offline;
  }
  if (results.contains(ConnectivityResult.wifi)) {
    return const ConnectionStateInfo(
      isOnline: true,
      connectionLabel: 'Online (Wi-Fi)',
    );
  }
  if (results.contains(ConnectivityResult.mobile)) {
    return const ConnectionStateInfo(
      isOnline: true,
      connectionLabel: 'Online (Seluler)',
    );
  }
  if (results.contains(ConnectivityResult.ethernet)) {
    return const ConnectionStateInfo(
      isOnline: true,
      connectionLabel: 'Online (LAN)',
    );
  }
  return const ConnectionStateInfo(
    isOnline: true,
    connectionLabel: 'Online',
  );
}

/// Stream provider pemantau koneksi internet real-time.
/// Mudah di-override pada widget/unit test untuk menguji tampilan Online vs Offline.
final connectivityStatusProvider = StreamProvider<ConnectionStateInfo>((ref) async* {
  final connectivity = Connectivity();
  try {
    final initial = await connectivity.checkConnectivity();
    yield _mapConnectivityResults(initial);
    await for (final event in connectivity.onConnectivityChanged) {
      yield _mapConnectivityResults(event);
    }
  } catch (_) {
    // Jika plugin platform tidak tersedia (misal pada lingkungan headless test),
    // aplikasi tetap aman berjalan dalam mode Offline-First.
    yield ConnectionStateInfo.offline;
  }
});

/// Ringkasan terpadu status jaringan + jumlah antrean sinkronisasi lokal.
class SyncHeaderSummary {
  const SyncHeaderSummary({
    required this.isOnline,
    required this.connectionLabel,
    required this.pendingSyncCount,
  });

  final bool isOnline;
  final String connectionLabel;
  final int pendingSyncCount;
}

final syncHeaderSummaryProvider = Provider<SyncHeaderSummary>((ref) {
  final connAsync = ref.watch(connectivityStatusProvider);
  final healthAsync = ref.watch(databaseHealthProvider);

  final conn = connAsync.maybeWhen(
    data: (value) => value,
    orElse: () => ConnectionStateInfo.offline,
  );
  final pendingCount = healthAsync.maybeWhen(
    data: (summary) => summary.pendingSyncCount,
    orElse: () => 0,
  );

  return SyncHeaderSummary(
    isOnline: conn.isOnline,
    connectionLabel: conn.connectionLabel,
    pendingSyncCount: pendingCount,
  );
});
