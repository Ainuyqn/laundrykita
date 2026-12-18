# LaundryKita — Aplikasi Khusus Pemilik (`OWNER ONLY`) Manajemen Laundry (Mobile APK, Web & REST API)

**LaundryKita** adalah sistem manajemen operasional, keuangan, dan pusat kendali sistem usaha laundry berarsitektur **Offline-First & Strict Owner-Only** yang dibangun menggunakan **Flutter (Android APK & Web)** serta terintegrasi dengan **Laravel 12 REST API + Sanctum**.

Seluruh sistem ini dirancang sebagai **Aplikasi Khusus Pemilik Tunggal (`OWNER ONLY`)**:
- Hanya terdapat **satu akun Owner** yang mengendalikan penuh seluruh aplikasi.
- **Tidak ada** fitur pendaftaran akun publik, **tidak ada** pembuatan pengguna/staf tambahan, dan **tidak ada** akses pengguna umum.
- Seluruh halaman dashboard, modul operasional, maupun endpoint API diproteksi langsung di sisi **Frontend** (`GoRouter` Session Guard) dan **Backend** (`auth:sanctum` + Middleware `EnsureOwnerOnly`).
- Tetap dapat berjalan **100% mandiri tanpa internet** menggunakan database SQLite lokal (Android & WebAssembly IndexedDB), serta mendukung sinkronisasi dua arah idempoten ke server Laravel ketika koneksi tersedia.

---

## Fitur Aplikasi & Dashboard Khusus Owner

### A. Pusat Kendali Owner (*Owner Dashboard & Control Center*)
1. **Beranda (Dashboard Utama)**:
   - Ringkasan omzet, pembayaran diterima, pengeluaran, dan arus kas bersih harian.
   - Pemantauan antrean proses workshop, piutang belum lunas, indikator sinkronisasi, grafik pendapatan vs pengeluaran 7 hari (`fl_chart`), serta kartu akses cepat ke **Pusat Kendali Sistem Owner**.
2. **Manajemen Aplikasi (Seluruh Modul Inti Operasional Laundry)**:
   - **Transaksi Baru (Kasir)**: Kalkulasi otomatis layanan kiloan (`kg`) maupun satuan (`pcs`), biaya tambahan, diskon, estimasi selesai, dan pembayaran awal (*Belum Bayar / DP / Lunas*).
   - **Pesanan Laundry**: Pencarian nomor order (`LK-YYYYMMDD-XXXX`), filter status pengerjaan & pembayaran, serta revisi item pesanan tanpa merusak buku besar pembayaran.
   - **Pelanggan**: Database pelanggan dengan normalisasi nomor telepon dan rekam jejak transaksi.
   - **Layanan & Harga**: Pengelolaan katalog layanan *Kiloan*, *Satuan*, *Express*, dan *Perawatan Khusus* beserta estimasi jam pengerjaan.
   - **Proses Laundry (9 Tahapan)**: Alur *Pesanan Diterima → Menunggu Proses → Pencucian → Pengeringan → Setrika → Packing → Siap Diambil → Sudah Diambil → Selesai* (mode fleksibel maupun berurutan ketat).
   - **Pembayaran & Piutang**: Buku besar pembayaran *Append-Only* multi-metode (**Tunai**, **Transfer Bank**, **QRIS**) dengan hitung kembalian otomatis.
   - **Pengeluaran Operasional**: Pencatatan biaya pada 10 kategori operasional (*Detergen, Pewangi, Plastik, Listrik, Air, Gaji, Sewa, Perawatan Mesin, Transportasi, Lainnya*).
   - **Laporan Bisnis & Nota PDF**: Ekspor laporan (*Harian, Mingguan, Bulanan, Tahunan, Rentang Kustom*) ke **PDF** & **CSV Excel**, serta cetak/bagikan **Nota Thermal 80mm** dan **Nota A5**.
3. **Pengaturan Sistem & Manajemen Konfigurasi**:
   - Pengaturan nama aplikasi/usaha, alamat outlet, nomor kontak, catatan kaki struk, pajak default (`%`), format nomor order, urutan ketat tahapan cucian, tema (*Terang / Gelap / Sistem*), serta URL koneksi REST API.
4. **Manajemen Database**:
   - Inspeksi jumlah baris *real-time* pada seluruh **14 tabel terkelola** SQLite (`v3`), verifikasi integritas *Foreign Key* (`PRAGMA foreign_key_check`), dan optimasi ruang penyimpanan (`VACUUM` & pembersihan log sinkronisasi selesai).
