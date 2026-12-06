# Daftar Dependency LaundryKita (Fase 1 & Persiapan Fase 2)

Dokumen ini merinci seluruh pustaka (*dependencies*) yang telah dipilih berdasarkan kriteria **stabilitas di Android**, **kompatibilitas Offline-First**, **keamanan**, dan **kemudahan pemeliharaan**.

---

## 1. Dependency Aplikasi Mobile (Flutter — `pubspec.yaml`)

### 1.1 Production Dependencies (`dependencies`)

| Package | Kategori | Kegunaan di LaundryKita |
| :--- | :--- | :--- |
| `flutter_riverpod` | State Management | Mengelola state reaktif, injeksi repository SQLite, auth session, serta worker sinkronisasi tanpa ketergantungan `BuildContext`. |
| `go_router` | Navigasi | Routing deklaratif, proteksi akses berbasis role (RBAC guard), Bottom Navigation & Navigation Drawer. |
| `sqflite` | Database Lokal | Engine database SQLite utama untuk seluruh penyimpanan Offline-First di Android. |
| `path` & `path_provider` | File System | Resolusi lokasi database SQLite, direktori nota PDF, ekspor laporan CSV, dan penyimpanan berkas backup lokal. |
| `uuid` | Identitas Unik | Pembuatan UUID v4 bebas bentrok untuk transaksi, pelanggan, pembayaran, pengeluaran, dan *idempotency key* sinkronisasi. |
| `dio` | HTTP Client | Komunikasi REST API ke backend Laravel dengan interceptor Bearer token Sanctum, timeout, dan penanganan error terpusat. |
| `flutter_secure_storage` | Keamanan | Penyimpanan terenkripsi (Android Keystore) untuk token Sanctum dan *offline session verifier*. |
| `shared_preferences` | Preferensi UI | Penyimpanan preferensi ringan non-sensitif (mode tema Terang/Gelap, filter terakhir, status onboarding). |
| `connectivity_plus` | Deteksi Jaringan | Memantau perubahan status jaringan (Wi-Fi/Seluler/Offline) untuk memicu antrean sinkronisasi otomatis dan badge status koneksi. |
| `intl` | Lokalisasi & Format | Pemformatan mata uang Rupiah (`Rp40.000`), tanggal Indonesia (`26 Nov 2026 11:50`), dan periode laporan. |
| `fl_chart` | Visualisasi Data | Menampilkan grafik garis/batang pendapatan harian dan bulanan pada Dashboard & Laporan. |
| `pdf` & `printing` | Nota & Laporan PDF | Merender dokumen PDF Nota Laundry profesional dan Laporan Keuangan secara 100% offline serta mencetaknya. |
| `csv` | Ekspor Spreadsheet | Mengekspor laporan transaksi, pendapatan, pengeluaran, dan piutang ke format `.csv` (kompatibel Microsoft Excel). |
| `share_plus` | Berbagi Berkas | Membagikan Nota PDF ke WhatsApp pelanggan atau membagikan file ekspor laporan & backup. |
| `file_picker` | Pemulihan Backup | Memilih file backup lokal `.lfbackup.json` saat melakukan proses *Restore*. |
| `crypto` | Keamanan & Integritas | Hashing SHA-256 untuk verifikasi sesi offline ber-salt serta *checksum* integritas file backup sebelum dipulihkan. |

### 1.2 Development Dependencies (`dev_dependencies`)

| Package | Kategori | Kegunaan di LaundryKita |
| :--- | :--- | :--- |
| `flutter_test` | Pengujian | Unit test & widget test bawaan SDK Flutter. |
| `flutter_lints` | Analisis Kode | Aturan kualitas kode statis Dart/Flutter standar produksi (`flutter analyze`). |
| `sqflite_common_ffi` | Pengujian Database | Menjalankan unit test repository SQLite sesungguhnya di Windows host tanpa harus menyalakan emulator Android. |

---

## 2. Dependency Backend API (Laravel — `composer.json`)

### 2.1 Core & Production Packages

| Package / Komponen | Kegunaan di LaundryKita |
| :--- | :--- |
| `laravel/framework` (Laravel 11/12, PHP 8.2+) | Kerangka kerja utama REST API, Eloquent ORM, Migration, Seeder, Validation, Policy, & Logging. |
| `laravel/sanctum` | Autentikasi token API ringan & aman untuk perangkat mobile Android (mendukung pencabutan token per perangkat). |
| `ext-pdo_mysql` | Driver koneksi database utama ke MySQL 8.0 / MariaDB (sudah terverifikasi aktif di PHP Windows 11 Anda). |
| `ext-mbstring`, `ext-openssl`, `ext-zip` | Ekstensi standar enkripsi, manipulasi string UTF-8, dan pemrosesan paket Composer (sudah aktif). |

### 2.2 Testing & Quality Packages (`require-dev`)

| Package | Kegunaan di LaundryKita |
| :--- | :--- |
| `phpunit/phpunit` / `pestphp/pest` | Pengujian otomatis endpoint REST API, otorisasi role, perhitungan transaksi, dan idempotensi sinkronisasi. |
| `laravel/pint` | Pemeriksaan standar gaya penulisan kode PHP PSR-12. |
