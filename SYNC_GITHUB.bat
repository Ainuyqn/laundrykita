@echo off
title LaundryKita - Sinkronisasi Aman ke GitHub (Ainuyqn/laundrykita)
set /p MSG="Masukkan pesan commit (kosongkan untuk pesan otomatis): "
if "%MSG%"=="" set MSG=chore: sync verified application updates
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\safe_github_sync.ps1" -CommitMessage "%MSG%"
echo.
pause
