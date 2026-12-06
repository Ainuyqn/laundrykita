# LaundryKita — Aplikasi Manajemen Operasional Laundry (Offline-First Mobile, Web & REST API)

**LaundryKita** adalah sistem manajemen operasional dan keuangan usaha laundry modern berarsitektur **Offline-First** yang dibangun menggunakan **Flutter (Android APK & Web)** serta terintegrasi dengan **Laravel 12 REST API + Sanctum**.

Aplikasi ini dirancang agar operasional kasir dan workshop laundry **tetap berjalan 100% normal tanpa koneksi internet** menggunakan database SQLite lokal, serta mendukung sinkronisasi dua arah otomatis ke server pusat ketika jaringan tersedia.

---

## Fitur Utama

1. **11 Modul Operasional Terpadu**:
   - **Dashboard**: Ringkasan keuangan harian, antrean proses workshop, piutang aktif, indikator sinkronisasi, aktivitas terbaru, dan grafik pendapatan vs pengeluaran 7 hari terakhir (`fl_chart`).
   - **Transaksi Baru (Kasir)**: Kalkulasi otomatis layanan kiloan (`kg`) maupun satuan (`pcs`), biaya tambahan, diskon, estimasi selesai, dan pembayaran awal (DP / Lunas / Belum Bayar).
   - **Pesanan Laundry**: Pencarian cepat nomor order (`LK-YYYYMMDD-XXXX`), filter status pengerjaan & status pembayaran, serta edit rincian pesanan tanpa menghapus histori pembayaran.
   - **Pelanggan**: Manajemen database pelanggan lengkap dengan normalisasi nomor telepon dan histori transaksi per pelanggan.
   - **Layanan & Harga**: Katalog layanan kategori *Kiloan*, *Satuan*, *Express*, dan *Perawatan Khusus* beserta durasi estimasi pengerjaan.
   - **Proses Laundry (9 Tahapan)**: Alur kerja terstruktur (*Pesanan Diterima → Menunggu Proses → Pencucian → Pengeringan → Setrika → Packing → Siap Diambil → Sudah Diambil → Selesai*) yang **terpisah secara tegas** dari status pembayaran, mendukung mode fleksibel maupun berurutan ketat.
   - **Pembayaran & Piutang**: Buku besar pembayaran *Append-Only* multi-metode (**Tunai**, **Transfer Bank**, **QRIS**) dengan perhitungan kembalian otomatis.
   - **Pengeluaran Operasional**: Pencatatan dan analitik biaya pada 10 kategori operasional (*Detergen, Pewangi, Plastik, Listrik, Air, Gaji, Sewa, Perawatan Mesin, Transportasi, Lainnya*).
   - **Laporan Bisnis & Ekspor**: Laporan *Harian, Mingguan, Bulanan, Tahunan,* dan *Rentang Kustom* yang dapat diekspor langsung ke **PDF** dan **CSV (kompatibel Microsoft Excel)**.
   - **Pengaturan**: Konfigurasi identitas usaha & kop nota, tema *Terang/Gelap/Sistem*, panel sinkronisasi cloud, serta **Backup & Restore Lokal**.
   - **Profil Pengguna & RBAC**: Pengelolaan sesi, ubah password/PIN ter-hash, serta manajemen staf 4 role (**Owner**, **Admin**, **Kasir**, **Operator**).
2. **Nota Laundry Profesional (PDF 80mm & A5)**:
   - Pratinjau visual struk *Thermal Roll 80mm* dan *Nota A5*, simpan PDF, bagikan ke WhatsApp/aplikasi lain, cetak langsung, serta formatter teks thermal 32/48 kolom.
3. **Mesin Sinkronisasi Offline-Online Idempoten**:
   - *Outbox Push* berurutan sesuai hierarki *Foreign Key*, dilengkapi `idempotency_key`, jadwal *Exponential Backoff* saat koneksi gagal, dan *Delta Pull* atomik yang melindungi data lokal berstatus `pending`.
4. **Backup & Restore Data Lokal Berproteksi SHA-256**:
   - Pencadangan seluruh 13 tabel SQLite ke berkas `.json` terverifikasi *checksum* kriptografis **SHA-256** dengan pemulihan transaksional atomik anti-kehilangan data.
