//+------------------------------------------------------------------+
//|                                                 ZSX_MasterEA.mq5 |
//|           ZS-X Personal Multi-Module Master EA for MT5           |
//| 01 EMA | 02 Grid Limit | 03 PSAR Trend | 04 Gilingan Recovery    |
//+------------------------------------------------------------------+
#property copyright "ZS-X Personal EA System"
#property version   "4.30"
#property description "Master EA Multi-Pair (XAUUSD & BTCUSD) 4-Modul Fokus + Max Daily Loss, Peak-Equity Guard, Cicil Pips Pasti & Stop Balas Dendam."

#include <Trade\Trade.mqh>
#include "modules/ZSX_Types.mqh"
#include "modules/ZSX_Json.mqh"
#include "modules/ZSX_TradeUtils.mqh"
#include "modules/ZSX_ApiSync.mqh"
#include "modules/ZSX_ModEmaScalper.mqh"
#include "modules/ZSX_ModGridLimit.mqh"
#include "modules/ZSX_ModPsarTrend.mqh"
#include "modules/ZSX_ModGilinganRecovery.mqh"
#include "modules/ZSX_Hud.mqh"

//--- 1. Koneksi Web Dashboard
input group "=== 1. WEB DASHBOARD & SYNC ==="
input string InpServerUrl       = "http://127.0.0.1:3080";     // URL Backend Web Dashboard
input string InpApiKey          = "zsx-personal-key-2026";     // API Key (samakan dengan .env)
input int    InpSyncIntervalSec = 3;                           // Interval sinkronisasi (detik)
input int    InpHttpTimeoutMs   = 3000;                        // Timeout HTTP WebRequest (ms)

//--- 2. Pengaturan Umum & Risiko (juga dipakai untuk Strategy Tester)
input group "=== 2. PENGATURAN UMUM & PROTEKSI ==="
input long                  InpMagicNumber        = 202607;               // Magic Number EA (otomatis terpisah per Symbol)
input ENUM_ZSX_MODULE       InpInitialModule      = MOD_GRID_LIMIT;       // Modul Awal
input bool                  InpAutoBtcPreset      = true;                 // Auto-Preset BTCUSD (1p=1 USD) saat offline/Tester
input double                InpMaxSpreadPoints    = 400.0;                // Max Spread Global (XAU: 400 | BTC otomatis 6000)
input int                   InpSlippagePoints     = 30;                   // Max Slippage (points)
input bool                  InpDailyTargetEnabled = true;                 // Aktifkan Target Profit Harian (Auto Close All)
input double                InpDailyTargetUSC     = 1000.0;               // Target Profit Harian (USC)
input bool                  InpEquityGuardEnabled = true;                 // Aktifkan Equity Guard (Max DD)
input double                InpEquityGuardMaxDD   = 25.0;                 // Max Drawdown (%)
input ENUM_ZSX_GUARD_ACTION InpEquityGuardAction  = GUARD_CLOSE_AND_LOCK; // Aksi saat Equity Guard aktif
input bool                  InpDailyLossEnabled   = true;                 // Aktifkan Batas Rugi Harian (Stop sampai besok)
input double                InpDailyLossPct       = 8.0;                  // Max Rugi Harian (% saldo awal hari, Realized+Floating)
input bool                  InpUsePeakEquityDD    = true;                 // Equity Guard hitung DD dari Puncak Equity (tangkap Realized Loss!)
input bool                  InpScheduleEnabled    = false;                // Aktifkan Jadwal ON/OFF
input int                   InpUtcOffsetHours     = 7;                    // Zona Waktu Jadwal (7 = WIB, 8 = WITA)
input string                InpScheduleStart      = "07:00";              // Jam Mulai (HH:MM)
input string                InpScheduleEnd        = "19:00";              // Jam Selesai (HH:MM)

//--- 3. Modul 01: EMA Scalper (TP 2p, Layer-3 TP 10p, TP +10000 / Cut -1000 / Cut Sisi -100)
input group "=== 3. MODUL 01: EMA SCALPER ==="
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

//--- 4. Modul 02: Grid Limit Scalper (Dual-Side BUY/SELL LIMIT + Auto-Trim + Cut Sisi + Hard SL + Basket TP)
input group "=== 4. MODUL 02: GRID LIMIT SCALPER ==="
input double InpGlBaseLot           = 0.03;  // Lot per Grid Limit Level
input double InpGlGridStepUSD       = 1.00;  // Jarak Grid Limit (satuan harga Gold, misal 1.00)
input double InpGlTakeProfitUSD     = 1.00;  // Take Profit per Level (satuan harga Gold)
input double InpGlStopLossUSD       = 25.0;  // Hard SL Jauh per Tiket di Broker (USD, 0 = OFF)
input int    InpGlPendingLevels     = 6;     // Jumlah Antrean Pending Limit per Sisi
input int    InpGlMaxOpenPerSide    = 14;    // Maksimal Posisi Aktif per Sisi
input bool   InpGlAutoTrim          = true;  // Aktifkan Auto-Trim (Potong Layer Terjauh)
input int    InpGlAutoTrimMinLayers = 6;     // Mulai Auto-Trim jika Layer >=
input double InpGlAutoTrimBufferUSC = 1.0;   // Buffer Profit Surplus Auto-Trim (USC)
input double InpGlSideCutLossUSC    = 500.0; // Cut Loss Per Sisi (tutup sisi minus saja, 0 = OFF)
input double InpGlSideBasketTpUSC   = 10.0;  // Basket TP Per Sisi saat >=2 Layer Net Profit (0 = OFF)
input int    InpGlCutCooldownSec    = 15;    // Jeda Detik Sisi yang Kena Cut Loss Sebelum Pasang Limit Baru

