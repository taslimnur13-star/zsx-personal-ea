//+------------------------------------------------------------------+
//|                                                 ZSX_MasterEA.mq5 |
//|           ZS-X Personal Multi-Module Master EA for MT5           |
//| 01-05 Core + 06 RSI Marti | 07 Tepos | 08 Gilingan | 09 Bingung  |
//+------------------------------------------------------------------+
#property copyright "ZS-X Personal EA System"
#property version   "3.00"
#property description "Master EA 9-Modul (01 Grid Stop, 02 EMA, 03 Smart Grid, 04 Grid Limit, 05 VWAP Scalp, 06 RSI Marti, 07 Tepos, 08 Gilingan, 09 Bingung) dengan Auto Close All Target Harian."

#include <Trade\Trade.mqh>
#include "modules/ZSX_Types.mqh"
#include "modules/ZSX_Json.mqh"
#include "modules/ZSX_TradeUtils.mqh"
#include "modules/ZSX_ApiSync.mqh"
#include "modules/ZSX_ModGridScalper.mqh"
#include "modules/ZSX_ModEmaScalper.mqh"
#include "modules/ZSX_ModSmartGrid.mqh"
#include "modules/ZSX_ModGridLimit.mqh"
#include "modules/ZSX_ModVwapScalp.mqh"
#include "modules/ZSX_ModRsiMarti.mqh"
#include "modules/ZSX_ModTepos.mqh"
#include "modules/ZSX_ModGilingan.mqh"
#include "modules/ZSX_ModBingung.mqh"
#include "modules/ZSX_Hud.mqh"

//--- 1. Koneksi Web Dashboard
input group "=== 1. WEB DASHBOARD & SYNC ==="
input string InpServerUrl       = "http://127.0.0.1:3080";     // URL Backend Web Dashboard
input string InpApiKey          = "zsx-personal-key-2026";     // API Key (samakan dengan .env)
input int    InpSyncIntervalSec = 3;                           // Interval sinkronisasi (detik)
input int    InpHttpTimeoutMs   = 3000;                        // Timeout HTTP WebRequest (ms)

//--- 2. Pengaturan Umum & Risiko (juga dipakai untuk Strategy Tester)
input group "=== 2. PENGATURAN UMUM & PROTEKSI ==="
input long                  InpMagicNumber        = 202607;               // Magic Number EA
input ENUM_ZSX_MODULE       InpInitialModule      = MOD_GRID_SCALPER;     // Modul Awal
input double                InpMaxSpreadPoints    = 400.0;                // Max Spread Global (points - Exness 3 digit: 400)
input int                   InpSlippagePoints     = 30;                   // Max Slippage (points)
input bool                  InpDailyTargetEnabled = true;                 // Aktifkan Target Profit Harian (Auto Close All)
input double                InpDailyTargetUSC     = 1000.0;               // Target Profit Harian (USC)
input bool                  InpEquityGuardEnabled = true;                 // Aktifkan Equity Guard (Max DD)
input double                InpEquityGuardMaxDD   = 25.0;                 // Max Drawdown (%)
input ENUM_ZSX_GUARD_ACTION InpEquityGuardAction  = GUARD_CLOSE_AND_LOCK; // Aksi saat Equity Guard aktif
input bool                  InpScheduleEnabled    = false;                // Aktifkan Jadwal ON/OFF
input int                   InpUtcOffsetHours     = 7;                    // Zona Waktu Jadwal (7 = WIB, 8 = WITA)
input string                InpScheduleStart      = "07:00";              // Jam Mulai (HH:MM)
input string                InpScheduleEnd        = "19:00";              // Jam Selesai (HH:MM)

//--- 3. Modul 01: Grid Stop Scalper (Buy Stop & Sell Stop 4-Layer 0.04->0.01)
input group "=== 3. MODUL 01: GRID STOP SCALPER ==="
input double InpGridBaseLot         = 0.04;  // Lot Layer 1 (default 0.04)
input double InpGridLotStep         = -0.01; // Perubahan Lot per Layer (-0.01 -> 0.04, 0.03, 0.02, 0.01)
input int    InpGridLayersPerSide   = 4;     // Jumlah Layer per Sisi (Buy Stop & Sell Stop)
input double InpGridStepPips        = 10.0;  // Jarak Antar Layer (Pips, Gold: 10 pips = 1.00)
input double InpGridTpAfterLastPips = 5.0;   // TP Setelah Melewati Layer Terakhir (Pips, 5 pips = 0.50)
input double InpGridSlPips          = 10.0;  // Stop Loss di Belakang Layer 1 (Pips, 0 = OFF)
input int    InpGridCooldownSec     = 3;     // Jeda Detik Setelah Kena TP/SL Sebelum Siklus Baru

//--- 4. Modul 02: EMA Scalper (TP 2p, Layer-3 TP 10p, TP +10000 / Cut -1000 / Cut Sisi -100)
input group "=== 4. MODUL 02: EMA SCALPER ==="
input double InpEmaBaseLot          = 0.03;    // Lot per Entry
input int    InpEmaTimeframeMin     = 1;       // Timeframe EMA (1, 5, 15, 30, 60)
input int    InpEmaPeriod           = 50;      // Periode 1 EMA (Harga > EMA = BUY, < EMA = SELL)
input double InpEmaTpPips           = 2.0;     // Take Profit Normal 1-2 Layer (Pips, Gold: 2p = 0.20)
input double InpEmaLayer3TpPips     = 10.0;    // TP saat >=3 Layer Terbuka di Layer ke-3 (Pips, 0 = OFF)
input double InpEmaLayerStepPips    = 10.0;    // Jarak Tambah Layer jika Nyangkut (Pips)
input int    InpEmaMaxOpenPerSide   = 10;      // Maksimal Layer Aktif per Sisi (Buy / Sell)
input double InpEmaMaxSingleLoss    = 100.0;   // Cut Sisi jika Entry Terbawah/Teratas Minus (USC, 0 = OFF)
input double InpEmaMaxFloatProfit   = 10000.0; // Target Profit Total -> Langsung Tutup Semua Posisi (0 = OFF)
input double InpEmaMaxFloatLoss     = 1000.0;  // Cut Loss Total -> Langsung Tutup Semua Posisi (0 = OFF)
input bool   InpEmaBasketExit       = true;    // Aktifkan Basket Exit saat 2 Layer Net Profit
input double InpEmaBasketProfitUSC  = 0.50;    // Minimal Net Profit Basket 2-Layer (USC)
input int    InpEmaCooldownSec      = 5;       // Jeda Detik Setelah Cut Loss / TP Total

