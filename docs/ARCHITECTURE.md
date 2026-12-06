# Arsitektur Sistem LaundryKita (Fase 1)

## 1. Ringkasan Eksekutif
**LaundryKita** adalah sistem manajemen operasional laundry kelas produksi berbasis **Android (Flutter)** dengan pendekatan **Offline-First** penuh dan dukungan sinkronisasi dua arah ke **Laravel REST API + MySQL**.

Prinsip utama arsitektur:
1. **Local Database as Single Source of Truth di UI**: Seluruh layar mobile membaca dan menulis ke **SQLite** terlebih dahulu. Aplikasi tetap berjalan 100% untuk operasional harian walaupun server Laravel mati atau tidak ada koneksi internet.
2. **Standalone Local Bootstrap**: Saat pertama kali diinstal tanpa server, pemilik dapat menginisialisasi Outlet & Akun Owner lokal terlebih dahulu, lalu menautkan URL server Laravel kapan saja di menu **Pengaturan > Sinkronisasi**.
3. **Collision-Free Identity**: Semua entitas utama menggunakan **UUID v4** yang dibuat di klien sebagai identitas primer lintas perangkat.
4. **Deterministic Financial Ledger**: Pembayaran (`payments`) dicatat secara *append-only* (tidak pernah ditimpa/dihapus saat edit pesanan), dan status lunas/piutang dihitung secara deterministik dari akumulasi pembayaran sah.

---

## 2. Diagram Arsitektur Offline-First

```mermaid
flowchart TD
    UI["Flutter UI Layer (Material Design 3)"]
    RP["State Management Layer (Flutter Riverpod)"]
    SVC["Domain & Calculation Services"]
    REPO["Repository Layer (Offline-First)"]
    SQLITE[("SQLite Local DB\n(Tables + Sync Outbox Queue)")]
    SEC["Flutter Secure Storage\n(Sanctum Token & Offline Session Verifier)"]
    SYNC["Sync Engine Worker\n(Connectivity + Retry + Conflict Resolver)"]
    API["Laravel 11/12 REST API\n(Sanctum + Services + Policies)"]
    MYSQL[("MySQL 8.0 / MariaDB\nServer Database")]

    UI --> RP
    RP --> SVC
    SVC --> REPO
    REPO --> SQLITE
    REPO --> SEC
    SQLITE <--> SYNC
    SYNC <-->|"HTTPS JSON (Dio)\nIdempotent Push & Delta Pull"| API
    API --> MYSQL
```

---

## 3. Keputusan Teknis Utama

| Komponen | Pilihan Teknologi | Alasan Arsitektural |
| :--- | :--- | :--- |
| **UI Framework** | Flutter (Material Design 3) | Performa native di Android, kontrol penuh atas komponen adaptif, responsif, mendukung tema terang/gelap. |
| **State Management** | `flutter_riverpod` | Compile-safe, tidak terikat `BuildContext` (penting untuk *background sync engine* & *connectivity stream*), mudah diuji unit test. |
| **Navigasi** | `go_router` | Mendukung *role-based route guard*, *auth redirect*, dan struktur *shell navigation* (Bottom Navigation + Navigation Drawer). |
| **Database Lokal** | `sqflite` | Stabil di Android, mendukung transaksi ACID penuh untuk menggabungkan mutasi bisnis + antrean sinkronisasi (`sync_queue`) secara atomik. |
| **Penyimpanan Kredensial** | `flutter_secure_storage` | Menyimpan token Laravel Sanctum & *salted password verifier* di Android EncryptedSharedPreferences/Keystore tanpa plaintext. |
| **HTTP Client** | `dio` | Mendukung interceptor token otomatis, timeout ketat saat sinyal lemah, dan retry terkontrol. |
| **Nota & Ekspor Laporan** | `pdf`, `printing`, `csv`, `share_plus` | Pembuatan PDF nota & laporan langsung di perangkat secara offline tanpa memerlukan server. |
| **Backend API** | Laravel + Sanctum + Service Layer | Pemisahan tegas antara `Controller` → `FormRequest` → `Service` → `Policy` → `ApiResource`. |

---

## 4. Strategi Nomor Order & Perhitungan Harga

### 4.1 Format Nomor Order Aman Offline
- Primary Key internal: `id` berupa **UUID v4** (contoh: `9c3e7f10-53a2-4e8d-9b12-8b0d7421a901`).
- Nomor order tampilan kasir/nota:
  - Format default: `LF-YYYYMMDD-XXXX` (contoh: `LK-20261126-0001`), di-generate secara atomik dalam transaksi SQLite per tanggal lokal.
  - Dukungan multi-perangkat: Setiap instalasi memiliki `device_code` 2–4 karakter pada pengaturan (misal `K1` untuk Kasir 1). Jika mode multi-perangkat diaktifkan, format otomatis menjadi `LK-20261126-K1-0001`, sehingga 100% bebas bentrok saat disinkronkan ke satu outlet di server MySQL.

### 4.2 Algoritma Perhitungan Harga
Seluruh nilai uang disimpan dalam tipe `INTEGER` (Rupiah penuh) untuk mencegah kesalahan pembulatan *floating-point*:
- **Layanan Kiloan (`unit_type = 'kg'`)**:
  `serviceSubtotal = round(weightKg * pricePerUnit)`
- **Layanan Satuan (`unit_type = 'pcs'`)**:
  `serviceSubtotal = quantity * pricePerUnit`
