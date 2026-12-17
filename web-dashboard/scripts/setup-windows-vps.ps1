#Requires -Version 5.1
<#
  ZS-X Personal MT5 EA & Web Dashboard - Auto Setup untuk Windows Server (RDP)
  Tidak perlu winget atau git. Cukup jalankan 1 baris di PowerShell!
#>

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$BaseDir = 'C:\ZSX'
$BinDir  = Join-Path $BaseDir 'bin'
$NodeDir = Join-Path $BinDir 'node'
$NodeExe = Join-Path $NodeDir 'node.exe'
$CfExe   = Join-Path $BinDir 'cloudflared.exe'
$Desktop = [Environment]::GetFolderPath('Desktop')

Write-Host ''
Write-Host '======================================================' -ForegroundColor Cyan
Write-Host '   ZS-X PERSONAL EA + WEB DASHBOARD AUTO INSTALLER    ' -ForegroundColor Cyan
Write-Host '======================================================' -ForegroundColor Cyan
Write-Host ''

New-Item -ItemType Directory -Force -Path $BaseDir, $BinDir | Out-Null

# 1. Install Node.js 22 Portable (tanpa wizard / tanpa winget)
if (-not (Test-Path $NodeExe)) {
    Write-Host '[1/4] Mengunduh Node.js 22 LTS (Portable)...' -ForegroundColor Yellow
    $nodeVer = 'v22.14.0'
    try {
        $index = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' -TimeoutSec 20
        $found = ($index | Where-Object { $_.version -like 'v22.*' } | Select-Object -First 1).version
        if ($found) { $nodeVer = $found }
    } catch {
        Write-Host "      Menggunakan versi default $nodeVer..." -ForegroundColor DarkGray
    }

    $nodeZip = Join-Path $BinDir 'node.zip'
    $nodeUrl = "https://nodejs.org/dist/$nodeVer/node-$nodeVer-win-x64.zip"
    Invoke-WebRequest -Uri $nodeUrl -OutFile $nodeZip -UseBasicParsing

    Write-Host '[1/4] Mengekstrak Node.js...' -ForegroundColor Yellow
    $tmpNode = Join-Path $BinDir 'node_tmp'
    if (Test-Path $tmpNode) { Remove-Item -Recurse -Force $tmpNode }
    Expand-Archive -Path $nodeZip -DestinationPath $tmpNode -Force
    $extractedFolder = Get-ChildItem -Path $tmpNode -Directory | Select-Object -First 1
    if (Test-Path $NodeDir) { Remove-Item -Recurse -Force $NodeDir }
    Move-Item -Path $extractedFolder.FullName -Destination $NodeDir
    Remove-Item -Recurse -Force $tmpNode, $nodeZip
    Write-Host "      OK! Node.js $nodeVer terpasang." -ForegroundColor Green
} else {
    Write-Host '[1/4] Node.js sudah terpasang. Skip.' -ForegroundColor Green
}

# 2. Download Cloudflare Tunnel (cloudflared.exe) untuk akses HTTPS gratis dari HP/iPad
if (-not (Test-Path $CfExe)) {
    Write-Host '[2/4] Mengunduh Cloudflare Tunnel (HTTPS gratis)...' -ForegroundColor Yellow
    $cfUrl = 'https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe'
    Invoke-WebRequest -Uri $cfUrl -OutFile $CfExe -UseBasicParsing
    Write-Host '      OK! cloudflared.exe terpasang.' -ForegroundColor Green
} else {
    Write-Host '[2/4] cloudflared.exe sudah terpasang. Skip.' -ForegroundColor Green
}

# 3. Download kode ZS-X dari GitHub (tanpa perlu install Git)
Write-Host '[3/4] Mengunduh kode ZS-X terbaru dari GitHub...' -ForegroundColor Yellow
$repoZip = Join-Path $BaseDir 'repo.zip'
$repoTmp = Join-Path $BaseDir 'repo_tmp'
$repoUrl = 'https://github.com/taslimnur13-star/zsx-personal-ea/archive/refs/heads/main.zip'
Invoke-WebRequest -Uri $repoUrl -OutFile $repoZip -UseBasicParsing