//--- 5. Modul 03: Smart Grid Basket (Mult 1.35 + Step 13p + Close Money + Auto-Lot + Spread Filter)
input group "=== 5. MODUL 03: SMART GRID BASKET ==="
input double InpSgBaseLot            = 0.01;   // Lot Awal Dasar (0.01 -> kurva 0.01, 0.01, 0.02, 0.02, 0.03, 0.04)
input double InpSgLotMultiplier      = 1.35;   // Multiplier Lot Halus per Layer (default 1.35)
input double InpSgGridStepPips       = 13.0;   // Jarak Antar Layer / Grid Step (Pips, Gold: 13p = 1.30)
input int    InpSgMaxLayersPerSide   = 12;     // Maksimal Layer per Keranjang (Buy / Sell)
input double InpSgMaxLot             = 2.00;   // Batas Lot Maksimal per Order
input double InpSgBasketTargetUSC    = 5.0;    // Basket Close by Money / Equity per Keranjang (+5.0 USC)
input double InpSgBasketCutLossUSC   = 0.0;    // Opsional Cut Loss per Keranjang dalam Uang (0 = OFF)
input bool   InpSgAutoCompound       = true;   // Auto-Compounding Konservatif (Jaga Lot Awal 0.01 - 0.02)
input double InpSgBalancePerStepUSC  = 1500.0; // Tambah +0.01 Lot Awal Tiap Kelipatan Saldo (USC)
input double InpSgMaxStartLot        = 0.02;   // Batas Atas Lot Awal Auto-Compounding (0.02 agar >350 pips)
input double InpSgMaxSpreadPoints    = 350.0;  // Filter Spread Maksimal Buka Layer Baru (pts, cegah rollover/news)
input bool   InpSgDualSide           = true;   // Dual-Side (Keranjang BUY & SELL Bersamaan; false = searah EMA)
input int    InpSgCooldownSec        = 3;      // Jeda Detik Setelah Keranjang Tutup Sebelum Buka Lagi

//--- 6. Modul 04: Grid Limit Scalper (Dual-Side BUY/SELL LIMIT + Auto-Trim + Cut Sisi + Hard SL + Basket TP)
input group "=== 6. MODUL 04: GRID LIMIT SCALPER ==="
input double InpGlBaseLot           = 0.03;  // Lot per Grid Limit Level
input double InpGlGridStepUSD       = 1.00;  // Jarak Grid Limit (satuan harga Gold, misal 1.00)
input double InpGlTakeProfitUSD     = 1.00;  // Take Profit per Level (satuan harga Gold)
input double InpGlStopLossUSD       = 25.0;  // Hard SL Jauh per Tiket di Broker (USD, 0 = OFF)
input int    InpGlPendingLevels     = 6;     // Jumlah Antrean Pending Limit per Sisi
input int    InpGlMaxOpenPerSide    = 14;    // Maksimal Posisi Aktif per Sisi
input bool   InpGlAutoTrim          = true;  // Aktifkan Auto-Trim (Potong Layer Terjauh)
input int    InpGlAutoTrimMinLayers = 6;     // Mulai Auto-Trim jika Layer >=
input double InpGlAutoTrimBufferUSC = 1.0;   // Buffer Profit Surplus Auto-Trim (USC)
input double InpGlSideCutLossUSC    = 500.0; // Cut Loss Per Sisi (USC, tutup sisi minus saja, 0 = OFF)
input double InpGlSideBasketTpUSC   = 10.0;  // Basket TP Per Sisi saat >=2 Layer Net Profit (USC, 0 = OFF)
input int    InpGlCutCooldownSec    = 15;    // Jeda Detik Sisi yang Kena Cut Loss Sebelum Pasang Limit Baru

//--- 7. Modul 05: Gold VWAP Scalp M5 (Konversi Ea_Super_cuan.txt: HTF H1 + VWAP Band + RSI + 2 TP + Trail)
input group "=== 7. MODUL 05: GOLD VWAP SCALP M5 ==="
input bool   InpVwUseRiskPct        = true;  // Auto-Lot berdasarkan Risk % Equity (false = pakai Base Lot)
input double InpVwRiskPct           = 0.75;  // Risk % per Sinyal (default 0.75%)
input double InpVwBaseLot           = 0.04;  // Lot Tetap jika Auto-Lot OFF (default 0.04 -> split 0.02 + 0.02)
input double InpVwMaxLot            = 2.00;  // Batas Maksimal Total Lot per Sinyal
input int    InpVwExecTfMin         = 5;     // Timeframe Eksekusi (default 5 = M5)
input int    InpVwHtfMin            = 60;    // Timeframe Bias HTF (default 60 = H1)
input int    InpVwHtfEmaFast        = 21;    // HTF EMA Fast (default 21)
input int    InpVwHtfEmaSlow        = 55;    // HTF EMA Slow (default 55)
input bool   InpVwUseHtfBias        = true;  // Wajib Ikut Bias HTF H1
input bool   InpVwUseVwapZone       = true;  // Wajib Patuh Zona VWAP +-1 SD (Buy <= -1SD, Sell >= +1SD)
input int    InpVwVwapStartGmt      = 7;     // Jam Mulai Sesi VWAP GMT (default 7 = 07:00 GMT)
input int    InpVwVwapEndGmt        = 20;    // Jam Selesai Sesi VWAP GMT (default 20 = 20:00 GMT)
input int    InpVwRsiLen            = 14;    // RSI Length (default 14)
input double InpVwRsiBuy            = 52.0;  // RSI Buy Crossover >= (default 52)
input double InpVwRsiSell           = 48.0;  // RSI Sell Crossunder <= (default 48)
input int    InpVwEmaFast           = 9;     // M5 EMA Fast (default 9)
input int    InpVwEmaSlow           = 21;    // M5 EMA Slow (default 21)
input bool   InpVwUseEma            = true;  // Wajib Filter EMA M5 Searah
input bool   InpVwUseFvg            = false; // Wajib FVG Ekstra Selektif (default false)
input int    InpVwAtrLen            = 14;    // ATR Length untuk SL & Trailing (default 14)
input double InpVwSlAtrMult         = 1.2;   // Stop Loss = ATR x (default 1.2)
input double InpVwTp1R              = 1.0;   // TP1 = SL x (default 1.0R -> tutup 50% lot)
input double InpVwTp2R              = 2.5;   // TP2 = SL x (default 2.5R -> tutup sisa 50% lot)
input bool   InpVwUseTrail          = true;  // Trailing Stop (0.5x ATR) + Breakeven Setelah TP1
input bool   InpVwUseSess           = true;  // Filter Sesi Entry London + NY (GMT)
input int    InpVwSessStartGmt      = 7;     // Jam Mulai Entry GMT (default 7 = 14:00 WIB)
input int    InpVwSessEndGmt        = 20;    // Jam Selesai Entry GMT (default 20 = 03:00 WIB)

