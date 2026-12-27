# Dokumentasi Teknis Backlog PB-06 — Stok Bahan (Deterjen & Pewangi)

## 1. Skema Database SQLite (Migrasi `v4`)
- **`inventory_items`**: Menyimpan master data bahan operasional laundry (`id`, `outlet_id`, `name`, `category`, `unit`, `current_stock`, `min_stock`, `unit_cost`, `notes`, `is_active`, `sync_status`, `sync_version`).
- **`inventory_movements`**: Buku besar *append-only* riwayat perubahan stok (`restock` / Stok Masuk, `usage` / Pemakaian, `adjustment` / Penyesuaian Opname) lengkap dengan `stock_before`, `stock_after`, `quantity_delta`, `total_cost`, dan pencatat.
- Terintegrasi penuh dengan `LocalBackupService` (ekspor & restore atomik ber-checksum SHA-256) serta seeder awal 4 bahan (*Deterjen Cair Matic, Pewangi Laundry Sakura, Pelembut Pakaian, Plastik Packing Laundry*).

## 2. Model & Fungsi Bisnis (`InventoryRepository`)
- `getItems()` & `getSummaryMetrics()` — Filter per kategori, pencarian nama/catatan, filter khusus **Stok Menipis** (`current_stock <= min_stock`), dan kalkulasi nilai estimasi stok.
- `createItem()` & `updateItem()` — Validasi nama minimal 2 karakter, tolak nama duplikat, dan dukungan stok awal otomatis.
- `recordRestock()` — Penambahan stok masuk/belanja secara atomik dengan opsi pencatatan otomatis ke modul **Pengeluaran Operasional** (`expenses`).
- `recordUsage()` — Pengurangan stok pemakaian cucian harian dengan proteksi anti-stok negatif.
- `adjustStock()` — Koreksi jumlah fisik stok opname gudang.

## 3. Halaman & Pengujian (`InventoryScreen` & `inventory_pb06_test.dart`)
- Rute `/inventory` (**Stok Bahan** pada kelompok menu *Operasional & Katalog*, diproteksi di balik autentikasi Owner).
- Diuji melalui unit test repository SQLite dan widget test UI pada `laundryflow_mobile/test/inventory_pb06_test.dart`.
