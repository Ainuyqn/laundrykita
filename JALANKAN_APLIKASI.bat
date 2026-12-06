@echo off
title Menjalankan Aplikasi LaundryKita
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\run_emulator_and_app.ps1"
echo.
pause
