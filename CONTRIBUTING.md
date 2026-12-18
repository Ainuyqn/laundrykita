# Panduan Kolaborasi GitHub — LaundryKita

Dokumen ini mengatur standar kerja kolaborasi pada repository utama **LaundryKita** (https://github.com/Ainuyqn/laundrykita) agar pengembangan fitur berjalan terstruktur, aman, bebas konflik, dan melalui mekanisme **Pull Request + Code Review**.

---

## 1. Peran Tim Kolaborasi

| Peran | Akun GitHub | Tanggung Jawab Utama |
| :--- | :--- | :--- |
| **Repository Owner & Reviewer** | `@Ainuyqn` | Pemilik repository utama, penjaga branch `main`, memeriksa tab *Commits*, *Checks*, dan *Files changed*, memberikan **Approval**, serta mengatur penggabungan (*Merge*) ke `main`. |
| **Collaborator (`Write`)** | `@stnanisah-dot` | Mengembangkan fitur, perbaikan bug, dan pengujian pada branch terpisah, mengirim **Pull Request** ke `main`, serta menyinkronkan perubahan melalui GitHub. |

> **Aturan Utama:** Seluruh anggota tim bekerja pada **satu repository utama** (`https://github.com/Ainuyqn/laundrykita`). Dilarang membuat repository baru atau menduplikasi project.

---

## 2. Struktur & Aturan Branch

Jangan mengerjakan fitur atau perubahan langsung di branch `main`. Gunakan konvensi penamaan branch berikut:

- `main` — Versi utama aplikasi LaundryKita yang stabil dan terproteksi.
- `feat/<nama-fitur>` — Pengembangan fitur baru (contoh: `feat/validasi-form-pelanggan`).
- `fix/<nama-perbaikan>` — Perbaikan bug aplikasi (contoh: `fix/perhitungan-diskon-order`).
- `test/<nama-pengujian>` — Penambahan/pembaruan pengujian otomatis (contoh: `test/widget-test-layanan-sprint2`).

---

## 3. Alur Kerja Harian (Langkah demi Langkah)

### Langkah 1 — Sinkronisasi Sebelum Mulai Bekerja
Selalu ambil pembaruan terbaru dari `origin/main` sebelum membuat branch baru agar tidak menimpa pekerjaan anggota lain:
```bash
git checkout main
git pull origin main
```

### Langkah 2 — Buat Branch Sesuai Tugas
```bash
# Contoh untuk fitur baru:
git checkout -b feat/validasi-pelanggan-dan-layanan

# Contoh untuk perbaikan bug:
# git checkout -b fix/validasi-nomor-telepon

# Contoh untuk pengujian:
# git checkout -b test/widget-test-sprint-2
```

### Langkah 3 — Kerjakan Fitur & Jalankan Pengujian Lokal
Pastikan seluruh pengujian lulus sebelum commit:
```bash
# Untuk perubahan aplikasi Flutter (Mobile & Web):
cd laundryflow_mobile
flutter analyze
flutter test

# Untuk perubahan server API Laravel:
cd ../laundryflow_backend
php ./vendor/bin/pint --test
php artisan test
```

### Langkah 4 — Simpan Pekerjaan dengan Git Commit & Push Branch
```bash
git status
git add <daftar-file-yang-diubah>
git commit -m "feat: tambah validasi form pelanggan, layanan, dan widget test"
git push -u origin feat/validasi-pelanggan-dan-layanan
```

### Langkah 5 — Buat Pull Request di GitHub
1. Buka https://github.com/Ainuyqn/laundrykita/pulls lalu klik **New pull request**.
2. Pilih:
   - **base**: `main`
   - **compare**: branch hasil pekerjaan Anda (misal `feat/validasi-pelanggan-dan-layanan`).
3. Isi **Judul PR** yang jelas, contoh:
   `Validasi Form Pelanggan, Layanan, dan Widget Test Sprint 2`
4. Lengkapi template **Deskripsi PR** (penjelasan perubahan, daftar file yang diubah, dan hasil pengujian).
5. Pastikan GitHub menampilkan status **"Able to merge. These branches can be automatically merged"** (tidak ada merge conflict), lalu klik **Create pull request**.
6. Sistem `.github/CODEOWNERS` otomatis menetapkan **`@Ainuyqn`** sebagai **Reviewer** dan menjalankan pemeriksaan otomatis pada tab **Checks**.

### Langkah 6 — Review, Approval, dan Merge oleh Reviewer (`@Ainuyqn`)
1. Buka Pull Request yang berstatus **Open** di https://github.com/Ainuyqn/laundrykita/pulls.
2. Periksa tab **Commits**, pastikan seluruh pemeriksaan otomatis di tab **Checks** lulus (centang hijau), dan tinjau perubahan baris kode di tab **Files changed**.
3. Klik tombol **Review changes** → pilih **Approve** → tulis catatan review → klik **Submit review**.
4. Setelah status berubah menjadi **Approved** dan tidak ada konflik branch, klik tombol hijau **Merge pull request** → **Confirm merge**.

---

## 4. Aturan Keamanan Wajib
- **Dilarang** menghapus branch `main` atau melakukan `git push --force` ke `main`.
- **Dilarang** melakukan merge ke `main` tanpa melalui Pull Request dan **Approval** resmi dari `@Ainuyqn`.
- **Dilarang** meng-upload file `.env`, password, token, API key, database lokal (`.sqlite`/`.db`), maupun binary `.apk`/`.zip`.