5. **Dukungan Ganda Web & APK Mobile**:
   - Satu basis kode yang sama dapat dijalankan di browser (**Chrome / Edge** dengan pratinjau bingkai HP APK maupun layar penuh) serta dikompilasi menjadi **Android APK** siap pasang.

---

## Teknologi yang Digunakan

### Frontend Mobile & Web (`laundryflow_mobile/`)
- **Framework & Bahasa**: Flutter `3.50.x`, Dart `3.14.x`, Material Design 3
- **State Management & Navigasi**: `flutter_riverpod`, `go_router`
- **Database Lokal**: `sqflite` (Android SQLite), `sqflite_common_ffi_web` (WebAssembly + IndexedDB untuk Web), `sqflite_common_ffi` (pengujian otomatis)
- **Keamanan**: `flutter_secure_storage` (Android Keystore), `crypto` (Salted Iterated SHA-256 password hashing & checksum backup)
- **Dokumen, Grafik & Jaringan**: `pdf`, `printing`, `csv`, `fl_chart`, `dio`, `connectivity_plus`, `share_plus`, `file_picker`

### Backend REST API (`laundryflow_backend/`)
- **Framework & Bahasa**: Laravel `12.x`, PHP `^8.2`
- **Autentikasi & Keamanan**: `laravel/sanctum` (Bearer Token API) + Middleware RBAC 4 Role
- **Database**: MySQL `8.0+` / MariaDB (juga kompatibel penuh dengan SQLite untuk pengembangan cepat)
- **Pengujian & Kualitas Kode**: PHPUnit `11.5`, Laravel Pint

---

## Struktur Direktori Monorepo

```text
.
├── docs/                       # Dokumentasi arsitektur, skema ERD 11 tabel, dependency & roadmap
├── laundryflow_mobile/         # Source code utama aplikasi Flutter (Android APK & Web)
│   ├── android/                # Konfigurasi Gradle, AndroidManifest, R8/ProGuard
│   ├── lib/                    # Kode sumber utama (core, database, models, repositories, services, providers, screens, widgets)
│   ├── test/                   # 15 suite pengujian unit, widget, dan integrasi End-to-End (38 tests)
│   └── web/                    # Konfigurasi PWA & worker SQLite WASM untuk browser
├── laundryflow_backend/        # Source code server Laravel 12 REST API + Sanctum
│   ├── app/                    # Controllers API v1, Domain Services, Models UUID, Middleware RBAC, FormRequests
│   ├── database/               # Migrations 11 tabel inti & DatabaseSeeder
│   ├── routes/api.php          # Definisi endpoint REST API /api/v1/*
│   └── tests/Feature/          # Pengujian fitur API & sinkronisasi idempoten
├── scripts/                    # Skrip bantu peluncur Web, Emulator Android, & diagnostik Windows
├── BUKA_WEB_CEPAT.bat          # Peluncur cepat pratinjau Web lokal (http://127.0.0.1:5050)
├── JALANKAN_WEB_LIVE.bat       # Peluncur mode pengembangan Web Live Hot-Reload
├── JALANKAN_APLIKASI.bat       # Peluncur otomatis Emulator Android + instalasi APK
└── UPDATE_APK_MOBILE.bat       # Skrip kompilasi ulang APK Android Release
```

---

## Persyaratan Instalasi

- **Flutter SDK**: `>= 3.50.0` (Dart `>= 3.14.0`)
- **Java / JDK**: JDK `17` atau `21` (misal JBR bawaan Android Studio)
- **Android SDK**: Platform SDK `34+` (Min SDK Android `24` / Android 7.0+)
- **PHP & Composer** *(opsional, khusus jika menjalankan server sinkronisasi Laravel)*: PHP `>= 8.2`, Composer `2.x`
- **Database Server** *(opsional untuk backend)*: MySQL `8.0+` / MariaDB `10.6+` atau ekstensi PHP `pdo_sqlite`

---

## Panduan Instalasi Dependency

### 1. Aplikasi Flutter (Mobile & Web)
```bash
cd laundryflow_mobile
flutter pub get
```
*(Jika ingin memperbarui worker SQLite Web secara manual)*:
```bash
dart run sqflite_common_ffi_web:setup
```

### 2. Backend Laravel REST API *(Opsional — Aplikasi Mobile Tetap Berjalan Tanpa Backend)*
```bash
cd laundryflow_backend
composer install
cp .env.example .env
php artisan key:generate
```