//--- 5. Modul 03: PSAR Trend Pro (Parabolic SAR + Ide A Flip / Ide B Re-Entry / Ide C HTF + EMA 21 + Volume)
input group "=== 5. MODUL 03: PSAR TREND PRO ==="
input double InpPsBaseLot           = 0.02;  // Lot per Entry (Tanpa Martingale)
input int    InpPsTfMin             = 5;     // Timeframe Eksekusi PSAR (1, 5, 15, 30, 60)
input double InpPsStep              = 0.02;  // Parabolic SAR Step (0.02 standar, 0.01 lebih kalem di Gold)
input double InpPsMax               = 0.20;  // Parabolic SAR Maximum (default 0.20)
input bool   InpPsFreshFlipOnly     = true;  // Ide A: Hanya Awal Flip PSAR (OFF = Ide B boleh Re-Entry setelah TP)
input bool   InpPsUseHtf            = false; // Ide C: Wajib Searah PSAR Timeframe Besar (Anti-Sideways)
input int    InpPsHtfMin            = 15;    // Timeframe Bias Besar untuk Ide C (15=M15, 60=H1)
input bool   InpPsUseEma            = true;  // Opsi Filter Tren EMA (ON = searah EMA; OFF = abaikan EMA)
input int    InpPsEmaPeriod         = 21;    // Periode EMA Tren (default 21, bebas ganti)
input bool   InpPsUseVol            = false; // Opsi Filter Volume (ON = wajib candle searah + volume kuat)
input double InpPsVolMult           = 1.0;   // Kekuatan Volume Min jika Filter Volume ON (0 = Vol>Prev, 1.0 = >=Avg)
input bool   InpPsUsePsarTrail      = true;  // SL & Trailing Otomatis Mengikuti Titik PSAR
input double InpPsBufferPips        = 3.0;   // Buffer Aman di Luar Titik PSAR (Pips)
input double InpPsTpPips            = 30.0;  // Take Profit per Posisi (Pips, 0 = full lari ikut PSAR Trail)
input double InpPsSlPips            = 20.0;  // Batas Max SL / Hard SL Pips (0 = murni jarak titik PSAR)
input double InpPsBeTriggerPips     = 8.0;   // Auto Breakeven saat Profit >= X Pips (0 = OFF)
input bool   InpPsCloseOnFlip       = true;  // Auto-Close Posisi saat Titik PSAR Berbalik Arah
input double InpPsMaxDistEmaPips    = 0.0;   // Anti Pucuk: Tolak Entry jika Jarak ke EMA > X Pips (0 = OFF)
input int    InpPsMaxOpenPerSide    = 1;     // Maksimal Posisi Searah (1 = single rapi, 2 = pyramid saat profit)
input int    InpPsCooldownSec       = 10;    // Jeda Detik Antar Entry Baru