//--- 8. Modul 06: ZS-X RSI MARTI (RSI Oversold/Overbought + Martingale Halus + Basket TP)
input group "=== 8. MODUL 06: ZS-X RSI MARTI ==="
input double InpRmBaseLot           = 0.01;  // Lot Layer 1 (default 0.01)
input double InpRmLotMult           = 1.40;  // Pengali Lot Martingale Halus (default 1.4)
input double InpRmMaxLot            = 2.00;  // Batas Maksimal Lot per Order
input int    InpRmTfMin             = 5;     // Timeframe RSI (1, 5, 15, 30, 60)
input int    InpRmRsiPeriod         = 14;    // Periode RSI
input double InpRmRsiOversold       = 30.0;  // Level BUY saat RSI <= (default 30)
input double InpRmRsiOverbought     = 70.0;  // Level SELL saat RSI >= (default 70)
input double InpRmStepPips          = 15.0;  // Jarak Averaging Martingale (Pips, 15p = 1.50 Gold)
input int    InpRmMaxLayers         = 8;     // Maksimal Layer Aktif per Sisi
input double InpRmBasketTpMoney     = 5.0;   // Basket TP per Sisi (mata uang akun, default +5.0)
input double InpRmSideCutLossMoney  = 500.0; // Cut Loss per Sisi (0 = OFF, tutup sisi minus saja)
input int    InpRmCooldownSec       = 10;    // Jeda Detik Setelah Basket TP / Cut Loss

//--- 9. Modul 07: ZS-X TEPOS (Scalper Tipis Lot Flat / Bollinger Sideways — Tanpa Martingale)
input group "=== 9. MODUL 07: ZS-X TEPOS ==="
input double InpTpBaseLot           = 0.02;  // Lot Flat (Tanpa Martingale)
input int    InpTpTfMin             = 5;     // Timeframe Bollinger Bands (1, 5, 15, 30, 60)
input int    InpTpBbPeriod          = 20;    // Periode Bollinger Bands
input double InpTpBbDev             = 2.0;   // Deviasi Bollinger Bands
input double InpTpTpPips            = 8.0;   // Take Profit Tipis (Pips, 8p = 0.80 Gold)
input double InpTpSlPips            = 12.0;  // Hard Stop Loss Ketat di Broker (Pips, 0 = OFF)
input double InpTpTrailTrigPips     = 5.0;   // Geser SL ke Breakeven saat Profit >= X Pips (0 = OFF)
input int    InpTpMaxOpenSide       = 2;     // Maksimal Posisi Tipis Terbuka per Sisi
input double InpTpMinStepPips       = 10.0;  // Jarak Minimal Antar Entry jika Buka Posisi ke-2
input int    InpTpCooldownSec       = 15;    // Jeda Detik Antar Entry Baru

//--- 10. Modul 08: ZS-X GILINGAN (Dual-Side Grinder Agresif + TP Cepat)
input group "=== 10. MODUL 08: ZS-X GILINGAN ==="
input double InpGlnBaseLot          = 0.01;  // Lot Awal per Sisi
input double InpGlnLotMult          = 1.20;  // Pengali Lot Layer (1.0 = flat, 1.2 = halus)
input double InpGlnMaxLot           = 1.00;  // Batas Maksimal Lot per Order
input double InpGlnStepPips         = 10.0;  // Jarak Tambah Layer (Pips, 10p = 1.00 Gold)
input double InpGlnTpPips           = 6.0;   // TP Cepat per Tiket (Pips, 6p = 0.60 Gold)
input int    InpGlnMaxLayers        = 10;    // Maksimal Layer Aktif per Sisi
input double InpGlnBasketTpMoney    = 8.0;   // Basket TP Serentak saat >=2 Layer Net Profit (0 = OFF)
input double InpGlnSideCutLossMoney = 500.0; // Cut Loss per Sisi (tutup sisi minus saja, 0 = OFF)
input bool   InpGlnDualSide         = true;  // Giling 2 Arah BUY & SELL Bersamaan (false = searah EMA)
input int    InpGlnCooldownSec      = 3;     // Jeda Detik Setelah Basket TP / Cut Loss

//--- 11. Modul 09: ZS-X BINGUNG (Hedging & Zone Recovery untuk Market Galau)
input group "=== 11. MODUL 09: ZS-X BINGUNG ==="
input double InpBngBaseLot          = 0.01;  // Lot Posisi Awal Step 1
input double InpBngRecoveryMult     = 1.50;  // Pengali Lot Tiap Balik Arah / Hedge
input double InpBngMaxLot           = 2.00;  // Batas Maksimal Lot per Order
input double InpBngZonePips         = 15.0;  // Lebar Zona Balik Arah / Hedge (Pips, 15p = 1.50 Gold)
input double InpBngTpPips           = 10.0;  // Target TP Cepat saat Step 1 (Pips, 0 = pakai Target Uang)
input double InpBngTargetMoney      = 5.0;   // Net Profit Target Penutup Semua Kaki Recovery
input int    InpBngMaxSteps         = 6;     // Maksimal Step Recovery Bolak-Balik
input double InpBngMaxCycleLoss     = 500.0; // Cut Loss Total Siklus Gabungan (0 = OFF)
input int    InpBngEmaPeriod        = 20;    // Periode EMA M5 Penentu Arah Step 1
input int    InpBngCooldownSec      = 10;    // Jeda Detik Setelah Siklus Selesai / Cut Loss

