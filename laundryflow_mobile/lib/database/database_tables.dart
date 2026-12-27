/// Konstanta nama tabel SQLite LaundryKita (selaras dengan skema MySQL Laravel + Audit Keamanan Owner).
class DatabaseTables {
  DatabaseTables._();

  // 11 Tabel Inti Domain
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

  // Tabel Pendukung Operasional Offline-First, Stok Bahan (PB-06), & Audit Keamanan Owner-Only
  static const String syncQueue = 'sync_queue';
  static const String orderSequences = 'order_sequences';
  static const String securityAuditLogs = 'security_audit_logs';
  static const String inventoryItems = 'inventory_items';
  static const String inventoryMovements = 'inventory_movements';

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

  static const List<String> allManagedTables = [
    ...coreTables,
    inventoryItems,
    inventoryMovements,
    syncQueue,
    orderSequences,
    securityAuditLogs,
  ];
}