//--- 6. Modul 04: Gilingan Recovery (RSI 3 [49/51] + Layer 0.55 USD + Cut Loss Reopen Lot Sama + TP/SL+ Post-Recovery)
input group "=== 6. MODUL 04: GILINGAN RECOVERY ==="
input double InpGrBaseLot           = 0.02;  // Lot Awal Layer 1
input int    InpGrTfMin             = 1;     // Timeframe RSI (1=M1, 5=M5, 15=M15)
input int    InpGrRsiPeriod         = 3;     // Periode RSI (default 3)
input double InpGrRsiBuyLevel       = 51.0;  // Level RSI BUY (RSI >= 51 -> BUY)
input double InpGrRsiSellLevel      = 49.0;  // Level RSI SELL (RSI <= 49 -> SELL)
input double InpGrLayerStepUSD      = 0.55;  // Jarak Antar Layer (0.55 USD = 55 poin Gold / 550 pts 3-digit)
input double InpGrLotMultiplier     = 1.0;   // Pengali Lot Layer (1.0 = Lot Tetap, >1.0 = Martingale)
input int    InpGrMaxLayers         = 5;     // Maksimal Layer Menggiling Sebelum Cut Loss
input double InpGrMaxLot            = 1.00;  // Batas Aman Maksimal Lot (termasuk Lot Reopen Jumlah 5 Layer)
input double InpGrCutLossStepUSD    = 1.10;  // Cut Loss Jarak setelah Max Layer (USD, 0 = OFF)
input double InpGrCutLossMoney      = 0.0;   // Cut Loss Uang Floating Minus (0 = OFF)
input bool   InpGrReopenSameTotal   = true;  // ON = Reopen pakai TOTAL Lot Cut Loss | OFF = Lot Layer Terakhir
input double InpGrRecTriggerPips    = 6.0;   // Trigger Muncul TP & SL+ di Atas BEP+Hutang (Pips)
input double InpGrTpPips            = 10.0;  // Target TP Bersih di Atas BEP Recovery (Pips, 0 = Full Trail SL+)
input double InpGrSlPlusLockPips    = 2.0;   // Kunci SL+ Minimal di Atas BEP Recovery (Pips)
input double InpGrSlPlusTrailPips   = 4.0;   // Jarak Trailing SL+ Mengikuti Harga (Pips, 0 = OFF)
input int    InpGrCooldownSec       = 3;     // Jeda Detik Setelah Profit (Cut Loss tetap Reopen Instan)
input bool   InpGrUseRecEma         = true;  // Opsi Pengaman #1: Filter Tren EMA saat Recovery (ON/OFF)
input int    InpGrRecEmaPeriod      = 21;    // Periode EMA Khusus Recovery (default 21)
input bool   InpGrUseRecStep        = true;  // Opsi Pengaman #2: Lebarkan Jarak Layer saat Recovery (ON/OFF)
input double InpGrRecStepUSD        = 1.00;  // Jarak Layer Khusus Fase Recovery (USD, default 1.00)
input bool   InpGrUseRsiZoneCap     = true;  // Opsi Pengaman #3: Batas Jenuh Anti-Pucuk/Dasar RSI (ON/OFF)
input double InpGrRsiBuyMax         = 85.0;  // Batas Atas BUY Anti-Pucuk (RSI > 85 tahan dulu!)
input double InpGrRsiSellMin        = 15.0;  // Batas Bawah SELL Anti-Dasar (RSI < 15 tahan dulu!)
input double InpGrBasketTpMoney     = 0.0;   // Opsional Basket TP Uang di Atas Hutang (0 = OFF, misal 10000 IDR)
input bool   InpGrUseMomRide        = true;  // Booster #4: Momentum Rider (Tahan TP saat Candle Ngebut -> Snap-TP saat Balik)
input double InpGrVelPips10s        = 4.0;   // Kecepatan Candle Ngebut (Pips per 10 detik, default 4.0p = 0.40 USD)
input double InpGrRevSnapPips       = 3.0;   // Jarak Pantulan Balik dari Puncak untuk Snap-TP Instan (default 3.0p)
input bool   InpGrUsePartialRecLock = true;  // Pengaman #5: Kunci Cicil SL+ & Trailing saat Profit >= X% Hutang Recovery
input double InpGrPartialTrigPct    = 50.0;  // Trigger Kunci Cicil Recovery (% dari Total Hutang, default 50% = 1/2)
input double InpGrPartialLockPct    = 35.0;  // Minimal Profit Hutang yang Dikunci SL+ Saat Cicil (default 35%)
input bool   InpGrUseRecLayerCap    = true;  // Pengaman #6: Anti-Ledakan Lot Recovery (Batasi Layer + Perkecil Lot Saat Cicil)
input int    InpGrMaxRecLayers      = 2;     // Maksimal Layer Khusus Fase Recovery (default 2 layer)
input bool   InpGrUseAntiPingPong   = true;  // Pengaman #7: Anti-Ping-Pong (Jeda Wajib Setelah Cut Loss + Pause Badai)
input int    InpGrCutCooldownSec    = 90;    // Jeda Detik Wajib Setelah Cut Loss Sebelum Reopen (default 90 dtk)
input int    InpGrMaxConsecCut      = 2;     // Maksimal Cut Loss Beruntun Sebelum Pause Panjang (default 2 kali)
input int    InpGrWhipsawPauseMin   = 15;    // Durasi Pause Panjang Saat Badai Ping-Pong (menit, default 15 mnt)
input bool   InpGrUsePipsPartial    = true;  // Pengaman #8A: Cicil SL+ Berbasis Pips Pasti saat Recovery (Anti MFE Hangus)
input double InpGrPipsPartialTrig   = 15.0;  // Trigger Profit Pips di Atas BEP Posisi saat Recovery (XAU: 15p | BTC: 120p)
input bool   InpGrUseDebtReset      = true;  // Pengaman #8B: Stop Balas Dendam (Reset Hutang & Kembali ke Base Lot)
input int    InpGrMaxRecCutCycles   = 4;     // Maksimal Total Cut Loss dlm 1 Siklus Hutang Sebelum Reset (default 4 kali)

//--- Global Objects & State
CTrade                g_trade;
CModEmaScalper        g_modEma;
CModGridLimit         g_modGridLimit;
CModPsarTrend         g_modPsarTrend;
CModGilinganRecovery  g_modGilingRec;

ZSXRemoteConfig  g_cfg;
ZSXTelemetry     g_tel;