5. **Manajemen File**:
   - Inventaris berkas cadangan lokal beserta ukuran berkas, waktu modifikasi, pratinjau/ekspor berkas lintas platform (Android & unduhan langsung di Browser Web).
6. **Monitoring Aktivitas & Riwayat Perubahan**:
   - Pencatatan waktu nyata seluruh peristiwa autentikasi & perubahan konfigurasi sensitif pada tabel `security_audit_logs`, berdampingan dengan riwayat perubahan status pesanan (`order_status_histories`) dan antrean sinkronisasi (`sync_queue`).
7. **Backup dan Restore Data Terverifikasi SHA-256**:
   - Pencadangan seluruh 14 tabel database ke berkas `.json` ber-checksum kriptografis **SHA-256** dan pemulihan transaksional atomik.
8. **Manajemen Keamanan**:
   - Status penegakan kebijakan `STRICT_OWNER_ONLY`, pengaturan batas waktu sesi otomatis (*Auto Session Timeout*: 15, 30, 60, 120, atau 240 menit), serta pencabutan paksa seluruh sesi & token API.
9. **Pengaturan Profil Owner & Logout**:
   - Pembaruan identitas Owner (nama, email, nomor telepon), rotasi password kuat ter-hash yang mencabut seluruh token lama, serta tombol **Logout Owner** dengan invalidasi sesi penuh.

---

## Teknologi yang Digunakan

### 1. Frontend Mobile & Web (`laundryflow_mobile/`)
- **Framework & Bahasa**: Flutter `3.50.x`, Dart `3.14.x`, Material Design 3
- **State Management & Routing**: `flutter_riverpod`, `go_router` (dilengkapi *Auth Redirect Guard* Owner)
- **Database Lokal**: `sqflite` (Android SQLite v3), `sqflite_common_ffi_web` (WebAssembly + IndexedDB untuk Web), `sqflite_common_ffi` (pengujian otomatis)
- **Keamanan Lokal**: `flutter_secure_storage` (Android Keystore), `crypto` (Salted Iterated SHA-256 12.000 iterasi + perbandingan *constant-time*)
- **Dokumen, Grafik & Jaringan**: `pdf`, `printing`, `csv`, `fl_chart`, `dio`, `connectivity_plus`, `share_plus`, `file_picker`

### 2. Backend REST API (`laundryflow_backend/`)
- **Framework & Bahasa**: Laravel `12.x`, PHP `^8.2`
- **Autentikasi & Otorisasi**: `laravel/sanctum` (Stateful Cookie CSRF + Bearer Token berbatas waktu) & Middleware khusus `EnsureOwnerOnly` (`owner.only`)
- **Database**: MySQL `8.0+` / MariaDB `10.6+` atau SQLite
- **Kualitas Kode & Pengujian**: PHPUnit `11.5`, Laravel Pint

### 3. Otomatisasi Git & GitHub (`scripts/`, `.githooks/`, `.agents/`)
- **Pipeline Sinkronisasi Aman**: PowerShell `scripts/safe_github_sync.ps1` & `SYNC_GITHUB.bat`
- **Git Hooks**: `.githooks/pre-commit` & `.githooks/pre-push`
- **Otomatisasi Workspace Antigravity**: `AGENTS.md` & `.agents/hooks.json`

---

## Struktur Direktori Project