//--- Global Objects & State
CTrade           g_trade;
CModGridScalper  g_modGrid;
CModEmaScalper   g_modEma;
CModSmartGrid    g_modSmartGrid;
CModGridLimit    g_modGridLimit;
CModVwapScalp    g_modVwapScalp;
CModRsiMarti     g_modRsiMarti;
CModTepos        g_modTepos;
CModGilingan     g_modGilingan;
CModBingung      g_modBingung;

ZSXRemoteConfig  g_cfg;
ZSXTelemetry     g_tel;

ENUM_ZSX_MODULE  g_activeModule          = MOD_GRID_SCALPER;
ENUM_ZSX_STATE   g_state                 = STATE_RUNNING;
string           g_stateReason           = "";
bool             g_equityGuardTriggered  = false;
long             g_lastAckCommandId      = 0;
double           g_trimProfitPool        = 0.0;
string           g_gvModuleKey           = "";
string           g_gvTargetDayKey        = "";
string           g_gvTargetValKey        = "";
int              g_dailyTargetReachedDay = 0;   // YYYYMMDD lokal saat target harian tercapai
double           g_dailyTargetHitAmount  = 0.0; // Nilai target saat tercapai (reset jika user menaikkan target)

//+------------------------------------------------------------------+
//| Hitung kode tanggal lokal (YYYYMMDD) sesuai zona waktu user      |
//+------------------------------------------------------------------+
int GetLocalDayKey(int utcOffsetHours)
{
   datetime localNow = TimeGMT() + utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);
   return dt.year * 10000 + dt.mon * 100 + dt.day;
}