---

## Konfigurasi Database

### A. Database Lokal Aplikasi (Otomatis)
Aplikasi mobile Android dan Web menginisialisasi seluruh **11 tabel inti + 2 tabel antrean lokal** secara otomatis saat pertama kali dibuka, lengkap dengan katalog awal 11 layanan laundry dan akun Owner bawaan tanpa memerlukan konfigurasi manual.

### B. Database Server Laravel (MySQL atau SQLite)
1. **Mode Cepat SQLite (Default `.env.example`)**:
   Pastikan `DB_CONNECTION=sqlite` pada file `laundryflow_backend/.env`, buat file kosong `database/database.sqlite`, lalu jalankan migrasi:
   ```bash
   php artisan migrate --seed
   ```
2. **Mode Produksi MySQL (`.env.mysql.example`)**:
   Buat database baru di MySQL (contoh: `laundrykita_db`), lalu sesuaikan `laundryflow_backend/.env`:
   ```env
   DB_CONNECTION=mysql
   DB_HOST=127.0.0.1
   DB_PORT=3306
   DB_DATABASE=laundrykita_db
   DB_USERNAME=root
   DB_PASSWORD=password_mysql_anda
   ```
   Kemudian jalankan migrasi beserta data awal:
   ```bash
   php artisan migrate --seed
   ```

---

## Cara Menjalankan Project

### 1. Menjalankan Tampilan Web (Chrome / Edge)
```bash
cd laundryflow_mobile
flutter run -d chrome --web-port=5050
```
Pada bagian atas browser tersedia tombol pengalih instan **`[Tampilan HP APK]`** dan **`[Layar Penuh Web]`**.

### 2. Menjalankan di Perangkat Android / Emulator
```bash
cd laundryflow_mobile
flutter run
```

### 3. Mem-build APK Android Production (`Release`)
```bash
cd laundryflow_mobile
flutter build apk --release
```
Hasil berkas APK siap pasang berada di: `laundryflow_mobile/build/app/outputs/flutter-apk/app-release.apk`.

### 4. Menjalankan Server Backend Laravel API
```bash
cd laundryflow_backend
php artisan serve --host=0.0.0.0 --port=8000
```

### 5. Menjalankan Pengujian Otomatis (QA)
```bash
# Analisis statis & seluruh suite test Flutter
cd laundryflow_mobile
flutter analyze
flutter test

# Pemeriksaan gaya kode & test fitur API Laravel
cd ../laundryflow_backend
php ./vendor/bin/pint --test
php artisan test
```

---

## Panduan Penggunaan Aplikasi

1. **Login Pertama Kali (Mode Offline Mandiri)**:
   - Buka aplikasi **LaundryKita**, klik tombol **"Isi Akun Awal"** atau masukkan:
     - **Email**: `owner@laundrykita.local`
     - **Password / PIN**: `123456`
   - Segera ubah password/PIN awal melalui menu **Profil Pengguna → Ubah Password / PIN**.
2. **Alur Operasional Harian**:
   - Tambahkan data pelanggan di menu **Pelanggan** (atau langsung saat membuat order di menu **Transaksi**).
   - Pilih satu atau beberapa layanan kiloan (`kg`)/satuan (`pcs`) di **Transaksi**, masukkan berat/jumlah, biaya tambahan/diskon bila ada, serta pembayaran awal.
   - Pantau dan perbarui tahapan cucian di menu **Proses Laundry** hingga status *Siap Diambil* / *Selesai*.
   - Catat pelunasan piutang di menu **Pembayaran** dan cetak/bagikan struk dari tombol **Nota PDF** pada detail pesanan.
3. **Menghubungkan Sinkronisasi Server & Backup Data**:
   - Untuk menyambungkan ke server Laravel, buka **Pengaturan → Atur Server**, isi URL server (misal `http://10.0.2.2:8000` untuk emulator atau alamat IP/domain server Anda), login menggunakan akun server, lalu tekan **Sinkronkan Sekarang**.
   - Untuk mencadangkan data secara lokal tanpa internet, buka **Pengaturan → Buat Backup Lokal** atau **Bagikan Backup** untuk menyimpan berkas `.json` ber-checksum SHA-256 ke Google Drive/perangkat lain.