if (Test-Path $repoTmp) { Remove-Item -Recurse -Force $repoTmp }
Expand-Archive -Path $repoZip -DestinationPath $repoTmp -Force
$repoFolder = Get-ChildItem -Path $repoTmp -Directory | Select-Object -First 1

# Simpan .env dan data/ lama jika sedang update
$envBackup = $null
$existingEnv = Join-Path $BaseDir 'web-dashboard\.env'
if (Test-Path $existingEnv) {
    $envBackup = Get-Content -Path $existingEnv -Raw
}

# Bersihkan file .mq5/.mqh lama agar modul yang sudah dihapus tidak tersisa
# (tanpa menghapus foldernya agar tidak error jika File Explorer sedang membuka C:\ZSX\mt5-ea\ZSX)
$oldEaDir = Join-Path $BaseDir 'mt5-ea'
if (Test-Path $oldEaDir) {
    Get-ChildItem -Path $oldEaDir -Recurse -File -Include '*.mq5','*.mqh' -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

Copy-Item -Path (Join-Path $repoFolder.FullName '*') -Destination $BaseDir -Recurse -Force
Remove-Item -Recurse -Force $repoTmp, $repoZip -ErrorAction SilentlyContinue

if ($envBackup) {
    Set-Content -Path $existingEnv -Value $envBackup -Encoding UTF8
    Write-Host '      OK! Kode diperbarui (.env lama dipertahankan).' -ForegroundColor Green
} else {
    Write-Host '      OK! Kode ZS-X terpasang di C:\ZSX.' -ForegroundColor Green
}

# 4. Buat .env jika belum ada
$envPath = Join-Path $BaseDir 'web-dashboard\.env'
if (-not (Test-Path $envPath)) {
    Write-Host ''
    Write-Host '[4/4] Pengaturan Keamanan Dashboard & MT5' -ForegroundColor Cyan
    $adminPass = Read-Host 'Masukkan ADMIN_PASSWORD untuk login di iPad/HP (Enter = acak otomatis)'
    if ([string]::IsNullOrWhiteSpace($adminPass)) {
        $adminPass = 'ZSX-' + (Get-Random -Minimum 100000 -Maximum 999999)
    }

    $eaKey = Read-Host 'Masukkan EA_API_KEY untuk MT5 (Enter = acak otomatis)'
    if ([string]::IsNullOrWhiteSpace($eaKey)) {
        $eaKey = 'zsx-key-' + ([guid]::NewGuid().ToString('N').Substring(0, 12))
    }

    $sessionSecret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')

    $envContent = @"
PORT=3080
HOST=0.0.0.0
ADMIN_PASSWORD=$adminPass
EA_API_KEY=$eaKey
SESSION_SECRET=$sessionSecret
"@
    Set-Content -Path $envPath -Value $envContent -Encoding ASCII

    Write-Host ''
    Write-Host '======================================================' -ForegroundColor Green
    Write-Host '  CATAT KREDENSIAL INI (Tersimpan di C:\ZSX\web-dashboard\.env)' -ForegroundColor Green
    Write-Host "  ADMIN_PASSWORD : $adminPass" -ForegroundColor White
    Write-Host "  EA_API_KEY     : $eaKey" -ForegroundColor White
    Write-Host '  MT5 Server URL : http://127.0.0.1:3080' -ForegroundColor Cyan
    Write-Host '======================================================' -ForegroundColor Green
} else {
    Write-Host '[4/4] File .env sudah ada di C:\ZSX\web-dashboard\.env' -ForegroundColor Green
}

# Buat launcher praktis di C:\ZSX dan Desktop
$runServerBat = @'
@echo off
title ZS-X Dashboard Server (Port 3080)
cd /d C:\ZSX\web-dashboard
:loop
C:\ZSX\bin\node\node.exe server.js
echo [ZS-X] Server restart dalam 3 detik...
timeout /t 3 /nobreak >nul
goto loop
'@
Set-Content -Path (Join-Path $BaseDir 'run-server.bat') -Value $runServerBat -Encoding ASCII

$runTunnelBat = @'
@echo off
title ZS-X Cloudflare HTTPS Tunnel (Link untuk iPad/HP)
echo ============================================================
echo   Tunggu 5 detik, salin link https://xxxx.trycloudflare.com
echo   yang muncul di bawah ini lalu buka di Safari iPad/HP!
echo ============================================================
echo.
:loop
C:\ZSX\bin\cloudflared.exe tunnel --url http://127.0.0.1:3080
timeout /t 5 /nobreak >nul
goto loop
'@
Set-Content -Path (Join-Path $BaseDir 'run-tunnel.bat') -Value $runTunnelBat -Encoding ASCII

$desktopStart = @'
@echo off
start "ZS-X Dashboard Server" /min cmd /c C:\ZSX\run-server.bat
timeout /t 2 /nobreak >nul
start "ZS-X HTTPS Link (iPad/HP)" cmd /k C:\ZSX\run-tunnel.bat
'@
Set-Content -Path (Join-Path $Desktop '1-JALANKAN-ZSX-DASHBOARD.bat') -Value $desktopStart -Encoding ASCII

$desktopEa = @'
@echo off
explorer C:\ZSX\mt5-ea\ZSX
'@
Set-Content -Path (Join-Path $Desktop '2-BUKA-FOLDER-EA-MT5.bat') -Value $desktopEa -Encoding ASCII

$desktopEnv = @'
@echo off
notepad C:\ZSX\web-dashboard\.env
'@
Set-Content -Path (Join-Path $Desktop '3-LIHAT-PASSWORD-APIKEY.bat') -Value $desktopEnv -Encoding ASCII

$desktopUpdate = @'
@echo off
title Update ZS-X Terbaru dari GitHub
echo Mengunduh versi terbaru ZS-X dari GitHub (.env dan setting tetap aman)...
powershell -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; irm ('https://raw.githubusercontent.com/taslimnur13-star/zsx-personal-ea/main/web-dashboard/scripts/setup-windows-vps.ps1?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) -OutFile C:\install-zsx.ps1; & C:\install-zsx.ps1"
pause
'@
Set-Content -Path (Join-Path $Desktop '4-UPDATE-ZSX-DARI-GITHUB.bat') -Value $desktopUpdate -Encoding ASCII

# Daftarkan auto-start server saat Windows restart
$startupDir = [Environment]::GetFolderPath('Startup')
Copy-Item -Path (Join-Path $BaseDir 'run-server.bat') -Destination (Join-Path $startupDir 'ZSX-Server-AutoStart.bat') -Force

# Hentikan wrapper run-server.bat & node.exe ZS-X lama (jika sedang update) agar versi terbaru langsung aktif
try {
    Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*run-server.bat*' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Get-Process -Name 'node' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -like 'C:\ZSX\*' } |
        Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
} catch {}

Write-Host ''
Write-Host 'SELESAI! Shortcut sudah dibuat di Desktop Windows:' -ForegroundColor Green
Write-Host '  1. 1-JALANKAN-ZSX-DASHBOARD.bat  (Nyalakan server + link HTTPS iPad/HP)' -ForegroundColor White
Write-Host '  2. 2-BUKA-FOLDER-EA-MT5.bat      (Folder file EA untuk di-copy ke MT5)' -ForegroundColor White
Write-Host '  3. 3-LIHAT-PASSWORD-APIKEY.bat   (Cek/ubah password & API Key)' -ForegroundColor White
Write-Host '  4. 4-UPDATE-ZSX-DARI-GITHUB.bat  (Update 1 klik ke versi terbaru)' -ForegroundColor White
Write-Host ''
Write-Host 'Menjalankan ZS-X Dashboard Server (Port 3080)...' -ForegroundColor Cyan

Start-Process -FilePath 'cmd.exe' -ArgumentList '/c C:\ZSX\run-server.bat' -WindowStyle Minimized
Start-Sleep -Seconds 2
Write-Host 'Server ZS-X sudah aktif di Port 3080! (Akses via IP Port Forwarding atau jalankan run-tunnel.bat)' -ForegroundColor Green
