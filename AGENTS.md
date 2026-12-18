# Aturan Permanen Workspace LaundryKita (OWNER ONLY + Automatic GitHub Sync)

Aturan ini wajib dipatuhi oleh Antigravity pada setiap sesi dan perubahan di dalam workspace ini:

## 1. Arsitektur Keamanan OWNER ONLY
- Aplikasi **LaundryKita** adalah aplikasi khusus satu pemilik utama (**OWNER ONLY**).
- **Dilarang** menambahkan fitur registrasi publik, pembuatan pengguna kedua/staf multi-role, atau membuka endpoint API tanpa autentikasi `auth:sanctum` + `owner.only`.
- **Dilarang** menyimpan password default, API Key, token, maupun kredensial rahasia di dalam source code atau `README.md`.
- Seluruh halaman dashboard, modul operasional laundry, dan pusat kendali sistem wajib berada di balik gerbang autentikasi Owner (`LoginScreen` di Frontend & `EnsureOwnerOnly` di Backend).

## 2. Sinkronisasi Otomatis ke GitHub Resmi (`Ainuyqn/laundrykita`)
Setiap kali pengguna meminta perubahan pada tampilan dashboard, menu, fitur aplikasi, database, backend, frontend, API, sistem login, atau konfigurasi:
1. **Jangan pernah** membuat repository baru, mengganti nama repository, mengubah URL remote `origin` (`https://github.com/Ainuyqn/laundrykita.git`), menghapus riwayat commit, atau melakukan `git push --force`.
2. Jika perubahan menyentuh kode tampilan Flutter Web (`laundryflow_mobile/lib/` atau `web/`), perbarui hasil build pratinjau Web (`flutter build web --release`) agar tampilan di `http://127.0.0.1:5050` selalu mutakhir.
3. Untuk kolaborasi pengembangan fitur/perbaikan/pengujian tim (`@Ainuyqn` sebagai Owner/Reviewer & `@stnanisah-dot` sebagai Collaborator), gunakan konvensi branch `feat/*`, `fix/*`, atau `test/*` dan ajukan melalui **Pull Request** ke `main` untuk direview & diberi **Approval** oleh `@Ainuyqn` (lihat `CONTRIBUTING.md`).
4. Sebelum mengakhiri tugas perubahan kode, **wajib jalankan pipeline sinkronisasi aman**:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\safe_github_sync.ps1 -CommitMessage "<deskripsi jelas perubahan>"
   ```
5. Pipeline `safe_github_sync.ps1` otomatis memeriksa keamanan (`.env`, secret, binary, konflik), menjalankan analisis & pengujian (`flutter analyze`, `flutter test`, `pint`, `php artisan test`), melakukan commit, push ke branch aktif (`feat/*`, `fix/*`, `test/*`, atau `main`), dan memverifikasi SHA di GitHub remote.
6. **Kondisi Berhenti Aman**: Apabila terdapat error kritis, kegagalan test, file `.env`/secret terdeteksi, perubahan database destruktif, konflik Git, atau autentikasi GitHub terputus — **hentikan proses push** dan minta persetujuan/tindakan pengguna terlebih dahulu.