//+------------------------------------------------------------------+
//| Muat konfigurasi awal dari Input EA                              |
//+------------------------------------------------------------------+
void LoadDefaultConfigFromInputs()
{
   g_cfg.power               = true;
   g_cfg.stopMode            = STOP_SAFE;
   g_cfg.targetModule        = InpInitialModule;
   g_cfg.maxSpreadPoints     = InpMaxSpreadPoints;

   g_cfg.dailyTargetEnabled  = InpDailyTargetEnabled;
   g_cfg.dailyTargetUSC      = InpDailyTargetUSC;

   g_cfg.equityGuardEnabled  = InpEquityGuardEnabled;
   g_cfg.equityGuardMaxDDPct = InpEquityGuardMaxDD;
   g_cfg.equityGuardAction   = InpEquityGuardAction;

   g_cfg.schedule.enabled        = InpScheduleEnabled;
   g_cfg.schedule.utcOffsetHours = InpUtcOffsetHours;
   g_cfg.schedule.startHour      = 7;
   g_cfg.schedule.startMinute    = 0;
   g_cfg.schedule.endHour        = 19;
   g_cfg.schedule.endMinute      = 0;
   ZSX_ParseHHMM(InpScheduleStart, g_cfg.schedule.startHour, g_cfg.schedule.startMinute);
   ZSX_ParseHHMM(InpScheduleEnd,   g_cfg.schedule.endHour,   g_cfg.schedule.endMinute);

   g_cfg.grid.baseLot         = InpGridBaseLot;
   g_cfg.grid.lotStep         = InpGridLotStep;
   g_cfg.grid.layersPerSide   = InpGridLayersPerSide;
   g_cfg.grid.stepPips        = InpGridStepPips;
   g_cfg.grid.tpAfterLastPips = InpGridTpAfterLastPips;
   g_cfg.grid.slPips          = InpGridSlPips;
   g_cfg.grid.cooldownSec     = InpGridCooldownSec;

   g_cfg.ema.baseLot           = InpEmaBaseLot;
   g_cfg.ema.timeframeMinutes  = InpEmaTimeframeMin;
   g_cfg.ema.emaPeriod         = InpEmaPeriod;
   g_cfg.ema.tpPips            = InpEmaTpPips;
   g_cfg.ema.layer3TpPips      = InpEmaLayer3TpPips;
   g_cfg.ema.layerStepPips     = InpEmaLayerStepPips;
   g_cfg.ema.maxOpenPerSide    = InpEmaMaxOpenPerSide;
   g_cfg.ema.maxSingleLoss     = InpEmaMaxSingleLoss;
   g_cfg.ema.maxFloatingProfit = InpEmaMaxFloatProfit;
   g_cfg.ema.maxFloatingLoss   = InpEmaMaxFloatLoss;
   g_cfg.ema.basketExitEnabled = InpEmaBasketExit;
   g_cfg.ema.basketProfitUSC   = InpEmaBasketProfitUSC;
   g_cfg.ema.cooldownSec       = InpEmaCooldownSec;

   g_cfg.smartGrid.baseLot             = InpSgBaseLot;
   g_cfg.smartGrid.lotMultiplier       = InpSgLotMultiplier;
   g_cfg.smartGrid.gridStepPips        = InpSgGridStepPips;
   g_cfg.smartGrid.maxLayersPerSide    = InpSgMaxLayersPerSide;
   g_cfg.smartGrid.maxLot              = InpSgMaxLot;
   g_cfg.smartGrid.basketTargetUSC     = InpSgBasketTargetUSC;
   g_cfg.smartGrid.basketCutLossUSC    = InpSgBasketCutLossUSC;
   g_cfg.smartGrid.autoCompoundEnabled = InpSgAutoCompound;
   g_cfg.smartGrid.balancePerStepUSC   = InpSgBalancePerStepUSC;
   g_cfg.smartGrid.maxStartLot         = InpSgMaxStartLot;
   g_cfg.smartGrid.maxSpreadPoints     = InpSgMaxSpreadPoints;
   g_cfg.smartGrid.dualSideEnabled     = InpSgDualSide;
   g_cfg.smartGrid.cooldownSec         = InpSgCooldownSec;

   g_cfg.gridLimit.baseLot           = InpGlBaseLot;
   g_cfg.gridLimit.gridStepUSD       = InpGlGridStepUSD;
   g_cfg.gridLimit.takeProfitUSD     = InpGlTakeProfitUSD;
   g_cfg.gridLimit.stopLossUSD       = InpGlStopLossUSD;
   g_cfg.gridLimit.pendingLevels     = InpGlPendingLevels;
   g_cfg.gridLimit.maxOpenPerSide    = InpGlMaxOpenPerSide;
   g_cfg.gridLimit.autoTrimEnabled   = InpGlAutoTrim;
   g_cfg.gridLimit.autoTrimMinLayers = InpGlAutoTrimMinLayers;
   g_cfg.gridLimit.autoTrimBufferUSC = InpGlAutoTrimBufferUSC;
   g_cfg.gridLimit.sideCutLossUSC    = InpGlSideCutLossUSC;
   g_cfg.gridLimit.sideBasketTpUSC   = InpGlSideBasketTpUSC;
   g_cfg.gridLimit.cutCooldownSec    = InpGlCutCooldownSec;

   g_cfg.vwapScalp.useRiskPercent    = InpVwUseRiskPct;
   g_cfg.vwapScalp.riskPct           = InpVwRiskPct;
   g_cfg.vwapScalp.baseLot           = InpVwBaseLot;
   g_cfg.vwapScalp.maxLot            = InpVwMaxLot;
   g_cfg.vwapScalp.execTimeframeMin  = InpVwExecTfMin;
   g_cfg.vwapScalp.htfMinutes        = InpVwHtfMin;
   g_cfg.vwapScalp.htfEmaFast        = InpVwHtfEmaFast;
   g_cfg.vwapScalp.htfEmaSlow        = InpVwHtfEmaSlow;
   g_cfg.vwapScalp.useHtfBias        = InpVwUseHtfBias;
   g_cfg.vwapScalp.useVwapZone       = InpVwUseVwapZone;
   g_cfg.vwapScalp.vwapStartHourGMT  = InpVwVwapStartGmt;
   g_cfg.vwapScalp.vwapEndHourGMT    = InpVwVwapEndGmt;
   g_cfg.vwapScalp.rsiLength         = InpVwRsiLen;
   g_cfg.vwapScalp.rsiBuyLevel       = InpVwRsiBuy;
   g_cfg.vwapScalp.rsiSellLevel      = InpVwRsiSell;
   g_cfg.vwapScalp.emaFast           = InpVwEmaFast;
   g_cfg.vwapScalp.emaSlow           = InpVwEmaSlow;
   g_cfg.vwapScalp.useEmaFilter      = InpVwUseEma;
   g_cfg.vwapScalp.useFvgFilter      = InpVwUseFvg;
   g_cfg.vwapScalp.atrLength         = InpVwAtrLen;
   g_cfg.vwapScalp.slAtrMult         = InpVwSlAtrMult;
   g_cfg.vwapScalp.tp1R              = InpVwTp1R;
   g_cfg.vwapScalp.tp2R              = InpVwTp2R;
   g_cfg.vwapScalp.useTrailing       = InpVwUseTrail;
   g_cfg.vwapScalp.useSessionFilter  = InpVwUseSess;
   g_cfg.vwapScalp.sessStartHourGMT  = InpVwSessStartGmt;
   g_cfg.vwapScalp.sessEndHourGMT    = InpVwSessEndGmt;

   g_cfg.rsiMarti.baseLot            = InpRmBaseLot;
   g_cfg.rsiMarti.lotMultiplier      = InpRmLotMult;
   g_cfg.rsiMarti.maxLot             = InpRmMaxLot;
   g_cfg.rsiMarti.timeframeMinutes   = InpRmTfMin;
   g_cfg.rsiMarti.rsiPeriod          = InpRmRsiPeriod;
   g_cfg.rsiMarti.rsiOversold        = InpRmRsiOversold;
   g_cfg.rsiMarti.rsiOverbought      = InpRmRsiOverbought;
   g_cfg.rsiMarti.stepPips           = InpRmStepPips;
   g_cfg.rsiMarti.maxLayersPerSide   = InpRmMaxLayers;
   g_cfg.rsiMarti.basketTpMoney      = InpRmBasketTpMoney;
   g_cfg.rsiMarti.sideCutLossMoney   = InpRmSideCutLossMoney;
   g_cfg.rsiMarti.cooldownSec        = InpRmCooldownSec;

   g_cfg.tepos.baseLot               = InpTpBaseLot;
   g_cfg.tepos.timeframeMinutes      = InpTpTfMin;
   g_cfg.tepos.bbPeriod              = InpTpBbPeriod;
   g_cfg.tepos.bbDeviation           = InpTpBbDev;
   g_cfg.tepos.tpPips                = InpTpTpPips;
   g_cfg.tepos.slPips                = InpTpSlPips;
   g_cfg.tepos.trailTriggerPips      = InpTpTrailTrigPips;
   g_cfg.tepos.maxOpenPerSide        = InpTpMaxOpenSide;
   g_cfg.tepos.minStepPips           = InpTpMinStepPips;
   g_cfg.tepos.cooldownSec           = InpTpCooldownSec;

   g_cfg.gilingan.baseLot            = InpGlnBaseLot;
   g_cfg.gilingan.lotMultiplier      = InpGlnLotMult;
   g_cfg.gilingan.maxLot             = InpGlnMaxLot;
   g_cfg.gilingan.stepPips           = InpGlnStepPips;
   g_cfg.gilingan.tpPips             = InpGlnTpPips;
   g_cfg.gilingan.maxLayersPerSide   = InpGlnMaxLayers;
   g_cfg.gilingan.basketTpMoney      = InpGlnBasketTpMoney;
   g_cfg.gilingan.sideCutLossMoney   = InpGlnSideCutLossMoney;
   g_cfg.gilingan.dualSide           = InpGlnDualSide;
   g_cfg.gilingan.cooldownSec        = InpGlnCooldownSec;

   g_cfg.bingung.baseLot             = InpBngBaseLot;
   g_cfg.bingung.recoveryMult        = InpBngRecoveryMult;
   g_cfg.bingung.maxLot              = InpBngMaxLot;
   g_cfg.bingung.zonePips            = InpBngZonePips;
   g_cfg.bingung.tpPips              = InpBngTpPips;
   g_cfg.bingung.targetMoney         = InpBngTargetMoney;
   g_cfg.bingung.maxRecoverySteps    = InpBngMaxSteps;
   g_cfg.bingung.maxCycleLossMoney   = InpBngMaxCycleLoss;
   g_cfg.bingung.emaPeriod           = InpBngEmaPeriod;
   g_cfg.bingung.cooldownSec         = InpBngCooldownSec;

   g_cfg.pendingCommandId   = 0;
   g_cfg.pendingCommandType = "";
}