```text
.
├── .agents/                    # Hook otomatis workspace Antigravity (pemeriksa sinkronisasi GitHub)
├── .githooks/                  # Git pre-commit & pre-push hooks (pemindai rahasia & proteksi branch/remote)
├── docs/                       # Dokumentasi arsitektur, ERD, dependency, & roadmap
├── laundryflow_mobile/         # Aplikasi Flutter (Android APK & Web)
│   ├── android/                # Konfigurasi Gradle, AndroidManifest, R8/ProGuard
│   ├── lib/                    # Kode sumber utama (core, database, models, repositories, services, providers, screens, widgets)
│   ├── test/                   # 15 suite pengujian otomatis unit, widget, keamanan Owner, & E2E
│   └── web/                    # Konfigurasi PWA & worker SQLite WASM untuk browser
├── laundryflow_backend/        # Server Laravel 12 REST API + Sanctum (Mode Owner-Only)
│   ├── app/                    # Controllers API v1, SystemControlController, Middleware EnsureOwnerOnly, Services, Models
│   ├── database/               # Migrations & DatabaseSeeder tanpa password bawaan
│   ├── routes/                 # Proteksi endpoint /api/v1/* di bawah auth:sanctum + owner.only
│   └── tests/Feature/          # Pengujian keamanan Owner-Only, brute-force limiter, & sinkronisasi API
├── scripts/                    # Skrip safe_github_sync.ps1, peluncur Web, & Emulator Android
├── AGENTS.md                   # Aturan permanen arsitektur Owner-Only & sinkronisasi otomatis GitHub
├── BUKA_WEB_CEPAT.bat          # Peluncur pratinjau Web cepat (http://127.0.0.1:5050)
├── JALANKAN_WEB_LIVE.bat       # Peluncur pengembangan Web Live
├── JALANKAN_APLIKASI.bat       # Peluncur Emulator Android + aplikasi
├── SYNC_GITHUB.bat             # Eksekutor 1-klik validasi keamanan, testing, commit, & push ke GitHub
└── UPDATE_APK_MOBILE.bat       # Skrip kompilasi ulang APK Android Release
```

---

## Instalasi & Konfigurasi

### Persyaratan Sistem
- **Flutter SDK**: `>= 3.50.0` (Dart `>= 3.14.0`)
- **JDK & Android SDK**: JDK `17`/`21`, Android Platform SDK `34+` (Min SDK `24`)
- **PHP & Composer** *(opsional, bila menjalankan server sinkronisasi Laravel)*: PHP `>= 8.2`, Composer `2.x`
- **Git & GitHub CLI**: `git` dan `gh` (terautentikasi ke akun pemilik repositori)

### 1. Instalasi Aplikasi Flutter (Mobile & Web)
```bash
cd laundryflow_mobile
flutter pub get
```

### 2. Instalasi & Konfigurasi Server Backend Laravel *(Opsional)*
```bash
cd laundryflow_backend
composer install
cp .env.example .env
php artisan key:generate
```

#### Konfigurasi Database Backend (`laundryflow_backend/.env`)
- **SQLite (Pengembangan Cepat)**:
  Biarkan `DB_CONNECTION=sqlite`, pastikan berkas `database/database.sqlite` tersedia, lalu jalankan:
  ```bash
  php artisan migrate --seed
  ```
- **MySQL / MariaDB (Produksi — lihat `.env.mysql.example`)**:
  Sesuaikan kredensial database pada berkas `.env` lokal Anda *(jangan pernah meng-commit berkas `.env` ke Git)*:
  ```env
  DB_CONNECTION=mysql
  DB_HOST=127.0.0.1
  DB_PORT=3306
  DB_DATABASE=laundrykita_db
  DB_USERNAME=nama_user_db_anda
  DB_PASSWORD=password_db_lokal_anda
  ```
  *(Opsional)* Anda dapat mengisi variabel lingkungan `OWNER_INITIAL_NAME`, `OWNER_INITIAL_EMAIL`, dan `OWNER_INITIAL_PASSWORD` di `.env` lokal sebelum menjalankan `php artisan migrate --seed`, atau membiarkannya kosong untuk mengaktifkan akun Owner melalui endpoint satu-kali `POST /api/v1/auth/setup-owner`.

### 3. Mengaktifkan Git Hooks Keamanan Lokal
Dari folder akar workspace, jalankan satu kali:
```bash
git config core.hooksPath .githooks
```

---

## Login & Aktivasi Akun Owner

Demi keamanan produksi, **LaundryKita tidak menyertakan password bawaan (default password) apa pun di dalam kode sumber maupun database awal**.

1. **Aktivasi Satu-Kali (*First-Run Owner Vault*)**:
   - Saat aplikasi dibuka pertama kali (ketika brankas kredensial Owner belum diinisialisasi), layar akan otomatis menampilkan formulir **Aktivasi Akun Owner (Satu-Kali)**.
   - Tetapkan nama pemilik, email Owner, dan buat **Password Kuat** milik Anda sendiri dengan ketentuan wajib:
     - Minimal **8 karakter**,
     - Mengandung kombinasi **huruf besar** (`A-Z`), **huruf kecil** (`a-z`), dan **angka** (`0-9`).
   - Begitu aktivasi selesai, mode aktivasi **dikunci secara permanen** dan tidak dapat dipanggil ulang untuk mendaftarkan akun kedua.
