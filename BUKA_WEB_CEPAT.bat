@echo off
title LaundryKita - Server Tampilan Web Instan (http://127.0.0.1:5050)
echo =================================================================
echo   MEMBUKA TAMPILAN WEB LAUNDRYKITA DI http://127.0.0.1:5050
echo   (Gunakan tombol [Tampilan HP APK] / [Layar Penuh Web] di atas)
echo   Jangan tutup jendela hitam ini selama Anda memakai versi Web.
echo =================================================================
start "" "http://127.0.0.1:5050"
php -S 127.0.0.1:5050 -t "%~dp0laundryflow_mobile\build\web" "%~dp0scripts\web_router.php"
pause
