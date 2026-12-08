/// Konstanta inti aplikasi LaundryKita.
class AppConstants {
  AppConstants._();

  static const String appName = 'LaundryKita';
  static const String appTagline = 'Manajemen Operasional Laundry Offline-First';
  static const String appVersion = '1.0.0';

  // Konfigurasi Database Lokal SQLite
  static const String databaseName = 'laundryflow_local.db';
  static const int databaseVersion = 3;

  // Format Nomor Order & Identitas Default
  static const String orderPrefix = 'LK';
  static const String defaultOutletCode = 'OUT-01';
  static const String defaultDeviceCode = 'K1';

  // Konfigurasi Sinkronisasi Offline-First
  static const int syncBatchSize = 25;
  static const Duration apiConnectTimeout = Duration(seconds: 10);
  static const Duration apiReceiveTimeout = Duration(seconds: 15);
}