2. **Login Harian Owner**:
   - Pada kunjungan berikutnya, layar hanya menampilkan **Login Khusus Owner**.
   - Pengguna yang belum login secara otomatis dialihkan ke `/login` dan tidak dapat mengakses rute dashboard mana pun melalui URL langsung.
3. **Aktivasi Owner pada Server API Laravel**:
   - Cek status aktivasi melalui `GET /api/v1/auth/owner-status`.
   - Jika `owner_initialized: false`, lakukan inisialisasi satu kali melalui `POST /api/v1/auth/setup-owner` (menggunakan `lockForUpdate()` transaksional sehingga permintaan kedua akan selalu ditolak dengan `403 Forbidden`).

---

## Sistem Keamanan Berlapis

- **Kebijakan Akun Tunggal (`OWNER ONLY`)**: Seluruh rute publik registrasi dan endpoint pembuatan pengguna telah dihapus; middleware `EnsureOwnerOnly` memverifikasi `is_active === true` dan `role === 'owner'` pada setiap permintaan API.
- **Password Hashing Kriptografis**:
  - *Frontend Offline*: Salted Iterated SHA-256 (`12.000` iterasi + *random 16-byte cryptographic salt* + perbandingan *constant-time*).
  - *Backend API*: Bcrypt (`BCRYPT_ROUNDS=12`) melalui Laravel `Hash::make`.
- **Pembatasan Percobaan Login (*Brute-Force Protection*)**: Maksimal **5 percobaan gagal** berturut-turut; percobaan berikutnya dikunci otomatis selama **5 menit** baik di aplikasi lokal maupun di endpoint API (`429 Too Many Requests`).
- **Manajemen Sesi & Auto-Timeout**: Sesi Owner memiliki batas waktu aktif yang dapat dikonfigurasi (`session_timeout_minutes`, bawaan 120 menit) dan token Sanctum memiliki masa kedaluwarsa (`1440` menit).
- **Proteksi CSRF & Validasi Input**: Konfigurasi `$middleware->statefulApi()` aktif pada Laravel 12 disertai validasi ketat `FormRequest` di seluruh endpoint tulis.
- **Invalidasi Penuh saat Logout & Ganti Password**: Menekan **Logout** menghapus sesi lokal, mencabut token Sanctum aktif, dan menginvalidasi sesi HTTP beserta regenerasi token CSRF. Mengganti password Owner secara otomatis mencabut seluruh token perangkat lama.
- **Audit Keamanan Permanen**: Seluruh aktivitas login berhasil, login gagal, penguncian brute-force, perubahan konfigurasi, backup/restore, dan logout terekam di `security_audit_logs`.
- **Zero Hardcoded Secrets**: Tidak ada password, token, API key, ataupun berkas `.env` yang disimpan di dalam source code atau repositori Git.

---

## Cara Menjalankan Aplikasi

### 1. Pratinjau Cepat Tampilan Web (`http://127.0.0.1:5050`)
Klik dua kali berkas **`BUKA_WEB_CEPAT.bat`** (atau **`JALANKAN_WEB_LIVE.bat`** untuk mode *hot-reload*), atau jalankan melalui terminal:
```bash
cd laundryflow_mobile
flutter build web --release
```
Pada bilah atas browser tersedia pengalih tampilan **`[Tampilan HP APK]`** dan **`[Layar Penuh Web]`** untuk memeriksa hasil revisi secara instan sebelum meng-install APK.

### 2. Menjalankan di Emulator / Perangkat Android & Build APK
Klik dua kali **`JALANKAN_APLIKASI.bat`** atau **`UPDATE_APK_MOBILE.bat`**, atau jalankan:
```bash
cd laundryflow_mobile
flutter run
# Untuk membuat berkas APK Release siap pasang:
flutter build apk --release
```

### 3. Menjalankan Server Backend Laravel
```bash
cd laundryflow_backend
php artisan serve --host=127.0.0.1 --port=8000
```

### 4. Menjalankan Seluruh Pengujian Otomatis
```bash
# Pengujian Analisis Statis & Unit/Widget/E2E Flutter
cd laundryflow_mobile
flutter analyze
flutter test

# Pemeriksaan Gaya Kode & Pengujian Fitur Keamanan API Laravel
cd ../laundryflow_backend
php ./vendor/bin/pint --test
php artisan test
```

---

