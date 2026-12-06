# Skrip Diagnostik & Konfigurasi Environment Windows 11 untuk LaundryKita
param(
    [switch]$InstallFlutter,
    [string]$FlutterInstallDir = "C:\src\flutter",
    [switch]$ConfigureUserEnv
)

$ErrorActionPreference = "Stop"

Write-Host "=====================================================" -ForegroundColor Cyan
Write-Host "   LAUNDRYKITA - WINDOWS 11 ENVIRONMENT DIAGNOSTIC   " -ForegroundColor Cyan
Write-Host "=====================================================" -ForegroundColor Cyan

# 1. Deteksi Path Kandidat
$androidSdkPath = "$env:LOCALAPPDATA\Android\Sdk"
$jbrPath        = "C:\Program Files\Android\Android Studio\jbr"
$xamppPhp       = "C:\xampp\php\php.exe"
$composerBat    = "C:\ProgramData\ComposerSetup\bin\composer.bat"
$mysql8Exe      = "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe"
$xamppMysqlExe  = "C:\xampp\mysql\bin\mysql.exe"

$flutterCandidates = @(
    (Get-Command flutter -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
    "$FlutterInstallDir\bin\flutter.bat",
    "C:\flutter\bin\flutter.bat",
    "$env:USERPROFILE\flutter\bin\flutter.bat",
    "$env:LOCALAPPDATA\flutter\bin\flutter.bat"
) | Where-Object { $_ -and (Test-Path $_) }

function Show-Status($Label, $Ready, $Detail) {
    if ($Ready) {
        Write-Host ("[OK]      {0,-22} : {1}" -f $Label, $Detail) -ForegroundColor Green
    } else {
        Write-Host ("[MISSING] {0,-22} : {1}" -f $Label, $Detail) -ForegroundColor Yellow
    }
}

$flutterBin = $flutterCandidates | Select-Object -First 1
Show-Status "Flutter & Dart SDK" ([bool]$flutterBin) ($(if ($flutterBin) { $flutterBin } else { "Belum terinstal (Dibutuhkan untuk Fase 2)" }))
Show-Status "Android SDK" (Test-Path $androidSdkPath) ($(if (Test-Path $androidSdkPath) { $androidSdkPath } else { "Tidak ditemukan" }))
Show-Status "Android cmdline-tools" (Test-Path "$androidSdkPath\cmdline-tools") ($(if (Test-Path "$androidSdkPath\cmdline-tools") { "Tersedia" } else { "Disarankan diinstal via Android Studio > SDK Manager > SDK Tools" }))
Show-Status "Java JDK (JBR 21)" (Test-Path "$jbrPath\bin\java.exe") ($(if (Test-Path "$jbrPath\bin\java.exe") { "$jbrPath (OpenJDK 21)" } else { "Tidak ditemukan" }))
Show-Status "PHP CLI" (Test-Path $xamppPhp) ($(if (Test-Path $xamppPhp) { "$xamppPhp (PHP 8.2.12)" } else { "Tidak ditemukan" }))
Show-Status "Composer" (Test-Path $composerBat) ($(if (Test-Path $composerBat) { $composerBat } else { "Tidak ditemukan" }))
Show-Status "MySQL Server 8.0" (Test-Path $mysql8Exe) ($(if (Test-Path $mysql8Exe) { $mysql8Exe } else { "Tidak ditemukan" }))
Show-Status "XAMPP MariaDB" (Test-Path $xamppMysqlExe) ($(if (Test-Path $xamppMysqlExe) { $xamppMysqlExe } else { "Tidak ditemukan" }))

# 2. Instalasi Otomatis Flutter Stable via Git (Opsional jika diminta)
if ($InstallFlutter) {
    if ($flutterBin) {
        Write-Host "`n[INFO] Flutter sudah tersedia di: $flutterBin" -ForegroundColor Cyan
    } else {
        $parentDir = Split-Path $FlutterInstallDir -Parent
        if (-not (Test-Path $parentDir)) {
            New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        Write-Host "`n[ACTION] Mengunduh Flutter SDK (branch stable) ke $FlutterInstallDir ..." -ForegroundColor Cyan
        git clone https://github.com/flutter/flutter.git -b stable --depth 1 $FlutterInstallDir
        $flutterBin = "$FlutterInstallDir\bin\flutter.bat"
        Write-Host "[OK] Flutter berhasil diunduh ke $FlutterInstallDir" -ForegroundColor Green
    }
}

# 3. Konfigurasi User Environment Variables (Opsional jika diminta)
if ($ConfigureUserEnv) {
    Write-Host "`n[ACTION] Mengatur Environment Variables tingkat User..." -ForegroundColor Cyan
    if (Test-Path $androidSdkPath) {
        [Environment]::SetEnvironmentVariable("ANDROID_HOME", $androidSdkPath, "User")
        [Environment]::SetEnvironmentVariable("ANDROID_SDK_ROOT", $androidSdkPath, "User")
        Write-Host "  Set ANDROID_HOME = $androidSdkPath" -ForegroundColor Green
    }
    if (Test-Path "$jbrPath\bin\java.exe") {
        [Environment]::SetEnvironmentVariable("JAVA_HOME", $jbrPath, "User")
        Write-Host "  Set JAVA_HOME    = $jbrPath" -ForegroundColor Green
    }

    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    $entriesToAdd = @()
    if ($flutterBin) { $entriesToAdd += (Split-Path $flutterBin -Parent) }
    if (Test-Path "$androidSdkPath\platform-tools") { $entriesToAdd += "$androidSdkPath\platform-tools" }
    if (Test-Path "$jbrPath\bin") { $entriesToAdd += "$jbrPath\bin" }
    if (Test-Path "C:\Program Files\MySQL\MySQL Server 8.0\bin") { $entriesToAdd += "C:\Program Files\MySQL\MySQL Server 8.0\bin" }

    foreach ($entry in $entriesToAdd) {
        if ($userPath -notlike "*$entry*") {
            $userPath = "$userPath;$entry"
            Write-Host "  Added to User PATH: $entry" -ForegroundColor Green
        }
    }
    [Environment]::SetEnvironmentVariable("Path", $userPath.TrimStart(';'), "User")
    Write-Host "[OK] Konfigurasi User Environment selesai." -ForegroundColor Green
}

Write-Host "`nPemeriksaan selesai." -ForegroundColor Cyan
