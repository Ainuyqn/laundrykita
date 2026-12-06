$ErrorActionPreference = 'Stop'

$AndroidSdk = 'C:\Users\deind\AppData\Local\Android\Sdk'
$AdbExe     = Join-Path $AndroidSdk 'platform-tools\adb.exe'
$EmulatorExe = Join-Path $AndroidSdk 'emulator\emulator.exe'
$ApkPath    = Join-Path $PSScriptRoot '..\release\LaundryKita-v1.0.0-release.apk'
$ResolvedApk = (Resolve-Path $ApkPath).Path

$env:ANDROID_HOME = $AndroidSdk
$env:ANDROID_SDK_ROOT = $AndroidSdk
$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:Path = "C:\src\flutter\bin;$AndroidSdk\platform-tools;$AndroidSdk\emulator;$env:Path"

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "   PELUNCUR OTOMATIS LAUNDRYKITA (EMULATOR PIXEL 5)  " -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

& $AdbExe start-server | Out-Null

# 1. Periksa apakah emulator sudah berjalan
$devicesOutput = (& $AdbExe devices) -join "`n"
if ($devicesOutput -notmatch 'emulator-\d+') {
    Write-Host "[1/4] Menyalakan Emulator Android Pixel_5..." -ForegroundColor Yellow
    Start-Process -FilePath $EmulatorExe -ArgumentList @('-avd', 'Pixel_5', '-no-snapshot-save') -WindowStyle Normal
} else {
    Write-Host "[1/4] Emulator Android sudah terdeteksi aktif." -ForegroundColor Green
}

# 2. Tunggu hingga sistem Android selesai booting penuh (mencegah error 'device offline')
Write-Host "[2/4] Menunggu sistem Android selesai booting (30-90 detik pada GPU Intel)..." -ForegroundColor Yellow
& $AdbExe wait-for-device

$maxWaitSeconds = 360
$elapsed = 0
while ($elapsed -lt $maxWaitSeconds) {
    $booted = (& $AdbExe shell getprop sys.boot_completed 2>$null)
    $pmReady = (& $AdbExe shell service check package 2>$null)
    if ($booted -and $booted.Trim() -eq '1' -and $pmReady -match 'found') {
        break
    }
    Start-Sleep -Seconds 4
    $elapsed += 4
    Write-Host "      Masih booting... ($elapsed detik)" -ForegroundColor DarkGray
}

if ($elapsed -ge $maxWaitSeconds) {
    throw "Waktu tunggu booting emulator habis. Silakan coba jalankan ulang skrip ini."
}
Write-Host "      Sistem Android siap!" -ForegroundColor Green

# 3. Pasang APK Release LaundryKita
Write-Host "[3/4] Memasang APK LaundryKita ke Emulator..." -ForegroundColor Yellow
& $AdbExe install -r $ResolvedApk

# 4. Buka aplikasi LaundryKita secara otomatis di layar Emulator
Write-Host "[4/4] Membuka aplikasi LaundryKita di layar Emulator..." -ForegroundColor Yellow
& $AdbExe shell am start -n com.laundryflow.laundryflow/.MainActivity

Write-Host ""
Write-Host "BERHASIL! Silakan lihat jendela Emulator Pixel 5 di layar Anda." -ForegroundColor Green
Write-Host "Akun Login Awal -> Email: owner@laundrykita.local | PIN: 123456" -ForegroundColor Cyan