//+------------------------------------------------------------------+
//| Perbarui snapshot telemetry akun & posisi                        |
//+------------------------------------------------------------------+
void RefreshTelemetry()
{
   int    bCnt = 0, sCnt = 0, pCnt = 0;
   double bLots = 0.0, sLots = 0.0, fltPL = 0.0;
   ZSX_CountExposure(_Symbol, InpMagicNumber, bCnt, sCnt, bLots, sLots, fltPL, pCnt);

   if(bCnt + sCnt == 0)
      g_trimProfitPool = 0.0;

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double dd  = (bal > 0.0 && fltPL < 0.0) ? (-fltPL / bal * 100.0) : 0.0;

   g_tel.accountNumber        = AccountInfoInteger(ACCOUNT_LOGIN);
   g_tel.accountCurrency      = AccountInfoString(ACCOUNT_CURRENCY);
   g_tel.symbol               = _Symbol;
   g_tel.bid                  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   g_tel.ask                  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   g_tel.spreadPoints         = ZSX_CurrentSpreadPoints(_Symbol);
   g_tel.balance              = bal;
   g_tel.equity               = eq;
   g_tel.freeMargin           = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   g_tel.floatingPL           = fltPL;
   g_tel.drawdownPct          = dd;
   g_tel.todayProfit          = ZSX_CalculateTodayProfit(_Symbol, InpMagicNumber, g_cfg.schedule.utcOffsetHours);
   g_tel.openBuyCount         = bCnt;
   g_tel.openSellCount        = sCnt;
   g_tel.pendingCount         = pCnt;
   g_tel.openBuyLots          = bLots;
   g_tel.openSellLots         = sLots;
   g_tel.trimProfitPool       = g_trimProfitPool;
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
}

//+------------------------------------------------------------------+
//| Jalankan perintah darurat sekali-jalan dari Dashboard            |
//+------------------------------------------------------------------+
void ProcessPendingCommand()
{
   if(g_cfg.pendingCommandId <= 0 || g_cfg.pendingCommandId <= g_lastAckCommandId)
      return;

   if(g_cfg.pendingCommandType == "CLOSE_ALL")
   {
      g_modGrid.ResetCycle();
      int delOrd = ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      int clsPos = ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
      g_trimProfitPool = 0.0;
      g_cfg.power      = false;
      g_cfg.stopMode   = STOP_HARD_LOCK;
      g_state          = STATE_HARD_LOCK;
      g_stateReason    = "Emergency Close All dari Dashboard";
      PrintFormat("[ZS-X CMD] CLOSE_ALL dieksekusi: %d pending dihapus, %d posisi ditutup.", delOrd, clsPos);
   }
   else if(g_cfg.pendingCommandType == "RESET_GUARD")
   {
      g_equityGuardTriggered = false;
      g_stateReason          = "Equity Guard di-reset oleh user";
      Print("[ZS-X CMD] Equity Guard di-reset dari Dashboard.");
   }

   g_lastAckCommandId = g_cfg.pendingCommandId;
}

//+------------------------------------------------------------------+
//| Sinkronkan state terbaru ke HUD                                  |
//+------------------------------------------------------------------+
void RenderHud()
{
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
   g_tel.trimProfitPool       = g_trimProfitPool;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   string extraMod = "";
   if(g_activeModule == MOD_VWAP_SCALP)     extraMod = g_modVwapScalp.GetHudLine();
   else if(g_activeModule == MOD_RSI_MARTI) extraMod = g_modRsiMarti.GetHudLine();
   else if(g_activeModule == MOD_TEPOS)     extraMod = g_modTepos.GetHudLine();
   else if(g_activeModule == MOD_BINGUNG)   extraMod = g_modBingung.GetHudLine();
   ZSX_UpdateHud(g_tel, g_cfg, extraMod);
}

//+------------------------------------------------------------------+
//| Eksekusi modul yang aktif                                        |
//+------------------------------------------------------------------+
void ExecuteActiveModule(const bool manageOnly, const bool spreadOk)
{
   if(g_activeModule == MOD_GRID_SCALPER)
      g_modGrid.OnTick(g_trade, g_cfg.grid, manageOnly, spreadOk);
   else if(g_activeModule == MOD_EMA_SCALPER)
      g_modEma.OnTick(g_trade, g_cfg.ema, manageOnly, spreadOk);
   else if(g_activeModule == MOD_SMART_GRID)
      g_modSmartGrid.OnTick(g_trade, g_cfg.smartGrid, manageOnly, spreadOk);
   else if(g_activeModule == MOD_GRID_LIMIT)
      g_modGridLimit.OnTick(g_trade, g_cfg.gridLimit, manageOnly, spreadOk, g_trimProfitPool);
   else if(g_activeModule == MOD_VWAP_SCALP)
      g_modVwapScalp.OnTick(g_trade, g_cfg.vwapScalp, manageOnly, spreadOk);
   else if(g_activeModule == MOD_RSI_MARTI)
      g_modRsiMarti.OnTick(g_trade, g_cfg.rsiMarti, manageOnly, spreadOk);
   else if(g_activeModule == MOD_TEPOS)
      g_modTepos.OnTick(g_trade, g_cfg.tepos, manageOnly, spreadOk);
   else if(g_activeModule == MOD_GILINGAN)
      g_modGilingan.OnTick(g_trade, g_cfg.gilingan, manageOnly, spreadOk);
   else if(g_activeModule == MOD_BINGUNG)
      g_modBingung.OnTick(g_trade, g_cfg.bingung, manageOnly, spreadOk);
}

//+------------------------------------------------------------------+
//| Bersihkan sisa objek chart lama (jika upgrade dari versi lama)   |
//+------------------------------------------------------------------+
void CleanupLegacyChartObjects()
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "ZSX_4P_") == 0)
         ObjectDelete(0, name);
   }
}

