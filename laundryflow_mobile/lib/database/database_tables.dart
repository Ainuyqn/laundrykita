/// Konstanta nama tabel SQLite LaundryKita (selaras dengan skema MySQL Laravel).
class DatabaseTables {
  DatabaseTables._();

  // 11 Tabel Inti (Sesuai Spesifikasi Bagian 18)
  static const String outlets = 'outlets';
  static const String users = 'users';
  static const String customers = 'customers';
  static const String services = 'services';
  static const String orders = 'orders';
  static const String orderItems = 'order_items';
  static const String orderStatusHistories = 'order_status_histories';
  static const String payments = 'payments';
  static const String expenses = 'expenses';
  static const String settings = 'settings';
  static const String syncLogs = 'sync_logs';

  // Tabel Pendukung Operasional Offline-First Lokal
  static const String syncQueue = 'sync_queue';
  static const String orderSequences = 'order_sequences';

  static const List<String> coreTables = [
    outlets,
    users,
    customers,
    services,
    orders,
    orderItems,
    orderStatusHistories,
    payments,
    expenses,
    settings,
    syncLogs,
  ];
}