## Cara Sinkronisasi Otomatis ke GitHub

Project ini terhubung secara permanen ke repositori GitHub:
- **Repositori**: `Ainuyqn/laundrykita`
- **URL GitHub**: https://github.com/Ainuyqn/laundrykita
- **Branch Utama**: `main`

### Mekanisme Otomatisasi Berlapis
1. **Otomatis saat Mengubah Kode di Antigravity (`AGENTS.md` + `.agents/hooks.json`)**:
   - Setiap perubahan fitur, tampilan dashboard, menu, database, backend, frontend, sistem login, maupun konfigurasi yang dikerjakan melalui Antigravity akan memicu prosedur sinkronisasi aman sebelum tugas selesai.
   - Hook `.agents/scripts/on_stop_sync_guard.ps1` secara otomatis mengingatkan agen apabila masih terdapat perubahan yang belum tervalidasi dan tersinkron ke `origin/main`.
2. **Pipeline Sinkronisasi Aman (`scripts/safe_github_sync.ps1` & `SYNC_GITHUB.bat`)**:
   Dapat dijalankan kapan saja melalui terminal maupun klik dua kali `SYNC_GITHUB.bat`:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\safe_github_sync.ps1 -CommitMessage "feat: deskripsi perubahan"
   ```
   Urutan pemeriksaan otomatis yang dijalankan skrip:
   1. Memastikan `remote origin` tetap `https://github.com/Ainuyqn/laundrykita.git` dan branch aktif adalah `main`.
   2. Memeriksa status autentikasi GitHub CLI (`gh auth status`) dan memastikan tidak ada konflik Git.
   3. Memindai seluruh berkas yang berubah dan **menghentikan push** apabila mendeteksi berkas `.env`, kredensial/rahasia (token GitHub, private key, AWS key), binari terlarang (`.sqlite`, `.db`, `.apk`, `.zip`), atau operasi penghapusan skema database berisiko.
   4. Menjalankan `flutter analyze` + `flutter test` serta `pint --test` + `php artisan test` — **membatalkan commit/push jika ada satu pun pengujian yang gagal**.
   5. Melakukan `git add -A`, membuat commit, mendorong ke `origin main` (**tanpa pernah menggunakan `--force`**), dan memverifikasi bahwa SHA commit lokal (`HEAD`) telah identik dengan SHA `origin/main` di GitHub.
3. **Proteksi Git Hooks Lokal (`.githooks/pre-commit` & `.githooks/pre-push`)**:
   - Menolak commit maupun push secara langsung dari terminal apabila terdeteksi berkas sensitif, penghapusan branch `main`, atau upaya *force push* / perubahan URL repositori.

---

## Sistem Kolaborasi Tim & Alur Pull Request

Kolaborasi pengembangan **LaundryKita** berlangsung di satu repository utama (`https://github.com/Ainuyqn/laundrykita`):
- **Owner & Reviewer**: `@Ainuyqn` (ditetapkan otomatis melalui `.github/CODEOWNERS`).
- **Collaborator (`Write`)**: `@stnanisah-dot`.
- **Struktur Branch**:
  - `main` — Versi utama yang terproteksi (*Branch Protection* aktif).
  - `feat/<nama-fitur>` — Pengembangan fitur baru.
  - `fix/<nama-perbaikan>` — Perbaikan bug.
  - `test/<nama-pengujian>` — Pengujian aplikasi.
- **Alur Pull Request & Approval**:
  1. Selalu jalankan `git checkout main && git pull origin main` sebelum membuat branch pekerjaan baru.
  2. Kerjakan perubahan pada branch `feat/*`, `fix/*`, atau `test/*`, lalu commit dan push branch tersebut ke `origin`.
  3. Buat **Pull Request** (`base: main` ← `compare: branch-pekerjaan`) menggunakan template otomatis `.github/pull_request_template.md`.
  4. GitHub Actions (`.github/workflows/ci-laundrykita.yml`) otomatis memverifikasi struktur branch, keamanan, `flutter analyze` + `flutter test`, serta `pint` + `php artisan test` pada tab **Checks**.
  5. Reviewer (`@Ainuyqn`) memeriksa tab **Commits**, **Checks**, dan **Files changed**, lalu memberikan **Approval** sebelum menekan **Merge pull request**.
  6. Panduan langkah demi langkah selengkapnya tersedia di [`CONTRIBUTING.md`](CONTRIBUTING.md).
