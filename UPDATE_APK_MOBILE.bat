@echo off
title LaundryKita - Build Ulang APK Android Release
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$env:JAVA_HOME = 'C:\Program Files\Android\Android Studio\jbr'; " ^
  "$env:ANDROID_HOME = 'C:\Users\deind\AppData\Local\Android\Sdk'; " ^
  "$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME; " ^
  "$env:Path = 'C:\src\flutter\bin;' + $env:JAVA_HOME + '\bin;' + $env:Path; " ^
  "Set-Location '%~dp0laundryflow_mobile'; " ^
  "Write-Host 'Mem-build ulang APK Android dari kode terbaru...' -ForegroundColor Cyan; " ^
  "flutter build apk --release; " ^
  "if ($LASTEXITCODE -eq 0) { " ^
  "  New-Item -ItemType Directory -Force -Path '%~dp0release' | Out-Null; " ^
  "  Copy-Item -Force 'build\app\outputs\flutter-apk\app-release.apk' '%~dp0release\LaundryKita-v1.0.0-release.apk'; " ^
  "  Write-Host 'BERHASIL! File APK terbaru siap di folder release\LaundryKita-v1.0.0-release.apk' -ForegroundColor Green " ^
  "}"
echo.
pause