//+------------------------------------------------------------------+
//| Inisialisasi EA                                                  |
//+------------------------------------------------------------------+
int OnInit()
{
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   LoadDefaultConfigFromInputs();
   CleanupLegacyChartObjects();

   string gvPrefix   = StringFormat("ZSX_%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvModuleKey     = "ZSX_MOD_" + StringFormat("%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvTargetDayKey  = gvPrefix + "_TGTDAY";
   g_gvTargetValKey  = gvPrefix + "_TGTVAL";

   // Pulihkan modul terakhir (fallback ke Grid Stop Scalper jika tidak valid)
   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvModuleKey))
   {
      int savedMod = (int)GlobalVariableGet(g_gvModuleKey);
      if(savedMod >= (int)MOD_GRID_SCALPER && savedMod <= (int)MOD_BINGUNG)
      {
         g_activeModule     = (ENUM_ZSX_MODULE)savedMod;
         g_cfg.targetModule = g_activeModule;
      }
      else
      {
         g_activeModule     = MOD_GRID_SCALPER;
         g_cfg.targetModule = MOD_GRID_SCALPER;
         GlobalVariableSet(g_gvModuleKey, (double)g_activeModule);
      }
   }
   else
   {
      g_activeModule = InpInitialModule;
   }

   // Pulihkan latch target harian jika MT5 restart di hari yang sama
   g_dailyTargetReachedDay = 0;
   g_dailyTargetHitAmount  = 0.0;
   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvTargetDayKey))
   {
      g_dailyTargetReachedDay = (int)GlobalVariableGet(g_gvTargetDayKey);
      if(GlobalVariableCheck(g_gvTargetValKey))
         g_dailyTargetHitAmount = GlobalVariableGet(g_gvTargetValKey);
   }

   g_modGrid.Init(_Symbol, InpMagicNumber);
   g_modEma.Init(_Symbol, InpMagicNumber);
   g_modSmartGrid.Init(_Symbol, InpMagicNumber);
   g_modGridLimit.Init(_Symbol, InpMagicNumber);
   g_modVwapScalp.Init(_Symbol, InpMagicNumber);
   g_modRsiMarti.Init(_Symbol, InpMagicNumber);
   g_modTepos.Init(_Symbol, InpMagicNumber);
   g_modGilingan.Init(_Symbol, InpMagicNumber);
   g_modBingung.Init(_Symbol, InpMagicNumber);

   g_tel.lastSyncStatus = MQLInfoInteger(MQL_TESTER) ? "STRATEGY TESTER" : "MENUNGGU SYNC...";
   g_tel.lastSyncTime   = 0;

   RefreshTelemetry();
   if(!MQLInfoInteger(MQL_TESTER))
   {
      int syncSec = MathMax(1, InpSyncIntervalSec);
      EventSetTimer(syncSec);

      string syncMsg = "";
      if(ZSX_SyncWithServer(InpServerUrl, InpApiKey, InpHttpTimeoutMs, g_tel, g_cfg, syncMsg))
      {
         g_tel.lastSyncTime = TimeCurrent();
         ProcessPendingCommand();
      }
      g_tel.lastSyncStatus = syncMsg;
   }

   RenderHud();
   PrintFormat("[ZS-X] Master EA v3.00 (9 Modul) aktif pada %s | Modul: %s | Magic: %I64d",
               _Symbol, ModuleToLabel(g_activeModule), InpMagicNumber);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Deinisialisasi EA                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_modEma.Deinit();
   g_modSmartGrid.Deinit();
   g_modVwapScalp.Deinit();
   g_modRsiMarti.Deinit();
   g_modTepos.Deinit();
   g_modGilingan.Deinit();
   g_modBingung.Deinit();
   Comment("");
}

//+------------------------------------------------------------------+
//| Sinkronisasi berkala dengan Web Dashboard                        |
//+------------------------------------------------------------------+
void OnTimer()
{
   RefreshTelemetry();

   string syncMsg = "";
   if(ZSX_SyncWithServer(InpServerUrl, InpApiKey, InpHttpTimeoutMs, g_tel, g_cfg, syncMsg))
   {
      g_tel.lastSyncTime = TimeCurrent();
      ProcessPendingCommand();
   }
   g_tel.lastSyncStatus = syncMsg;

   RefreshTelemetry();
   RenderHud();
}

//+------------------------------------------------------------------+
//| Event transaksi: deteksi TP/SL Modul 01 & Auto-Trim Modul 04     |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;

   if(g_activeModule != MOD_GRID_SCALPER && g_activeModule != MOD_GRID_LIMIT)
      return;

   if(!HistoryDealSelect(trans.deal))
      return;

   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber) return;

   ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

   if(g_activeModule == MOD_GRID_SCALPER)
   {
      ENUM_DEAL_REASON reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON);
      g_modGrid.NotifyDealClosed(reason);
   }
   else if(g_activeModule == MOD_GRID_LIMIT && g_cfg.gridLimit.autoTrimEnabled)
   {
      double netProfit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
                         HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                         HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
      if(netProfit > 0.0 && ZSX_CountTotalPositions(_Symbol, InpMagicNumber) > 0)
         g_trimProfitPool += netProfit;
   }
}

