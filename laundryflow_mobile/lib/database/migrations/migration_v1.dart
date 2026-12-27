import 'package:sqflite/sqflite.dart';

import '../database_tables.dart';

/// Migrasi Skema Versi 1: Membuat 11 tabel inti + antrean sinkronisasi + sequence nomor order + indeks.
class MigrationV1 {
  MigrationV1._();

  static Future<void> execute(DatabaseExecutor db) async {
    // 1. outlets
    await db.execute('''
      CREATE TABLE ${DatabaseTables.outlets} (
        id TEXT PRIMARY KEY,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        address TEXT,
        phone TEXT,
        logo_path TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1
      )
    ''');

    // 2. users
    await db.execute('''
      CREATE TABLE ${DatabaseTables.users} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        phone TEXT,
        password_hash TEXT NOT NULL,
        role TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT
      )
    ''');

    // 3. customers
    await db.execute('''
      CREATE TABLE ${DatabaseTables.customers} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        name TEXT NOT NULL,
        phone TEXT NOT NULL,
        address TEXT,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT
      )
    ''');

    // 4. services
    await db.execute('''
      CREATE TABLE ${DatabaseTables.services} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        unit_type TEXT NOT NULL CHECK (unit_type IN ('kg', 'pcs')),
        price INTEGER NOT NULL CHECK (price >= 0),
        estimated_hours INTEGER NOT NULL DEFAULT 48 CHECK (estimated_hours > 0),
        description TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT
      )
    ''');

    // 5. orders
    await db.execute('''
      CREATE TABLE ${DatabaseTables.orders} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        order_number TEXT NOT NULL,
        customer_id TEXT NOT NULL,
        customer_name_snapshot TEXT NOT NULL,
        customer_phone_snapshot TEXT NOT NULL,
        created_by TEXT,
        created_by_name TEXT NOT NULL,
        transaction_date TEXT NOT NULL,
        estimated_completion_at TEXT NOT NULL,
        picked_up_at TEXT,
        laundry_status TEXT NOT NULL,
        subtotal_amount INTEGER NOT NULL CHECK (subtotal_amount >= 0),
        additional_fee INTEGER NOT NULL DEFAULT 0 CHECK (additional_fee >= 0),
        additional_fee_note TEXT,
        discount_amount INTEGER NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
        total_amount INTEGER NOT NULL CHECK (total_amount >= 0),
        paid_amount INTEGER NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
        remaining_amount INTEGER NOT NULL DEFAULT 0 CHECK (remaining_amount >= 0),
        payment_status TEXT NOT NULL CHECK (payment_status IN ('unpaid', 'partial', 'paid')),
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT,
        UNIQUE (outlet_id, order_number),
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT,
        FOREIGN KEY (customer_id) REFERENCES ${DatabaseTables.customers}(id) ON DELETE RESTRICT,
        FOREIGN KEY (created_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
      )
    ''');

    // 6. order_items
    await db.execute('''
      CREATE TABLE ${DatabaseTables.orderItems} (
        id TEXT PRIMARY KEY,
        order_id TEXT NOT NULL,
        service_id TEXT NOT NULL,
        service_name_snapshot TEXT NOT NULL,
        unit_type TEXT NOT NULL CHECK (unit_type IN ('kg', 'pcs')),
        weight_kg REAL NOT NULL DEFAULT 0,
        quantity INTEGER NOT NULL DEFAULT 0,
        unit_price INTEGER NOT NULL CHECK (unit_price >= 0),
        subtotal INTEGER NOT NULL CHECK (subtotal >= 0),
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (order_id) REFERENCES ${DatabaseTables.orders}(id) ON DELETE CASCADE,
        FOREIGN KEY (service_id) REFERENCES ${DatabaseTables.services}(id) ON DELETE RESTRICT
      )
    ''');

    // 7. order_status_histories
    await db.execute('''
      CREATE TABLE ${DatabaseTables.orderStatusHistories} (
        id TEXT PRIMARY KEY,
        order_id TEXT NOT NULL,
        previous_status TEXT,
        new_status TEXT NOT NULL,
        changed_by TEXT,
        changed_by_name TEXT NOT NULL,
        notes TEXT,
        changed_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        device_id TEXT,
        FOREIGN KEY (order_id) REFERENCES ${DatabaseTables.orders}(id) ON DELETE CASCADE,
        FOREIGN KEY (changed_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
      )
    ''');

    // 8. payments (Buku Besar Pembayaran - Append-Only, RESTRICT delete)
    await db.execute('''
      CREATE TABLE ${DatabaseTables.payments} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        order_id TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK (amount > 0),
        payment_method TEXT NOT NULL CHECK (payment_method IN ('cash', 'transfer', 'qris')),
        payment_type TEXT NOT NULL CHECK (payment_type IN ('dp', 'partial', 'settlement', 'full')),
        payment_date TEXT NOT NULL,
        received_by TEXT,
        received_by_name TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT,
        FOREIGN KEY (order_id) REFERENCES ${DatabaseTables.orders}(id) ON DELETE RESTRICT,
        FOREIGN KEY (received_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
      )
    ''');

    // 9. expenses
    await db.execute('''
      CREATE TABLE ${DatabaseTables.expenses} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        title TEXT NOT NULL,
        category TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK (amount > 0),
        expense_date TEXT NOT NULL,
        recorded_by TEXT,
        recorded_by_name TEXT NOT NULL,
        notes TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        device_id TEXT,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT,
        FOREIGN KEY (recorded_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
      )
    ''');

    // 10. settings
    await db.execute('''
      CREATE TABLE ${DatabaseTables.settings} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT,
        setting_key TEXT NOT NULL,
        setting_value TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        UNIQUE (outlet_id, setting_key),
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE CASCADE
      )
    ''');

    // 11. sync_logs
    await db.execute('''
      CREATE TABLE ${DatabaseTables.syncLogs} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT,
        device_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        action TEXT NOT NULL,
        idempotency_key TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL,
        retry_count INTEGER NOT NULL DEFAULT 0,
        error_message TEXT,
        payload_snapshot TEXT,
        synced_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 12. sync_queue (Antrean Outbox Lokal Offline-First)
    await db.execute('''
      CREATE TABLE ${DatabaseTables.syncQueue} (
        id TEXT PRIMARY KEY,
        idempotency_key TEXT NOT NULL UNIQUE,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        action TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at TEXT,
        last_error TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 13. order_sequences (Counter Atomik Nomor Order Harian Offline)
    await db.execute('''
      CREATE TABLE ${DatabaseTables.orderSequences} (
        outlet_id TEXT NOT NULL,
        device_code TEXT NOT NULL,
        date_token TEXT NOT NULL,
        last_sequence INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (outlet_id, device_code, date_token)
      )
    ''');

    // 14. security_audit_logs (Catatan Audit Keamanan & Aktivitas Owner-Only)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.securityAuditLogs} (
        id TEXT PRIMARY KEY,
        event_type TEXT NOT NULL,
        severity TEXT NOT NULL,
        description TEXT NOT NULL,
        actor_email TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    // 15. inventory_items (Master Stok Bahan Deterjen, Pewangi, & Operasional — Sprint 2 PB-06)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.inventoryItems} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        unit TEXT NOT NULL,
        current_stock REAL NOT NULL DEFAULT 0 CHECK (current_stock >= 0),
        min_stock REAL NOT NULL DEFAULT 0 CHECK (min_stock >= 0),
        unit_cost INTEGER NOT NULL DEFAULT 0 CHECK (unit_cost >= 0),
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT
      )
    ''');

    // 16. inventory_movements (Buku Besar Mutasi Stok Masuk, Pemakaian, & Opname — Sprint 2 PB-06)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseTables.inventoryMovements} (
        id TEXT PRIMARY KEY,
        outlet_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        movement_type TEXT NOT NULL,
        quantity_delta REAL NOT NULL,
        stock_before REAL NOT NULL,
        stock_after REAL NOT NULL CHECK (stock_after >= 0),
        total_cost INTEGER NOT NULL DEFAULT 0 CHECK (total_cost >= 0),
        notes TEXT,
        recorded_by TEXT,
        recorded_by_name TEXT NOT NULL,
        created_at TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        sync_version INTEGER NOT NULL DEFAULT 1,
        FOREIGN KEY (outlet_id) REFERENCES ${DatabaseTables.outlets}(id) ON DELETE RESTRICT,
        FOREIGN KEY (item_id) REFERENCES ${DatabaseTables.inventoryItems}(id) ON DELETE RESTRICT,
        FOREIGN KEY (recorded_by) REFERENCES ${DatabaseTables.users}(id) ON DELETE SET NULL
      )
    ''');

    // Pembuatan Indeks Performa Query & Sinkronisasi
    final indexStatements = <String>[
      'CREATE INDEX idx_customers_outlet_name ON ${DatabaseTables.customers}(outlet_id, name)',
      'CREATE INDEX idx_customers_outlet_phone ON ${DatabaseTables.customers}(outlet_id, phone)',
      'CREATE INDEX idx_customers_sync ON ${DatabaseTables.customers}(sync_status)',
      'CREATE INDEX idx_services_outlet_active ON ${DatabaseTables.services}(outlet_id, is_active)',
      'CREATE INDEX idx_orders_customer ON ${DatabaseTables.orders}(customer_id)',
      'CREATE INDEX idx_orders_status ON ${DatabaseTables.orders}(outlet_id, laundry_status)',
      'CREATE INDEX idx_orders_payment_status ON ${DatabaseTables.orders}(outlet_id, payment_status)',
      'CREATE INDEX idx_orders_tx_date ON ${DatabaseTables.orders}(outlet_id, transaction_date)',
      'CREATE INDEX idx_orders_sync ON ${DatabaseTables.orders}(sync_status)',
      'CREATE INDEX idx_order_items_order ON ${DatabaseTables.orderItems}(order_id)',
      'CREATE INDEX idx_status_history_order ON ${DatabaseTables.orderStatusHistories}(order_id, changed_at)',
      'CREATE INDEX idx_payments_order ON ${DatabaseTables.payments}(order_id)',
      'CREATE INDEX idx_payments_date ON ${DatabaseTables.payments}(outlet_id, payment_date)',
      'CREATE INDEX idx_payments_sync ON ${DatabaseTables.payments}(sync_status)',
      'CREATE INDEX idx_expenses_date_cat ON ${DatabaseTables.expenses}(outlet_id, expense_date, category)',
      'CREATE INDEX idx_expenses_sync ON ${DatabaseTables.expenses}(sync_status)',
      'CREATE INDEX IF NOT EXISTS idx_inventory_items_outlet_cat ON ${DatabaseTables.inventoryItems}(outlet_id, category, is_active)',
      'CREATE INDEX IF NOT EXISTS idx_inventory_movements_item_date ON ${DatabaseTables.inventoryMovements}(item_id, created_at)',
      'CREATE INDEX idx_sync_queue_status ON ${DatabaseTables.syncQueue}(status, next_retry_at, created_at)',
    ];

    for (final sql in indexStatements) {
      await db.execute(sql);
    }
  }
}
