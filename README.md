# ZS-X Personal MT5 EA System (`XAUUSDT` / `XAUUSDc` • Akun Cent 40K USC)

Sistem trading pribadi bergaya **ZS-X** yang terdiri dari:
1. **Master EA MQL5 Modular** (`mt5-ea/ZSX/`) dengan **4 modul fokus**:
   - **Modul 01 — `ZS-X EMA SCALPER`**: Entry `BUY` di atas 1 EMA & `SELL` di bawah 1 EMA, TP `2 pips` normal, **TP `10 pips` di Layer ke-3** saat `>= 3` layer terbuka, **Target Profit Total `+10.000`** & **Cut Loss Total `-1.000`** langsung close semua, serta **Cut Loss Per Sisi `-100`** (sisi lawan tetap jalan).
   - **Modul 02 — `ZS-X GRID LIMIT SCALPER`**: Dual-Side Pending Limit Grid (`BUY LIMIT` & `SELL LIMIT`) + **Auto-Trim** + **Hard SL jauh per tiket (`25 USD`)** + **Cut Loss Per Sisi (`-500 USC`)** (tutup sisi minus saja) + **Basket TP Per Sisi (`+10 USC`)**.
   - **Modul 03 — `ZS-X PSAR TREND PRO`**: Entry **BUY/SELL searah Parabolic SAR** dengan semua opsi ON/OFF di `TUNE`: **Fresh Flip vs Re-Entry**, **Multi-Timeframe HTF PSAR** (anti-sideways), **Filter EMA 21** (bebas ganti), **Filter Volume**, **SL & Trailing otomatis mengikuti titik PSAR**, **Auto Breakeven**, dan **Auto-Close saat PSAR berbalik**.
   - **Modul 04 — `ZS-X GILINGAN RECOVERY`**: Entry **RSI Periode 3 (`>= 51` BUY, `<= 49` SELL)** tanpa TP/SL awal, **menggiling layer tiap `0.55 USD` (55 poin Gold)**, **Cut Loss otomatis langsung open posisi baru memakai lot sama** + catat hutang recovery, lalu **setelah recovery lunas baru muncul TP & SL+ Trailing** untuk mengunci profit bersih.
2. **Backend API & Web Dashboard Dark-Mode** (`web-dashboard/`):
   - **Tanpa dependency eksternal** (*zero `npm install`*, cukup Node.js >= 18) sehingga sangat mudah dijalankan di VPS Windows maupun VPS Linux.
   - Fitur kontrol lengkap: **Live Telemetry**, **TUNE Parameter Live**, **Graceful Switch**, **System Core (`ONLINE`, `Mode Aman`, `Kunci Penuh`)**, **Close All Darurat**, **Jadwal ON/OFF (WIB/WITA)**, **Target Profit Harian (Auto Close Semua Layer & Pending)**, dan **Equity Guard (Max DD %)**.

---

## Struktur Folder

```text
zsx-ea-system/
├── mt5-ea/
│   └── ZSX/
│       ├── ZSX_MasterEA.mq5           # File utama EA (compile di MetaEditor MT5)
│       └── modules/
│           ├── ZSX_Types.mqh
│           ├── ZSX_Json.mqh
│           ├── ZSX_TradeUtils.mqh
│           ├── ZSX_ApiSync.mqh
│           ├── ZSX_ModEmaScalper.mqh
│           ├── ZSX_ModGridLimit.mqh
│           ├── ZSX_ModPsarTrend.mqh
│           ├── ZSX_ModGilinganRecovery.mqh
│           └── ZSX_Hud.mqh
└── web-dashboard/
    ├── package.json
    ├── .env.example
    ├── server.js                      # Backend API + Static Web Server
    ├── store.js                       # Penyimpanan state.json atomik
    ├── simulator.js                   # Simulator MT5 untuk demo dashboard
    └── public/
        ├── index.html
        ├── styles.css
        └── app.js
```

---

## 1. Cara Menjalankan Web Dashboard 24/7

### Opsi A — Di VPS Windows (Bersama MT5)
1. Pastikan **Node.js (v22 LTS)** sudah terinstal.
2. Masuk ke folder `web-dashboard/`, salin `.env.example` menjadi `.env`, lalu ubah `ADMIN_PASSWORD` dan `EA_API_KEY`:
   ```env
   PORT=3080
   HOST=0.0.0.0
   ADMIN_PASSWORD=ganti-password-rahasia-kamu
   EA_API_KEY=ganti-api-key-rahasia-kamu
   ```
3. Klik dua kali `web-dashboard\scripts\start-windows.bat` (otomatis restart jika berhenti). Untuk auto-start saat VPS reboot, buat shortcut ke folder `shell:startup`.
4. Untuk buka dari HP via HTTPS gratis:
   ```cmd
   cloudflared tunnel --url http://127.0.0.1:3080
   ```

