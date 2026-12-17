# ZS-X Personal MT5 EA System (`XAUUSDT` / `XAUUSDc` • Akun Cent 40K USC)

Sistem trading pribadi bergaya **ZS-X** yang terdiri dari:
1. **Master EA MQL5 Modular** (`mt5-ea/ZSX/`) dengan **9 modul lengkap**:
   - **Modul 01 — `ZS-X GRID STOP SCALPER`**: Pasang `BUY STOP` & `SELL STOP` bersamaan 4 layer bertingkat menurun (`0.04 → 0.03 → 0.02 → 0.01`, jarak `10 pips = 1.00` Gold), `TP +5 pips` setelah melewati layer terakhir, `SL 10 pips` di belakang Layer 1, otomatis hapus semua sisa pending & tutup layer saat kena TP atau SL.
   - **Modul 02 — `ZS-X EMA SCALPER`**: Entry `BUY` di atas 1 EMA & `SELL` di bawah 1 EMA, TP `2 pips` normal, **TP `10 pips` di Layer ke-3** saat `>= 3` layer terbuka, **Target Profit Total `+10.000`** & **Cut Loss Total `-1.000`** langsung close semua, serta **Cut Loss Per Sisi `-100`** (sisi lawan tetap jalan).
   - **Modul 03 — `ZS-X SMART GRID BASKET`**: Grid halus Multiplier **`1.35`** & Step **`13 pips`** (`0.01, 0.01, 0.02, 0.02, 0.03, 0.04`), **Basket Close by Money / Equity (`+5.0 USC`)** tutup serentak tanpa tiket tertinggal, **Auto-Compounding konservatif** (lot awal tetap `0.01–0.02`), dan **Filter Spread Maksimal** anti-rollover/news.
   - **Modul 04 — `ZS-X GRID LIMIT SCALPER`**: Dual-Side Pending Limit Grid (`BUY LIMIT` & `SELL LIMIT`) + **Auto-Trim** + **Hard SL jauh per tiket (`25 USD`)** + **Cut Loss Per Sisi (`-500 USC`)** (tutup sisi minus saja) + **Basket TP Per Sisi (`+10 USC`)**.
   - **Modul 05 — `ZS-X GOLD VWAP SCALP`**: Konversi penuh `Ea_Super_cuan.txt` (M5): **Bias HTF H1 EMA 21/55** + **Session VWAP ±1 SD (`07:00–20:00 GMT`)** + **RSI(14) Cross `>=52 / <=48`** + **EMA 9/21** + opsional **FVG** + **SL `1.2x ATR`** + **Split 2 TP (`50%` di `1.0R`, `50%` di `2.5R`)** + **Trailing `0.5x ATR` & Breakeven** setelah TP1 + **Auto-Lot Risk % Equity (`0.75%`)**.
   - **Modul 06 — `ZS-X RSI MARTI`**: Entry `BUY` saat `RSI <= 30` (Oversold) & `SELL` saat `RSI >= 70` (Overbought) + **Averaging Martingale halus (`x1.4`, step `15 pips`)** + **Basket TP Uang serentak** & **Cut Loss Per Sisi**.
   - **Modul 07 — `ZS-X TEPOS`**: Scalper tipis **lot flat (tanpa martingale)** untuk market sideways: entry pantulan **Bollinger Bands (`20/2.0`)**, TP cepat `8 pips`, Hard SL ketat `12 pips` di broker + **Auto Breakeven (`+5 pips`)**.
   - **Modul 08 — `ZS-X GILINGAN`**: Mesin **Dual-Side Grinder** agresif: buka `BUY` & `SELL` market serentak, panen TP cepat `6 pips` terus-menerus, averaging halus `x1.2` tiap `10 pips` + **Basket TP** & **Cut Loss Per Sisi**.
   - **Modul 09 — `ZS-X BINGUNG`**: Strategi **Hedging & Zone Recovery** untuk market galau bolak-balik: otomatis buka posisi lawan terukur (`x1.5`) saat menembus zona `15 pips` dengan jaminan net lot berbalik unggul, tutup semua kaki serentak begitu net profit tercapai + **Max Recovery Steps & Cut Loss Siklus**.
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
│           ├── ZSX_ModGridScalper.mqh
│           ├── ZSX_ModEmaScalper.mqh
│           ├── ZSX_ModSmartGrid.mqh
│           ├── ZSX_ModGridLimit.mqh
│           ├── ZSX_ModVwapScalp.mqh
│           ├── ZSX_ModRsiMarti.mqh
│           ├── ZSX_ModTepos.mqh
│           ├── ZSX_ModGilingan.mqh
│           ├── ZSX_ModBingung.mqh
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

- **Backtest di Strategy Tester MT5:** EA otomatis mendeteksi mode Strategy Tester (`MQL_TESTER`) dan menonaktifkan `WebRequest` sehingga kamu bisa langsung menguji performa ke-9 modul (`MOD_GRID_SCALPER`, `MOD_EMA_SCALPER`, `MOD_SMART_GRID`, `MOD_GRID_LIMIT`, `MOD_VWAP_SCALP`, `MOD_RSI_MARTI`, `MOD_TEPOS`, `MOD_GILINGAN`, dan `MOD_BINGUNG`) dengan input lokal sebelum dipakai live.
- **Cek Spesifikasi Kontrak Broker:** Sebelum memakai lot default `0.03`, uji dulu di **Demo / lot `0.01`** untuk memastikan nilai 1 USD pergerakan emas di brokermu sama dengan skala cent (`0.01 lot = 1 USC / 1 USD`).
- **Disiplin Jadwal & Equity Guard:** Target `1.000 USC/hari` (2,5% dari `40.000 USC`) tergolong agresif—pertahankan **Equity Guard (25%)** tetap aktif dan gunakan **Jadwal ON/OFF** atau **Mode Aman** menjelang news berdampak tinggi (CPI, NFP, FOMC).
