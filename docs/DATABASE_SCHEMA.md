# Rancangan Database LaundryKita (SQLite & MySQL)

Dokumen ini mendefinisikan 11 tabel inti yang konsisten antara **SQLite (Mobile Offline-First)** dan **MySQL 8.0 (Laravel Backend)** beserta relasi, kunci asing (*foreign keys*), dan indeksnya.

---

## 1. Diagram Relasi Entitas (ERD)

```mermaid
erDiagram
    OUTLETS ||--o{ USERS : "memiliki"
    OUTLETS ||--o{ CUSTOMERS : "memiliki"
    OUTLETS ||--o{ SERVICES : "menyediakan"
    OUTLETS ||--o{ ORDERS : "mencatat"
    OUTLETS ||--o{ EXPENSES : "mengeluarkan"
    OUTLETS ||--o{ SETTINGS : "mengatur"

    CUSTOMERS ||--o{ ORDERS : "memesan"
    USERS ||--o{ ORDERS : "membuat"
    ORDERS ||--|{ ORDER_ITEMS : "berisi"
    SERVICES ||--o{ ORDER_ITEMS : "digunakan_pada"
    ORDERS ||--|{ ORDER_STATUS_HISTORIES : "memiliki_riwayat"
    USERS ||--o{ ORDER_STATUS_HISTORIES : "mengubah_status"
    ORDERS ||--o{ PAYMENTS : "dibayar_melalui"
    USERS ||--o{ PAYMENTS : "menerima_pembayaran"
    USERS ||--o{ EXPENSES : "mencatat_pengeluaran"
    OUTLETS ||--o{ SYNC_LOGS : "merekam_sinkronisasi"
```

---

## 2. Daftar Tabel dan Penjelasan Relasi

### 2.1 `outlets`
Menyimpan identitas cabang usaha laundry (mendukung ekspansi multi-outlet sejak hari pertama).
- `id` (`CHAR(36)` PK, UUID)
- `code` (`VARCHAR(16)` UNIQUE, contoh: `OUT-01`)
- `name`, `address`, `phone`, `logo_path`, `is_active`
- Kolom audit & sinkronisasi: `created_at`, `updated_at`, `deleted_at`, `sync_status`, `sync_version`

### 2.2 `users`
Menyimpan akun pengguna dengan role (`owner`, `admin`, `kasir`, `operator`).
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `name`, `email` (UNIQUE), `phone`, `password_hash`, `role`, `is_active`
- Di SQLite lokal: hanya menyimpan *salted offline verifier* (bukan password plaintext), sedangkan token API disimpan di `flutter_secure_storage`.

### 2.3 `customers`
Menyimpan data pelanggan laundry.
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `name` (NOT NULL), `phone` (indexed), `address` (nullable), `notes` (nullable)
- Kolom sinkronisasi lengkap (`created_at`, `updated_at`, `deleted_at`, `sync_status`, `sync_version`, `device_id`)
- Indeks: `(outlet_id, name)`, `(outlet_id, phone)`, `(sync_status)`

### 2.4 `services`
Menyimpan katalog layanan & harga (kiloan maupun satuan).
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `name`, `category` (`kiloan`, `satuan`, `express`, `khusus`)
- `unit_type` (`kg` atau `pcs`)
- `price` (`INTEGER` Rupiah per kg atau per unit)
- `estimated_hours` (`INTEGER`, durasi estimasi pengerjaan dalam jam, misal `48` jam untuk reguler, `6` jam untuk express)
- `description` (nullable), `is_active` (`BOOLEAN`)
- Kolom sinkronisasi lengkap.

### 2.5 `orders`
Tabel induk transaksi pesanan laundry. Status pengerjaan (`laundry_status`) dipisahkan secara tegas dari status pembayaran (`payment_status`).
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `order_number` (`VARCHAR(32)` UNIQUE per outlet, contoh: `LK-20261126-0001`)
- `customer_id` (`CHAR(36)` FK → `customers.id`)
- `customer_name_snapshot`, `customer_phone_snapshot` (snapshot nama & nomor HP saat transaksi agar histori nota tetap akurat)
- `created_by` (`CHAR(36)` FK → `users.id`)
- `transaction_date` (`DATETIME` / ISO-8601)
- `estimated_completion_at` (`DATETIME` / ISO-8601)
- `picked_up_at` (`DATETIME` nullable)
- `laundry_status` (9 tahap resmi):
  1. `received` (Pesanan diterima)
  2. `queued` (Menunggu proses)
  3. `washing` (Proses pencucian)
  4. `drying` (Proses pengeringan)
  5. `ironing` (Proses setrika)
  6. `packing` (Proses packing)
  7. `ready_for_pickup` (Siap diambil)
  8. `picked_up` (Sudah diambil)
  9. `completed` (Selesai)