### Opsi B — Di VPS Linux (Ubuntu / Debian)
1. Clone repository lalu jalankan installer `systemd` 24/7:
   ```bash
   cd web-dashboard
   bash scripts/setup-linux-vps.sh
   ```
2. Edit `web-dashboard/.env` (ganti `ADMIN_PASSWORD` & `EA_API_KEY`), lalu restart:
   ```bash
   sudo systemctl restart zsx-dashboard
   ```
3. Buka akses HTTPS dari HP dengan **Cloudflare Tunnel** atau **Caddy/Nginx** (diarahkan ke port `3080`).

### Opsi C — Deploy Otomatis dari GitHub ke Railway / Render
* File `render.yaml` dan `web-dashboard/Dockerfile` sudah tersedia.
* Cukup sambungkan repository GitHub ini ke **Railway** atau **Render**, atur environment variable `ADMIN_PASSWORD` & `EA_API_KEY`, lalu gunakan URL HTTPS-nya di browser HP dan di `InpServerUrl` MT5.

### Pasang di Layar Utama HP (PWA)
Setelah membuka link HTTPS dashboard di browser HP:
* **Android (Chrome):** Menu `⋮` -> **Tambahkan ke layar utama / Install App**.
* **iPhone (Safari):** Tombol **Share** -> **Tambah ke Layar Utama**.
Dashboard akan muncul dengan ikon emas **ZS-X** dan terbuka full-screen seperti aplikasi native.

### Uji Coba Dashboard Sebelum Pasang MT5 Asli
Buka terminal kedua di folder `web-dashboard/` lalu jalankan simulator:
```bash
node simulator.js
```
Simulator akan mengirim data simulasi akun `40.000 USC` pada `XAUUSDT` setiap 2,5 detik. Kamu bisa langsung mencoba **TUNE**, **Graceful Switch**, **Mode Aman**, **Kunci Penuh**, dan **Close All**.

---

## 2. Cara Pasang & Compile EA di MetaTrader 5

1. Di MT5, klik **File -> Open Data Folder**.
2. Masuk ke folder `MQL5/Experts/`.
3. Copy **seluruh folder `mt5-ea/ZSX/`** ke dalam `MQL5/Experts/` sehingga strukturnya menjadi:
   ```text
   MQL5/Experts/ZSX/ZSX_MasterEA.mq5
   MQL5/Experts/ZSX/modules/*.mqh
   ```
4. Buka **MetaEditor** (tekan `F4` di MT5), buka `Experts/ZSX/ZSX_MasterEA.mq5`, lalu klik **Compile (`F7`)**. Pastikan `0 errors`.
5. **Wajib izinkan `WebRequest` di MT5:**
   - Buka **Tools -> Options -> Expert Advisors**.
   - Centang **Allow Algorithmic Trading**.
   - Centang **Allow WebRequest for listed URL**, lalu tambahkan:
     - `http://127.0.0.1:3080` (jika dashboard di VPS yang sama), atau
     - URL HTTPS server dashboard-mu (jika di VPS/cloud terpisah).
6. Buka chart **`XAUUSDT`** (atau `XAUUSDc` sesuai nama simbol brokermu) di timeframe `M1` atau `M5`, lalu drag `ZSX_MasterEA` ke chart:
   - Samakan **`InpServerUrl`** dan **`InpApiKey`** dengan file `.env`.
   - Aktifkan tombol **Algo Trading** di toolbar atas MT5.

---

## 3. Catatan Pengujian & Keamanan Modal 40K Cent

- **Backtest di Strategy Tester MT5:** EA otomatis mendeteksi mode Strategy Tester (`MQL_TESTER`) dan menonaktifkan `WebRequest` sehingga kamu bisa langsung menguji performa **Modul 01 (`MOD_EMA_SCALPER`)**, **Modul 02 (`MOD_GRID_LIMIT`)**, **Modul 03 (`MOD_PSAR_TREND`)**, maupun **Modul 04 (`MOD_GILINGAN_RECOVERY`)** dengan input lokal sebelum dipakai live.
- **Cek Spesifikasi Kontrak Broker:** Sebelum memakai lot default `0.03`, uji dulu di **Demo / lot `0.01`** untuk memastikan nilai 1 USD pergerakan emas di brokermu sama dengan skala cent (`0.01 lot = 1 USC / 1 USD`).
- **Disiplin Jadwal & Equity Guard:** Target `1.000 USC/hari` (2,5% dari `40.000 USC`) tergolong agresif—pertahankan **Equity Guard (25%)** tetap aktif dan gunakan **Jadwal ON/OFF** atau **Mode Aman** menjelang news berdampak tinggi (CPI, NFP, FOMC).