ENUM_ZSX_MODULE  g_activeModule          = MOD_GRID_LIMIT;
ENUM_ZSX_STATE   g_state                 = STATE_RUNNING;
string           g_stateReason           = "";
bool             g_equityGuardTriggered  = false;
long             g_lastAckCommandId      = 0;
double           g_trimProfitPool        = 0.0;
string           g_gvModuleKey           = "";
string           g_gvTargetDayKey        = "";
string           g_gvTargetValKey        = "";
string           g_gvLossDayKey          = "";
string           g_gvLossPctKey          = "";
string           g_gvSymBaseKey          = "";
string           g_gvSymCumKey           = "";
string           g_gvSymPeakKey          = "";
int              g_dailyTargetReachedDay = 0;   // YYYYMMDD lokal saat target harian tercapai
double           g_dailyTargetHitAmount  = 0.0; // Nilai target saat tercapai (reset jika user menaikkan target)
int              g_dailyLossReachedDay   = 0;   // YYYYMMDD lokal saat batas rugi harian tercapai
double           g_dailyLossHitPct       = 0.0; // Persentase batas rugi saat tercapai
double           g_symBaseBalance        = 0.0; // Saldo dasar per-pair untuk hitung Peak-Equity DD terisolasi
double           g_symCumRealized        = 0.0; // Akumulasi realized P/L pair ini (tangkap death spiral realized!)
double           g_symPeakNetEq          = 0.0; // Puncak equity virtual pair ini
double           g_lastSavedSymPeak      = 0.0;

//+------------------------------------------------------------------+
//| Simpan & Reset pelacak Peak-Equity per pair                      |
//+------------------------------------------------------------------+
void PersistSymbolPeakTracking()
{
   if(MQLInfoInteger(MQL_TESTER))
      return;
   if(g_gvSymBaseKey != "") GlobalVariableSet(g_gvSymBaseKey, g_symBaseBalance);
   if(g_gvSymCumKey  != "") GlobalVariableSet(g_gvSymCumKey,  g_symCumRealized);
   if(g_gvSymPeakKey != "") GlobalVariableSet(g_gvSymPeakKey, g_symPeakNetEq);
   g_lastSavedSymPeak = g_symPeakNetEq;
}