- **Multi-item / Layanan Tambahan**:
  `itemsTotal = sum(serviceSubtotal setiap item)`
- **Total Tagihan**:
  `grandTotal = max(0, itemsTotal + additionalFee - discountAmount)`
- **Sisa Tagihan & Status Pembayaran**:
  `remainingAmount = max(0, grandTotal - totalPaidAmount)`
  - `unpaid` jika `totalPaidAmount == 0`
  - `partial` jika `0 < totalPaidAmount < grandTotal`
  - `paid` jika `totalPaidAmount >= grandTotal`

---

## 5. Arsitektur Sinkronisasi & Penanganan Konflik

### 5.1 Metadata Standar Setiap Tabel Sinkronisasi
- `id` (`CHAR(36)` / `TEXT` UUID PK)
- `outlet_id` (`CHAR(36)` / `TEXT`, disiapkan untuk multi-outlet)
- `created_at` (`TEXT` ISO-8601 UTC di SQLite / `TIMESTAMP` di MySQL)
- `updated_at` (`TEXT` ISO-8601 UTC di SQLite / `TIMESTAMP` di MySQL)
- `deleted_at` (`TEXT` nullable untuk *soft delete*)
- `sync_status` (`pending` | `syncing` | `synced` | `failed`)
- `sync_version` (`INTEGER` mulai dari `1`, naik setiap kali record diubah)
- `device_id` (`TEXT` identitas perangkat terakhir yang mengubah)

### 5.2 Alur Sinkronisasi 10 Langkah
1. **Deteksi Koneksi**: `connectivity_plus` + *health ping* ringan ke `/api/v1/health`.
2. **Ambil Antrean Lokal**: Ambil batch dari `sync_queue` berstatus `pending` atau `failed` (yang sudah melewati jadwal *exponential backoff*), urut berdasarkan urutan ketergantungan FK (`customers` → `services` → `orders` → `order_items` → `order_status_histories` → `payments` → `expenses`).
3. **Kirim Batch ke Laravel API**: Endpoint `/api/v1/sync/push` dengan `idempotency_key` unik per operasi.
4. **Validasi Backend**: Laravel memvalidasi struktur, kepemilikan outlet, dan hak akses role.
5. **Simpan Idempoten di Server**: Jika `idempotency_key` sudah pernah diproses, server mengembalikan respons sukses yang sama tanpa menggandakan data.
6. **Tarik Perubahan Server (Delta Pull)**: Endpoint `/api/v1/sync/pull?since=<last_synced_at>` mengambil perubahan dari perangkat lain pada outlet yang sama.
7. **Perbarui Database Lokal**: Terapkan perubahan server dalam transaksi SQLite tanpa menimpa record lokal yang masih berstatus `pending`!
8. **Tandai Berhasil**: Ubah `sync_status = 'synced'` dan simpan `last_synced_at`.
9. **Catat Kegagalan**: Jika terjadi error validasi/jaringan, simpan pesan error ke `sync_logs`, naikkan `retry_count`, dan set `sync_status = 'failed'` tanpa menghapus data lokal.
10. **Mekanisme Retry**: Jadwalkan ulang otomatis dengan *exponential backoff* (`5s`, `15s`, `45s`, `120s`, maks `300s`) atau pemicu manual tombol **Sinkronkan Sekarang**.

### 5.3 Strategi Resolusi Konflik Aman
- **Pembayaran (`payments`) & Riwayat Status (`order_status_histories`)**: Bersifat *append-only* berbasis UUID. Dua kasir di dua perangkat yang mencatat pembayaran berbeda akan tergabung (*merge*) keduanya tanpa saling menimpa, lalu total bayar dihitung ulang otomatis.
- **Pesanan (`orders`)**: Tidak pernah menimpa perubahan lokal yang belum terkirim (`pending`). Jika `sync_version` server lebih tinggi dari basis versi klien, server menggabungkan riwayat status dan mencatat detail perbedaan pada `sync_logs` untuk audit Owner/Admin.
- **Penghapusan Data**: Menggunakan *Soft Delete* (`deleted_at`). Pelanggan atau pesanan yang sudah memiliki histori pembayaran tidak boleh dihapus permanen (*hard delete*).

---

## 6. Role & Matriks Hak Akses (RBAC)

| Modul / Aksi | Owner | Admin | Kasir | Operator |
| :--- | :---: | :---: | :---: | :---: |
| Lihat Dashboard Operasional | Ya | Ya | Ya | Terbatas |
| Lihat Grafik Keuangan & Laporan Lengkap | Ya | Terbatas | Tidak | Tidak |
| Kelola Pelanggan (CRUD) | Ya | Ya | Tambah/Edit | Lihat |
| Buat Transaksi & Cetak Nota | Ya | Ya | Ya |Lihat |
| Kelola Pembayaran / Pelunasan | Ya | Ya | Ya | Tidak |
| Ubah Status Proses Laundry (9 Tahap) | Ya | Ya | Siap/Diambil | Ya |
| Kelola Layanan & Harga | Ya | Ya | Lihat | Lihat |
| Catat & Kelola Pengeluaran | Ya | Ya | Tambah | Tidak |
| Kelola Pengguna & Outlet | Ya | Tidak | Tidak | Tidak |
| Pengaturan Usaha, Sinkronisasi & Backup | Ya | Backup Lokal | Tidak | Tidak |