- `subtotal_amount` (`INTEGER`)
- `additional_fee` (`INTEGER DEFAULT 0`)
- `additional_fee_note` (`VARCHAR(255)` nullable)
- `discount_amount` (`INTEGER DEFAULT 0`)
- `total_amount` (`INTEGER`)
- `paid_amount` (`INTEGER DEFAULT 0`)
- `remaining_amount` (`INTEGER DEFAULT 0`)
- `payment_status` (`unpaid` | `partial` | `paid`)
- `notes` (`TEXT` nullable)
- Kolom sinkronisasi lengkap + indeks pada `order_number`, `customer_id`, `laundry_status`, `payment_status`, `transaction_date`, `sync_status`.

### 2.6 `order_items`
Rincian layanan dalam satu transaksi (mendukung multi-layanan dalam satu nota, baik kiloan maupun satuan, plus layanan tambahan).
- `id` (`CHAR(36)` PK, UUID)
- `order_id` (`CHAR(36)` FK → `orders.id` ON DELETE CASCADE)
- `service_id` (`CHAR(36)` FK → `services.id`)
- `service_name_snapshot` (`VARCHAR(150)`)
- `unit_type` (`kg` | `pcs`)
- `weight_kg` (`DECIMAL(10,2)` default `0`)
- `quantity` (`INTEGER` default `0`)
- `unit_price` (`INTEGER`)
- `subtotal` (`INTEGER`)
- `notes` (`VARCHAR(255)` nullable)
- Kolom sinkronisasi lengkap.

### 2.7 `order_status_histories`
Jejak audit lengkap setiap perpindahan tahapan proses laundry.
- `id` (`CHAR(36)` PK, UUID)
- `order_id` (`CHAR(36)` FK → `orders.id` ON DELETE CASCADE)
- `previous_status` (`VARCHAR(32)` nullable)
- `new_status` (`VARCHAR(32)` NOT NULL)
- `changed_by` (`CHAR(36)` FK → `users.id` nullable)
- `changed_by_name` (`VARCHAR(150)`)
- `notes` (`TEXT` nullable)
- `changed_at` (`DATETIME` NOT NULL)
- Kolom sinkronisasi (`created_at`, `updated_at`, `sync_status`, `device_id`).

### 2.8 `payments`
Buku besar pembayaran pesanan (Tunai, Transfer, QRIS; mendukung DP, cicilan/sebagian, dan pelunasan). **Tidak pernah dihapus saat pesanan diedit.**
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `order_id` (`CHAR(36)` FK → `orders.id`)
- `amount` (`INTEGER` NOT NULL)
- `payment_method` (`cash` | `transfer` | `qris`)
- `payment_type` (`dp` | `partial` | `settlement` | `full`)
- `payment_date` (`DATETIME` NOT NULL)
- `received_by` (`CHAR(36)` FK → `users.id` nullable)
- `received_by_name` (`VARCHAR(150)`)
- `notes` (`TEXT` nullable)
- Kolom sinkronisasi lengkap + indeks pada `(order_id)`, `(payment_date)`, `(payment_method)`, `(sync_status)`.

### 2.9 `expenses`
Pencatatan pengeluaran operasional laundry.
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id`)
- `title` (`VARCHAR(150)` nama pengeluaran)
- `category` (`detergen`, `pewangi`, `plastik`, `listrik`, `air`, `gaji`, `sewa`, `perawatan_mesin`, `transportasi`, `lainnya`)
- `amount` (`INTEGER` NOT NULL)
- `expense_date` (`DATETIME` NOT NULL)
- `recorded_by` (`CHAR(36)` FK → `users.id` nullable)
- `recorded_by_name` (`VARCHAR(150)`)
- `notes` (`TEXT` nullable)
- Kolom sinkronisasi lengkap + indeks pada `(expense_date)`, `(category)`, `(sync_status)`.

### 2.10 `settings`
Konfigurasi usaha & aplikasi per outlet (nama usaha, alamat nota, nomor HP nota, footer nota, aturan transisi status ketat/fleksibel, kode perangkat, URL API server, waktu backup terakhir).
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` FK → `outlets.id` nullable)
- `setting_key` (`VARCHAR(100)`)
- `setting_value` (`TEXT`)
- UNIQUE `(outlet_id, setting_key)`
- Kolom sinkronisasi lengkap.

### 2.11 `sync_logs` (ditambah `sync_queue` lokal di SQLite)
Mencatat riwayat sinkronisasi, idempotency key, konflik, dan error untuk audit serta retry otomatis.
- `id` (`CHAR(36)` PK, UUID)
- `outlet_id` (`CHAR(36)` nullable)
- `device_id` (`VARCHAR(64)`)
- `entity_type` (`VARCHAR(50)`)
- `entity_id` (`CHAR(36)`)
- `action` (`upsert` | `delete` | `pull` | `conflict`)
- `idempotency_key` (`CHAR(36)` UNIQUE)
- `status` (`pending` | `syncing` | `synced` | `failed` | `conflict_resolved`)
- `retry_count` (`INTEGER DEFAULT 0`)
- `error_message` (`TEXT` nullable)
- `payload_snapshot` (`LONGTEXT` / `JSON` nullable)
- `synced_at` (`DATETIME` nullable)
- `created_at`, `updated_at`