//+------------------------------------------------------------------+
//| Main State Machine di setiap Tick                                |
//+------------------------------------------------------------------+
void OnTick()
{
   RefreshTelemetry();
   int  openPos  = g_tel.openBuyCount + g_tel.openSellCount;
   bool spreadOk = (g_cfg.maxSpreadPoints <= 0.0 || g_tel.spreadPoints <= g_cfg.maxSpreadPoints);

   // 1. PRIORITAS TERTINGGI: Equity Guard (Max Drawdown Protection)
   if(g_cfg.equityGuardEnabled && !g_equityGuardTriggered &&
      g_cfg.equityGuardMaxDDPct > 0.0 && g_tel.drawdownPct >= g_cfg.equityGuardMaxDDPct)
   {
      g_equityGuardTriggered = true;
      g_modGrid.ResetCycle();
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(g_cfg.equityGuardAction == GUARD_CLOSE_AND_LOCK)
      {
         ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
         g_trimProfitPool = 0.0;
         g_stateReason = StringFormat("Max DD %.2f%% tercapai -> Close All & Lock", g_tel.drawdownPct);
      }
      else
      {
         g_stateReason = StringFormat("Max DD %.2f%% tercapai -> Kunci Penuh", g_tel.drawdownPct);
      }

      Print("[ZS-X EQUITY GUARD] ", g_stateReason);
   }

   if(g_equityGuardTriggered)
   {
      g_state = STATE_EQUITY_GUARD;
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      RenderHud();
      return;
   }

   // 2. TARGET PROFIT HARIAN -> OTOMATIS CLOSE SEMUA LAYER & PENDING (BERAPAPUN HASIL AKHIRNYA)
   int todayKey = GetLocalDayKey(g_cfg.schedule.utcOffsetHours);

   if(!g_cfg.dailyTargetEnabled || g_cfg.dailyTargetUSC <= 0.0)
   {
      if(g_dailyTargetReachedDay != 0)
      {
         g_dailyTargetReachedDay = 0;
         g_dailyTargetHitAmount  = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvTargetDayKey); GlobalVariableDel(g_gvTargetValKey); }
      }
   }
   else
   {
      // Reset otomatis saat berganti hari atau jika user sengaja menaikkan target hari ini
      if(g_dailyTargetReachedDay != 0 && g_dailyTargetReachedDay != todayKey)
      {
         g_dailyTargetReachedDay = 0;
         g_dailyTargetHitAmount  = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvTargetDayKey); GlobalVariableDel(g_gvTargetValKey); }
      }
      if(g_dailyTargetReachedDay == todayKey && g_cfg.dailyTargetUSC > g_dailyTargetHitAmount + 1e-6)
      {
         g_dailyTargetReachedDay = 0;
         g_dailyTargetHitAmount  = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvTargetDayKey); GlobalVariableDel(g_gvTargetValKey); }
      }

      // Cek apakah profit hari ini sudah menyentuh target (realized ATAU realized + floating)
      bool hitNow = (g_tel.todayProfit >= g_cfg.dailyTargetUSC ||
                     (g_tel.todayProfit + g_tel.floatingPL) >= g_cfg.dailyTargetUSC);

      if(hitNow && g_dailyTargetReachedDay != todayKey)
      {
         g_dailyTargetReachedDay = todayKey;
         g_dailyTargetHitAmount  = g_cfg.dailyTargetUSC;
         if(!MQLInfoInteger(MQL_TESTER))
         {
            GlobalVariableSet(g_gvTargetDayKey, (double)g_dailyTargetReachedDay);
            GlobalVariableSet(g_gvTargetValKey, g_dailyTargetHitAmount);
         }
         PrintFormat("[ZS-X TARGET HARIAN] Target %.2f tercapai! (Realized=%.2f, Floating=%.2f) -> Auto Close All Layer & Stop sampai besok.",
                     g_cfg.dailyTargetUSC, g_tel.todayProfit, g_tel.floatingPL);
      }

      if(g_dailyTargetReachedDay == todayKey)
      {
         g_modGrid.ResetCycle();
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_trimProfitPool = 0.0;
            RefreshTelemetry();
         }

         g_state       = STATE_TARGET_HIT;
         g_stateReason = StringFormat("Target %.0f tercapai -> Semua layer ditutup (Net %.2f)",
                                      g_cfg.dailyTargetUSC, g_tel.todayProfit);
         RenderHud();
         return;
      }
   }

   // 3. KUNCI PENUH (INSTAN)
   if(!g_cfg.power && g_cfg.stopMode == STOP_HARD_LOCK)
   {
      g_state       = STATE_HARD_LOCK;
      g_stateReason = "System Core OFF (Kunci Penuh Instan)";
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      if(openPos == 0)
         g_modGrid.ResetCycle();
      RenderHud();
      return;
   }

   // 4. GRACEFUL SWITCH (Kawal floating modul lama hingga 0 posisi sebelum ganti)
   if(g_activeModule != g_cfg.targetModule)
   {
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(openPos == 0)
      {
         g_activeModule   = g_cfg.targetModule;
         g_trimProfitPool = 0.0;
         g_modGrid.ResetCycle();
         if(!MQLInfoInteger(MQL_TESTER))
            GlobalVariableSet(g_gvModuleKey, (double)g_activeModule);
         PrintFormat("[ZS-X Graceful Switch] Posisi 0 -> Beralih ke modul: %s", ModuleToLabel(g_activeModule));
      }
      else
      {
         g_state       = STATE_SWITCHING;
         g_stateReason = StringFormat("Kawal %d posisi sebelum ganti ke %s",
                                      openPos, ModuleToLabel(g_cfg.targetModule));
         ExecuteActiveModule(true, spreadOk);
         RenderHud();
         return;
      }
   }

   // 5. CEK KONDISI MODE AMAN (Power OFF Safe / Di Luar Jadwal)
   bool outOfSched = !ZSX_IsWithinSchedule(g_cfg.schedule);
   bool manualSafe = (!g_cfg.power && g_cfg.stopMode == STOP_SAFE);

   if(manualSafe || outOfSched)
   {
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(outOfSched)
      {
         g_state       = STATE_SCHEDULE_PAUSE;
         g_stateReason = StringFormat("Di luar jam aktif (%02d:%02d - %02d:%02d UTC%+d)",
                                      g_cfg.schedule.startHour, g_cfg.schedule.startMinute,
                                      g_cfg.schedule.endHour, g_cfg.schedule.endMinute,
                                      g_cfg.schedule.utcOffsetHours);
      }
      else
      {
         g_state       = (openPos > 0) ? STATE_SAFE_STOP : STATE_STANDBY;
         g_stateReason = (openPos > 0) ? StringFormat("Mode Aman: mengawal %d posisi hingga TP/SL", openPos)
                                       : "Mode Aman: 0 posisi (Standby)";
      }

      if(openPos > 0)
         ExecuteActiveModule(true, spreadOk);
      else
         g_modGrid.ResetCycle();

      RenderHud();
      return;
   }

   // 6. MODE NORMAL (ONLINE & AKTIF)
   g_state = STATE_RUNNING;
   ExecuteActiveModule(false, spreadOk);
   if(!spreadOk)
      g_stateReason = StringFormat("Menunggu spread turun (%.1f > %.0f)", g_tel.spreadPoints, g_cfg.maxSpreadPoints);
   else if(g_activeModule == MOD_SMART_GRID && !g_modSmartGrid.IsSpreadAllowed(g_cfg.smartGrid))
      g_stateReason = StringFormat("Filter Spread Modul 03 (%.1f > %.0f pts) — tunda layer baru", g_tel.spreadPoints, g_cfg.smartGrid.maxSpreadPoints);
   else
      g_stateReason = "Berjalan normal";
   RenderHud();
}
//+------------------------------------------------------------------+