void ResetSymbolPeakTracking()
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   g_symBaseBalance   = (bal > 0.0) ? bal : 0.0;
   g_symCumRealized   = 0.0;
   g_symPeakNetEq     = g_symBaseBalance;
   g_lastSavedSymPeak = g_symPeakNetEq;
   PersistSymbolPeakTracking();
}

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
   g_cfg.dailyLossEnabled    = InpDailyLossEnabled;
   g_cfg.dailyLossPct        = InpDailyLossPct;
   g_cfg.usePeakEquityDD     = InpUsePeakEquityDD;

   g_cfg.schedule.enabled        = InpScheduleEnabled;
   g_cfg.schedule.utcOffsetHours = InpUtcOffsetHours;
   g_cfg.schedule.startHour      = 7;
   g_cfg.schedule.startMinute    = 0;
   g_cfg.schedule.endHour        = 19;
   g_cfg.schedule.endMinute      = 0;
   ZSX_ParseHHMM(InpScheduleStart, g_cfg.schedule.startHour, g_cfg.schedule.startMinute);
   ZSX_ParseHHMM(InpScheduleEnd,   g_cfg.schedule.endHour,   g_cfg.schedule.endMinute);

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

   g_cfg.psarTrend.baseLot            = InpPsBaseLot;
   g_cfg.psarTrend.timeframeMinutes   = InpPsTfMin;
   g_cfg.psarTrend.psarStep           = InpPsStep;
   g_cfg.psarTrend.psarMax            = InpPsMax;
   g_cfg.psarTrend.freshFlipOnly      = InpPsFreshFlipOnly;
   g_cfg.psarTrend.useHtfPsar         = InpPsUseHtf;
   g_cfg.psarTrend.htfMinutes         = InpPsHtfMin;
   g_cfg.psarTrend.useEmaFilter       = InpPsUseEma;
   g_cfg.psarTrend.emaPeriod          = InpPsEmaPeriod;
   g_cfg.psarTrend.useVolFilter       = InpPsUseVol;
   g_cfg.psarTrend.volMultiplier      = InpPsVolMult;
   g_cfg.psarTrend.usePsarTrail       = InpPsUsePsarTrail;
   g_cfg.psarTrend.psarBufferPips     = InpPsBufferPips;
   g_cfg.psarTrend.tpPips             = InpPsTpPips;
   g_cfg.psarTrend.slPips             = InpPsSlPips;
   g_cfg.psarTrend.beTriggerPips      = InpPsBeTriggerPips;
   g_cfg.psarTrend.closeOnPsarFlip    = InpPsCloseOnFlip;
   g_cfg.psarTrend.maxDistFromEmaPips = InpPsMaxDistEmaPips;
   g_cfg.psarTrend.maxOpenPerSide     = InpPsMaxOpenPerSide;
   g_cfg.psarTrend.cooldownSec        = InpPsCooldownSec;

   g_cfg.gilingRec.baseLot              = InpGrBaseLot;
   g_cfg.gilingRec.timeframeMinutes     = InpGrTfMin;
   g_cfg.gilingRec.rsiPeriod            = InpGrRsiPeriod;
   g_cfg.gilingRec.rsiBuyLevel          = InpGrRsiBuyLevel;
   g_cfg.gilingRec.rsiSellLevel         = InpGrRsiSellLevel;
   g_cfg.gilingRec.layerStepUSD         = InpGrLayerStepUSD;
   g_cfg.gilingRec.lotMultiplier        = InpGrLotMultiplier;
   g_cfg.gilingRec.maxLayers            = InpGrMaxLayers;
   g_cfg.gilingRec.maxLot               = InpGrMaxLot;
   g_cfg.gilingRec.cutLossStepUSD       = InpGrCutLossStepUSD;
   g_cfg.gilingRec.cutLossMoney         = InpGrCutLossMoney;
   g_cfg.gilingRec.reopenSameTotalLot   = InpGrReopenSameTotal;
   g_cfg.gilingRec.recoveryTriggerPips  = InpGrRecTriggerPips;
   g_cfg.gilingRec.tpPips               = InpGrTpPips;
   g_cfg.gilingRec.slPlusLockPips       = InpGrSlPlusLockPips;
   g_cfg.gilingRec.slPlusTrailPips      = InpGrSlPlusTrailPips;
   g_cfg.gilingRec.cooldownSec          = InpGrCooldownSec;
   g_cfg.gilingRec.useRecoveryEmaFilter = InpGrUseRecEma;
   g_cfg.gilingRec.recoveryEmaPeriod    = InpGrRecEmaPeriod;
   g_cfg.gilingRec.useRecoveryStep      = InpGrUseRecStep;
   g_cfg.gilingRec.recoveryStepUSD      = InpGrRecStepUSD;
   g_cfg.gilingRec.useRsiZoneCap        = InpGrUseRsiZoneCap;
   g_cfg.gilingRec.rsiBuyMax            = InpGrRsiBuyMax;
   g_cfg.gilingRec.rsiSellMin           = InpGrRsiSellMin;
   g_cfg.gilingRec.basketTpMoney        = InpGrBasketTpMoney;
   g_cfg.gilingRec.useMomentumRide      = InpGrUseMomRide;
   g_cfg.gilingRec.velocityPips10s      = InpGrVelPips10s;
   g_cfg.gilingRec.reversalSnapPips     = InpGrRevSnapPips;
   g_cfg.gilingRec.usePartialRecLock    = InpGrUsePartialRecLock;
   g_cfg.gilingRec.partialRecTriggerPct = InpGrPartialTrigPct;
   g_cfg.gilingRec.partialRecLockPct    = InpGrPartialLockPct;
   g_cfg.gilingRec.useRecoveryLayerCap  = InpGrUseRecLayerCap;
   g_cfg.gilingRec.maxRecoveryLayers    = InpGrMaxRecLayers;
   g_cfg.gilingRec.useAntiPingPong      = InpGrUseAntiPingPong;
   g_cfg.gilingRec.cutLossCooldownSec   = InpGrCutCooldownSec;
   g_cfg.gilingRec.maxConsecCutLoss     = InpGrMaxConsecCut;
   g_cfg.gilingRec.whipsawPauseMin      = InpGrWhipsawPauseMin;
   g_cfg.gilingRec.usePipsPartialLock   = InpGrUsePipsPartial;
   g_cfg.gilingRec.pipsPartialTrigger   = InpGrPipsPartialTrig;
   g_cfg.gilingRec.useDebtResetGuard    = InpGrUseDebtReset;
   g_cfg.gilingRec.maxRecoveryCutCycles = InpGrMaxRecCutCycles;

   // Pengaman otomatis saat dipasang di chart BTCUSD (Strategy Tester / sebelum sync Web Dashboard):
   // Skala 1 Pip BTC = 1.00 USD agar tidak memakai jarak Gold 0.55 USD atau max spread 400 pts!
   if(InpAutoBtcPreset && ZSX_IsBtcSymbol(_Symbol))
   {
      g_cfg.targetModule              = MOD_GILINGAN_RECOVERY;
      g_cfg.maxSpreadPoints           = 6000.0;

      g_cfg.ema.baseLot               = 0.01;
      g_cfg.ema.timeframeMinutes      = 5;
      g_cfg.ema.tpPips                = 50.0;
      g_cfg.ema.layer3TpPips          = 120.0;
      g_cfg.ema.layerStepPips         = 120.0;
      g_cfg.ema.maxOpenPerSide        = 8;

      g_cfg.gridLimit.baseLot         = 0.01;
      g_cfg.gridLimit.gridStepUSD     = 100.0;
      g_cfg.gridLimit.takeProfitUSD   = 100.0;
      g_cfg.gridLimit.stopLossUSD     = 2500.0;
      g_cfg.gridLimit.pendingLevels   = 5;
      g_cfg.gridLimit.maxOpenPerSide  = 12;

      g_cfg.psarTrend.baseLot         = 0.01;
      g_cfg.psarTrend.psarBufferPips  = 30.0;
      g_cfg.psarTrend.tpPips          = 300.0;
      g_cfg.psarTrend.slPips          = 200.0;
      g_cfg.psarTrend.beTriggerPips   = 80.0;

      g_cfg.gilingRec.baseLot             = 0.01;
      g_cfg.gilingRec.layerStepUSD        = 60.0;
      g_cfg.gilingRec.cutLossStepUSD      = 120.0;
      g_cfg.gilingRec.recoveryTriggerPips = 60.0;
      g_cfg.gilingRec.tpPips              = 120.0;
      g_cfg.gilingRec.slPlusLockPips      = 25.0;
      g_cfg.gilingRec.slPlusTrailPips     = 45.0;
      g_cfg.gilingRec.recoveryStepUSD     = 120.0;
      g_cfg.gilingRec.velocityPips10s     = 45.0;
      g_cfg.gilingRec.reversalSnapPips    = 30.0;
      g_cfg.gilingRec.pipsPartialTrigger  = 120.0;
   }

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

   if(g_symBaseBalance <= 0.0 && bal > 0.0)
   {
      g_symBaseBalance   = bal;
      g_symPeakNetEq     = bal;
      g_lastSavedSymPeak = bal;
   }

   double symVirtEq = g_symBaseBalance + g_symCumRealized + fltPL;
   if(symVirtEq > g_symPeakNetEq)
   {
      g_symPeakNetEq = symVirtEq;
      if(!MQLInfoInteger(MQL_TESTER) && g_symPeakNetEq >= g_lastSavedSymPeak + 1.0)
         PersistSymbolPeakTracking();
   }

   double floatDD = (bal > 0.0 && fltPL < 0.0) ? (-fltPL / bal * 100.0) : 0.0;
   double peakDD  = (g_symPeakNetEq > 0.0 && symVirtEq < g_symPeakNetEq)
                    ? ((g_symPeakNetEq - symVirtEq) / g_symPeakNetEq * 100.0)
                    : 0.0;
   double dd      = g_cfg.usePeakEquityDD ? MathMax(floatDD, peakDD) : floatDD;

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
      int delOrd = ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      int clsPos = ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
      g_trimProfitPool = 0.0;
      g_modGilingRec.ResetRecoveryState();
      g_cfg.power      = false;
      g_cfg.stopMode   = STOP_HARD_LOCK;
      g_state          = STATE_HARD_LOCK;
      g_stateReason    = "Emergency Close All dari Dashboard";
      PrintFormat("[ZS-X CMD] CLOSE_ALL dieksekusi: %d pending dihapus, %d posisi ditutup.", delOrd, clsPos);
   }
   else if(g_cfg.pendingCommandType == "RESET_GUARD")
   {
      g_equityGuardTriggered = false;
      g_dailyLossReachedDay  = 0;
      g_dailyLossHitPct      = 0.0;
      if(!MQLInfoInteger(MQL_TESTER))
      {
         GlobalVariableDel(g_gvLossDayKey);
         GlobalVariableDel(g_gvLossPctKey);
      }
      ResetSymbolPeakTracking();
      g_modGilingRec.ResetRecoveryState();
      g_stateReason          = "Equity Guard, Peak DD, Daily Loss & Recovery di-reset";
      Print("[ZS-X CMD] Equity Guard, Peak DD, Daily Loss & Recovery State di-reset dari Dashboard.");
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
   if(g_activeModule == MOD_PSAR_TREND)
      extraMod = g_modPsarTrend.GetHudLine();
   else if(g_activeModule == MOD_GILINGAN_RECOVERY)
      extraMod = g_modGilingRec.GetHudLine();
   ZSX_UpdateHud(g_tel, g_cfg, extraMod);
}

