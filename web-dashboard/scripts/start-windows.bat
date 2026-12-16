@echo off
title ZS-X Personal EA Control Server
cd /d "%~dp0.."

if not exist ".env" (
  echo [ZS-X] File .env belum ditemukan. Menyalin dari .env.example...
  copy ".env.example" ".env" >nul
  echo [ZS-X] PENTING: Edit file .env untuk mengganti ADMIN_PASSWORD dan EA_API_KEY!
)

:loop
echo [ZS-X] Menjalankan Web Dashboard Server...
node server.js
echo [ZS-X] Server berhenti! Restart otomatis dalam 5 detik...
timeout /t 5 /nobreak >nul
goto loop
