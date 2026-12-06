$ErrorActionPreference = 'Stop'

$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'
$env:ANDROID_HOME = 'C:\Users\deind\AppData\Local\Android\Sdk'
$env:Path = "C:\src\flutter\bin;$env:Path"

$MobileDir = Join-Path $PSScriptRoot '..\laundryflow_mobile'
Set-Location $MobileDir

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "   LAUNDRYKITA WEB PREVIEW (IDENTIK 100% DENGAN APK HP)   " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "Tips saat jendela ini aktif:" -ForegroundColor Yellow
Write-Host " - Tekan huruf 'r' di jendela ini untuk melihat hasil revisi secara instan (Hot Reload)" -ForegroundColor Gray
Write-Host " - Tekan huruf 'R' untuk muat ulang penuh (Hot Restart)" -ForegroundColor Gray
Write-Host " - Di bagian atas browser tersedia tombol [Tampilan HP APK] & [Layar Penuh Web]" -ForegroundColor Gray
Write-Host ""

# Pilih Chrome jika tersedia, atau Edge jika Chrome sedang tidak dipilih
$devices = (flutter devices) -join "`n"
$targetBrowser = if ($devices -match 'chrome') { 'chrome' } else { 'edge' }

Write-Host "Membuka LaundryKita di browser ($targetBrowser) pada http://localhost:5050 ..." -ForegroundColor Green
flutter run -d $targetBrowser --web-port=5050