//+------------------------------------------------------------------+
//| Eksekusi modul yang aktif                                        |
//+------------------------------------------------------------------+
void ExecuteActiveModule(const bool manageOnly, const bool spreadOk)
{
   if(g_activeModule == MOD_EMA_SCALPER)
      g_modEma.OnTick(g_trade, g_cfg.ema, manageOnly, spreadOk);
   else if(g_activeModule == MOD_GRID_LIMIT)
      g_modGridLimit.OnTick(g_trade, g_cfg.gridLimit, manageOnly, spreadOk, g_trimProfitPool);
   else if(g_activeModule == MOD_PSAR_TREND)
      g_modPsarTrend.OnTick(g_trade, g_cfg.psarTrend, manageOnly, spreadOk);
   else if(g_activeModule == MOD_GILINGAN_RECOVERY)
      g_modGilingRec.OnTick(g_trade, g_cfg.gilingRec, manageOnly, spreadOk);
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
   int devPts = ZSX_IsBtcSymbol(_Symbol) ? MathMax(InpSlippagePoints, 300) : InpSlippagePoints;
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(devPts);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   LoadDefaultConfigFromInputs();
   CleanupLegacyChartObjects();

   string gvPrefix   = StringFormat("ZSX_%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvModuleKey     = "ZSX_MOD_" + StringFormat("%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvTargetDayKey  = gvPrefix + "_TGTDAY";
   g_gvTargetValKey  = gvPrefix + "_TGTVAL";
   g_gvLossDayKey    = gvPrefix + "_LOSSDAY";
   g_gvLossPctKey    = gvPrefix + "_LOSSPCT";
   g_gvSymBaseKey    = gvPrefix + "_SYMBASE";
   g_gvSymCumKey     = gvPrefix + "_SYMCUM";
   g_gvSymPeakKey    = gvPrefix + "_SYMPEAK";

   // Pulihkan modul terakhir (fallback ke g_cfg.targetModule jika belum tersimpan / modul lama dihapus)
   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvModuleKey))
   {
      int savedMod = (int)GlobalVariableGet(g_gvModuleKey);
      if(savedMod == (int)MOD_EMA_SCALPER ||
         savedMod == (int)MOD_GRID_LIMIT ||
         savedMod == (int)MOD_PSAR_TREND ||
         savedMod == (int)MOD_GILINGAN_RECOVERY)
      {
         g_activeModule     = (ENUM_ZSX_MODULE)savedMod;
         g_cfg.targetModule = g_activeModule;
      }
      else
      {
         g_activeModule = g_cfg.targetModule;
         GlobalVariableSet(g_gvModuleKey, (double)g_activeModule);
      }
   }
   else
   {
      g_activeModule = g_cfg.targetModule;
   }

   // Pulihkan latch target harian & batas rugi harian jika MT5 restart di hari yang sama
   g_dailyTargetReachedDay = 0;
   g_dailyTargetHitAmount  = 0.0;
   g_dailyLossReachedDay   = 0;
   g_dailyLossHitPct       = 0.0;
   double initBal          = AccountInfoDouble(ACCOUNT_BALANCE);
   g_symBaseBalance        = (initBal > 0.0) ? initBal : 0.0;
   g_symCumRealized        = 0.0;
   g_symPeakNetEq          = g_symBaseBalance;
   g_lastSavedSymPeak      = g_symPeakNetEq;

   if(!MQLInfoInteger(MQL_TESTER))
   {
      if(GlobalVariableCheck(g_gvTargetDayKey))
      {
         g_dailyTargetReachedDay = (int)GlobalVariableGet(g_gvTargetDayKey);
         if(GlobalVariableCheck(g_gvTargetValKey))
            g_dailyTargetHitAmount = GlobalVariableGet(g_gvTargetValKey);
      }
      if(GlobalVariableCheck(g_gvLossDayKey))
      {
         g_dailyLossReachedDay = (int)GlobalVariableGet(g_gvLossDayKey);
         if(GlobalVariableCheck(g_gvLossPctKey))
            g_dailyLossHitPct = GlobalVariableGet(g_gvLossPctKey);
      }
      if(GlobalVariableCheck(g_gvSymBaseKey) && GlobalVariableGet(g_gvSymBaseKey) > 0.0)
      {
         g_symBaseBalance = GlobalVariableGet(g_gvSymBaseKey);
         if(GlobalVariableCheck(g_gvSymCumKey))  g_symCumRealized = GlobalVariableGet(g_gvSymCumKey);
         if(GlobalVariableCheck(g_gvSymPeakKey)) g_symPeakNetEq   = MathMax(g_symBaseBalance, GlobalVariableGet(g_gvSymPeakKey));
         g_lastSavedSymPeak = g_symPeakNetEq;
      }
      else if(g_symBaseBalance > 0.0)
      {
         PersistSymbolPeakTracking();
      }
   }

   g_modEma.Init(_Symbol, InpMagicNumber);
   g_modGridLimit.Init(_Symbol, InpMagicNumber);
   g_modPsarTrend.Init(_Symbol, InpMagicNumber);
   g_modGilingRec.Init(_Symbol, InpMagicNumber);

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
   PrintFormat("[ZS-X] Master EA v4.30 (Multi-Pair Anti-MC) aktif pada %s (1p=%.2f) | Modul: %s | Magic: %I64d",
               _Symbol, ZSX_PipSize(_Symbol), ModuleToLabel(g_activeModule), InpMagicNumber);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Deinisialisasi EA                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_modEma.Deinit();
   g_modPsarTrend.Deinit();
   g_modGilingRec.Deinit();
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
//| Event transaksi: Auto-Trim Modul 02 & Recovery Modul 04          |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;

   if(!HistoryDealSelect(trans.deal))
      return;

   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber) return;

   ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

   double netProfit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
                      HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                      HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double dealVol   = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   int    remOpen   = ZSX_CountTotalPositions(_Symbol, InpMagicNumber);

   // Akumulasi Realized P/L khusus pair ini agar Peak-Equity DD menangkap death spiral realized loss!
   g_symCumRealized += netProfit;
   double symEqNow = g_symBaseBalance + g_symCumRealized;
   if(symEqNow > g_symPeakNetEq)
      g_symPeakNetEq = symEqNow;
   PersistSymbolPeakTracking();

   if(g_activeModule == MOD_GRID_LIMIT && g_cfg.gridLimit.autoTrimEnabled)
   {
      if(netProfit > 0.0 && remOpen > 0)
         g_trimProfitPool += netProfit;
   }
   else if(g_activeModule == MOD_GILINGAN_RECOVERY)
   {
      bool locked = (!g_cfg.power && g_cfg.stopMode == STOP_HARD_LOCK) ||
                    g_equityGuardTriggered ||
                    (g_state == STATE_TARGET_HIT) ||
                    (g_state == STATE_DAILY_LOSS);
      g_modGilingRec.OnDealClosed(netProfit, dealVol, remOpen, g_cfg.gilingRec, !locked);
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

   // 1. PRIORITAS TERTINGGI: Equity Guard (Max Drawdown Protection — Float / Peak-Equity)
   if(g_cfg.equityGuardEnabled && !g_equityGuardTriggered &&
      g_cfg.equityGuardMaxDDPct > 0.0 && g_tel.drawdownPct >= g_cfg.equityGuardMaxDDPct)
   {
      g_equityGuardTriggered = true;
      g_state                = STATE_EQUITY_GUARD;
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(g_cfg.equityGuardAction == GUARD_CLOSE_AND_LOCK)
      {
         ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
         g_trimProfitPool = 0.0;
         g_modGilingRec.ResetRecoveryState();
         g_stateReason = StringFormat("Max DD %.2f%% (%s) tercapai -> Close All & Lock",
                                      g_tel.drawdownPct, g_cfg.usePeakEquityDD ? "PeakEq" : "Float");
      }
      else
      {
         g_stateReason = StringFormat("Max DD %.2f%% (%s) tercapai -> Kunci Penuh",
                                      g_tel.drawdownPct, g_cfg.usePeakEquityDD ? "PeakEq" : "Float");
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

   int todayKey = GetLocalDayKey(g_cfg.schedule.utcOffsetHours);

   // 1.5. BATAS RUGI HARIAN (MAX DAILY LOSS: REALIZED + FLOATING) -> STOP & RESET HUTANG SAMPAI BESOK!
   if(!g_cfg.dailyLossEnabled || g_cfg.dailyLossPct <= 0.0)
   {
      if(g_dailyLossReachedDay != 0)
      {
         g_dailyLossReachedDay = 0;
         g_dailyLossHitPct     = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvLossDayKey); GlobalVariableDel(g_gvLossPctKey); }
      }
   }
   else
   {
      // Reset otomatis saat berganti hari atau jika user sengaja melonggarkan batas rugi hari ini
      if(g_dailyLossReachedDay != 0 && g_dailyLossReachedDay != todayKey)
      {
         g_dailyLossReachedDay = 0;
         g_dailyLossHitPct     = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvLossDayKey); GlobalVariableDel(g_gvLossPctKey); }
      }
      if(g_dailyLossReachedDay == todayKey && g_cfg.dailyLossPct > g_dailyLossHitPct + 1e-6)
      {
         g_dailyLossReachedDay = 0;
         g_dailyLossHitPct     = 0.0;
         if(!MQLInfoInteger(MQL_TESTER)) { GlobalVariableDel(g_gvLossDayKey); GlobalVariableDel(g_gvLossPctKey); }
      }

      double dayStartBal = MathMax(1.0, g_tel.balance - g_tel.todayProfit);
      double lossLimit   = dayStartBal * (g_cfg.dailyLossPct / 100.0);
      double todayNetPL  = g_tel.todayProfit + g_tel.floatingPL;

      if(todayNetPL <= -lossLimit && g_dailyLossReachedDay != todayKey)
      {
         g_dailyLossReachedDay = todayKey;
         g_dailyLossHitPct     = g_cfg.dailyLossPct;
         g_trimProfitPool      = 0.0;
         g_modGilingRec.ResetRecoveryState();
         if(!MQLInfoInteger(MQL_TESTER))
         {
            GlobalVariableSet(g_gvLossDayKey, (double)g_dailyLossReachedDay);
            GlobalVariableSet(g_gvLossPctKey, g_dailyLossHitPct);
         }
         PrintFormat("[ZS-X DAILY LOSS GUARD] Rugi hari ini %.2f <= -%.1f%% (-%.2f dari saldo awal %.2f) -> Close All, Reset Hutang & Stop sampai besok!",
                     todayNetPL, g_cfg.dailyLossPct, lossLimit, dayStartBal);
      }

      if(g_dailyLossReachedDay == todayKey)
      {
         g_state = STATE_DAILY_LOSS;
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_trimProfitPool = 0.0;
            g_modGilingRec.ResetRecoveryState();
            RefreshTelemetry();
         }
         g_stateReason = StringFormat("Batas Rugi Harian -%.1f%% tercapai -> Stop besok (Net %.2f)",
                                      g_cfg.dailyLossPct, g_tel.todayProfit);
         RenderHud();
         return;
      }
   }

   // 2. TARGET PROFIT HARIAN -> OTOMATIS CLOSE SEMUA LAYER & PENDING (BERAPAPUN HASIL AKHIRNYA)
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
         g_state = STATE_TARGET_HIT;
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_trimProfitPool = 0.0;
            g_modGilingRec.ResetRecoveryState();
            RefreshTelemetry();
         }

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

      RenderHud();
      return;
   }

   // 6. MODE NORMAL (ONLINE & AKTIF)
   g_state = STATE_RUNNING;
   ExecuteActiveModule(false, spreadOk);
   if(!spreadOk)
      g_stateReason = StringFormat("Menunggu spread turun (%.1f > %.0f)", g_tel.spreadPoints, g_cfg.maxSpreadPoints);
   else
      g_stateReason = "Berjalan normal";
   RenderHud();
}
//+------------------------------------------------------------------+
