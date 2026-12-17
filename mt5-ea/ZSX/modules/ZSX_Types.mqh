//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

enum ENUM_ZSX_MODULE
{
   MOD_GRID_SCALPER = 0,  // 01: Grid Stop Scalper (Buy/Sell Stop 4-Layer 0.04->0.01)
   MOD_EMA_SCALPER  = 1,  // 02: EMA Scalper (1 EMA + TP 2p + L3 TP 10p + TP/SL Uang)
   MOD_SMART_GRID   = 2,  // 03: Smart Grid Basket (Mult 1.35 + Step 13p + Close Money + Auto-Lot)
   MOD_GRID_LIMIT   = 3,  // 04: Grid Limit Scalper (Dual-Side Pending Limit + Auto-Trim)
   MOD_VWAP_SCALP   = 4,  // 05: Gold VWAP Scalp M5 (HTF H1 + VWAP Band + RSI + 2 TP + Trail)
   MOD_RSI_MARTI    = 5,  // 06: ZS-X RSI Marti (RSI Oversold/Overbought + Martingale + Basket TP)
   MOD_TEPOS        = 6,  // 07: ZS-X Tepos (Scalper Tipis Lot Flat / Bollinger Sideways)
   MOD_GILINGAN     = 7,  // 08: ZS-X Gilingan (Dual-Side Grinder Agresif + TP Cepat)
   MOD_BINGUNG      = 8   // 09: ZS-X Bingung (Hedging & Zone Recovery untuk Market Galau)
};

enum ENUM_ZSX_STOP_MODE
{
   STOP_SAFE      = 0,     // Mode Aman (Kawal TP hingga 0 posisi)
   STOP_HARD_LOCK = 1      // Kunci Penuh (Instan - hentikan semua)
};

enum ENUM_ZSX_STATE
{
   STATE_RUNNING         = 0,
   STATE_SAFE_STOP       = 1,
   STATE_HARD_LOCK       = 2,
   STATE_SWITCHING       = 3,
   STATE_STANDBY         = 4,
   STATE_TARGET_HIT      = 5,
   STATE_SCHEDULE_PAUSE  = 6,
   STATE_EQUITY_GUARD    = 7
};

enum ENUM_ZSX_GUARD_ACTION
{
   GUARD_CLOSE_AND_LOCK = 0, // Tutup semua posisi & kunci EA
   GUARD_HARD_LOCK_ONLY = 1  // Hapus pending & kunci tanpa close posisi
};

// Modul 01: Grid Stop Scalper (Buy Stop & Sell Stop bertingkat 0.04, 0.03, 0.02, 0.01)
struct ZSXGridParams
{
   double baseLot;           // Lot Layer 1 (default 0.04)
   double lotStep;           // Perubahan lot per layer (default -0.01 -> 0.04, 0.03, 0.02, 0.01)
   int    layersPerSide;     // Jumlah layer per sisi (default 4 -> 4 Buy Stop + 4 Sell Stop)
   double stepPips;          // Jarak antar layer dalam pips (default 10 pips = 1.00 Gold)
   double tpAfterLastPips;   // TP dalam pips setelah melewati layer terakhir (default 5 pips = 0.50 Gold)
   double slPips;            // SL dalam pips di belakang Layer 1 / harga awal (default 10 pips, 0 = OFF)
   int    cooldownSec;       // Jeda detik setelah siklus kena TP/SL sebelum pasang siklus baru
};

// Modul 02: EMA Scalper (1 EMA + TP 2p + Layer-3 TP 10p + TP +10000 / Cut -1000 / Cut Sisi -100)
struct ZSXEmaScalpParams
{
   double baseLot;           // Lot per entry (default 0.03)
   int    timeframeMinutes;  // Timeframe EMA: 1, 5, 15, 30, 60 (default 1 = M1)
   int    emaPeriod;         // Periode 1 EMA (default 50; Harga > EMA = BUY, Harga < EMA = SELL)
   double tpPips;            // Take Profit normal per posisi (default 2 pips = 0.20 Gold)
   double layer3TpPips;      // TP saat >= 3 layer terbuka, diukur dari entry Layer ke-3 (default 10 pips = 1.00 Gold, 0 = OFF)
   double layerStepPips;     // Jarak tambah layer jika posisi nyangkut (default 10 pips = 1.00 Gold)
   int    maxOpenPerSide;    // Maksimal layer aktif per sisi Buy / Sell (default 10)
   double maxSingleLoss;     // Cut Loss per sisi jika 1 entry terjauh/terbawah minus X (default 100 USC, 0 = OFF)
   double maxFloatingProfit; // Take Profit total semua posisi jika floating profit >= X (default 10000, 0 = OFF)
   double maxFloatingLoss;   // Cut Loss total gabungan semua posisi jika floating loss <= -X (default 1000, 0 = OFF)
   bool   basketExitEnabled; // Aktifkan Basket Exit saat 2 layer net profit (default true)
   double basketProfitUSC;   // Minimal net profit basket 2-layer untuk close serentak (default 0.50 USC)
   int    cooldownSec;       // Jeda detik setelah Cut Loss / Target Profit Total (default 5)
};

// Modul 03: Smart Grid Basket (Multiplier 1.35 + Grid Step 13 Pips + Basket Close Money + Auto-Compounding + Spread Filter)
struct ZSXSmartGridParams
{
   double baseLot;             // Lot awal dasar (default 0.01)
   double lotMultiplier;       // Pengali lot halus per layer (default 1.35 -> 0.01, 0.01, 0.02, 0.02, 0.03, 0.04)
   double gridStepPips;        // Jarak antar layer dalam pips (default 13 pips = 1.30 Gold)
   int    maxLayersPerSide;    // Maksimal layer per keranjang (default 12)
   double maxLot;              // Batas lot maksimal per order untuk keamanan (default 2.0)
   double basketTargetUSC;     // Basket Close by Money / Equity per keranjang (default +5.0 USC)
   double basketCutLossUSC;    // Opsional Cut Loss per keranjang dalam uang (default 0 = OFF)
   bool   autoCompoundEnabled; // Auto-Compounding konservatif berdasarkan saldo (default true)
   double balancePerStepUSC;   // Tambah +0.01 lot awal tiap kelipatan saldo X USC (default 1500 USC)
   double maxStartLot;         // Batas atas lot awal Auto-Compounding agar tetap 0.01-0.02 (default 0.02)
   double maxSpreadPoints;     // Filter Spread Maksimal khusus buka layer baru (default 350 pts)
   bool   dualSideEnabled;     // true = Keranjang BUY & SELL bersamaan | false = searah EMA 50 M5 saja
   int    cooldownSec;         // Jeda detik setelah keranjang close sebelum buka keranjang baru (default 3)
};

// Modul 04: Grid Limit Scalper (Dual-Side Pending Limit Grid + Auto-Trim + SL/Basket Proteksi)
struct ZSXGridLimitParams
{
   double baseLot;           // Lot per grid level (cth: 0.03)
   double gridStepUSD;       // Jarak antar grid dalam satuan harga chart (cth: 1.00)
   double takeProfitUSD;     // TP per level dalam satuan harga chart (cth: 1.00)
   double stopLossUSD;       // Hard SL jauh per tiket dalam satuan harga Gold (default 25.0, 0 = OFF)
   int    pendingLevels;     // Jumlah antrean pending per sisi (atas & bawah)
   int    maxOpenPerSide;    // Maksimal posisi aktif per sisi (Buy/Sell)
   bool   autoTrimEnabled;   // Aktifkan pemotong layer terjauh
   int    autoTrimMinLayers; // Mulai Auto-Trim jika layer >= angka ini
   double autoTrimBufferUSC; // Surplus profit tambahan sebelum memotong layer
   double sideCutLossUSC;    // Cut Loss per sisi jika total floating sisi tsb <= -X USC (default 500, 0 = OFF)
   double sideBasketTpUSC;   // Basket TP per sisi jika >=2 layer & net floating >= +X USC (default 10, 0 = OFF)
   int    cutCooldownSec;    // Jeda detik sisi yang kena Cut Loss sebelum pasang limit baru (default 15)
};

// Modul 05: Gold VWAP Scalp M5 (Konversi Ea_Super_cuan.txt: HTF H1 + VWAP Band + RSI + 2 TP)
struct ZSXVwapScalpParams
{
   bool   useRiskPercent;    // true = auto-lot dari Risk % Equity | false = pakai baseLot tetap
   double riskPct;           // Risk % per trade (default 0.75%)
   double baseLot;           // Lot tetap jika useRiskPercent = false (default 0.04)
   double maxLot;            // Batas lot maksimal total per sinyal (default 2.0)
   int    execTimeframeMin;  // Timeframe eksekusi (default 5 = M5)
   int    htfMinutes;        // Timeframe Bias HTF (default 60 = H1)
   int    htfEmaFast;        // HTF EMA Fast (default 21)
   int    htfEmaSlow;        // HTF EMA Slow (default 55)
   bool   useHtfBias;        // Wajib ikut bias HTF (default true)
   bool   useVwapZone;       // Wajib patuh VWAP ±1 SD zone (default true)
   int    vwapStartHourGMT;  // Jam mulai sesi VWAP GMT (default 7 = 07:00 GMT)
   int    vwapEndHourGMT;    // Jam selesai sesi VWAP GMT (default 20 = 20:00 GMT)
   int    rsiLength;         // RSI Length (default 14)
   double rsiBuyLevel;       // RSI Buy crossover >= (default 52)
   double rsiSellLevel;      // RSI Sell crossover <= (default 48)
   int    emaFast;           // M5 EMA Fast (default 9)
   int    emaSlow;           // M5 EMA Slow (default 21)
   bool   useEmaFilter;      // Wajib EMA M5 searah (default true)
   bool   useFvgFilter;      // Wajib FVG ekstra selektif (default false)
   int    atrLength;         // ATR Length (default 14)
   double slAtrMult;         // SL = ATR x (default 1.2)
   double tp1R;              // TP1 = SL x (default 1.0 — close 50% lot)
   double tp2R;              // TP2 = SL x (default 2.5 — close sisa 50% lot)
   bool   useTrailing;       // Trailing 0.5x ATR setelah TP1 (default true)
   bool   useSessionFilter;  // Filter sesi London+NY GMT (default true)
   int    sessStartHourGMT;  // Jam mulai sesi entry GMT (default 7)
   int    sessEndHourGMT;    // Jam selesai sesi entry GMT (default 20)
};

// Modul 06: ZS-X RSI MARTI (RSI Oversold/Overbought + Martingale Halus + Basket TP & Cut Sisi)
struct ZSXRsiMartiParams
{
   double baseLot;           // Lot Layer 1 (default 0.01)
   double lotMultiplier;     // Pengali lot Martingale halus (default 1.4)
   double maxLot;            // Batas maksimal lot per order (default 2.0)
   int    timeframeMinutes;  // Timeframe RSI: 1, 5, 15, 30, 60 (default 5 = M5)
   int    rsiPeriod;         // Periode RSI (default 14)
   double rsiOversold;       // Level BUY saat RSI <= (default 30)
   double rsiOverbought;     // Level SELL saat RSI >= (default 70)
   double stepPips;          // Jarak averaging Martingale (default 15 pips = 1.50 Gold)
   int    maxLayersPerSide;  // Maksimal layer aktif per sisi (default 8)
   double basketTpMoney;     // Basket TP per sisi dalam mata uang akun (default +5.0)
   double sideCutLossMoney;  // Cut Loss per sisi (0 = OFF, default 500.0)
   int    cooldownSec;       // Jeda detik setelah Basket TP / Cut Loss (default 10)
};

// Modul 07: ZS-X TEPOS (Scalper Tipis Lot Flat / Bollinger Sideways — Tanpa Martingale)
struct ZSXTeposParams
{
   double baseLot;           // Lot Flat tanpa martingale (default 0.02)
   int    timeframeMinutes;  // Timeframe Bollinger Bands (default 5 = M5)
   int    bbPeriod;          // Periode Bollinger Bands (default 20)
   double bbDeviation;       // Deviasi Bollinger Bands (default 2.0)
   double tpPips;            // Take Profit tipis cepat (default 8 pips = 0.80 Gold)
   double slPips;            // Hard Stop Loss ketat di broker (default 12 pips, 0 = OFF)
   double trailTriggerPips;  // Geser SL ke Breakeven saat profit >= X pips (default 5 pips, 0 = OFF)
   int    maxOpenPerSide;    // Maksimal posisi tipis terbuka per sisi (default 2)
   double minStepPips;       // Jarak minimal antar entry jika buka posisi ke-2 (default 10 pips)
   int    cooldownSec;       // Jeda detik antar entry baru (default 15)
};

// Modul 08: ZS-X GILINGAN (Dual-Side Grinder Agresif + TP Cepat Per Tiket + Basket TP & Cut Sisi)
struct ZSXGilinganParams
{
   double baseLot;           // Lot awal per sisi (default 0.01)
   double lotMultiplier;     // Pengali lot layer (1.0 = flat, default 1.2 = halus)
   double maxLot;            // Batas maksimal lot per order (default 1.0)
   double stepPips;          // Jarak buka layer berikutnya (default 10 pips = 1.00 Gold)
   double tpPips;            // TP cepat per tiket (default 6 pips = 0.60 Gold)
   int    maxLayersPerSide;  // Maksimal layer aktif per sisi (default 10)
   double basketTpMoney;     // Basket TP serentak saat >=2 layer net profit (default 8.0, 0 = OFF)
   double sideCutLossMoney;  // Cut Loss per sisi (tutup sisi minus saja, default 500.0, 0 = OFF)
   bool   dualSide;          // true = Giling BUY & SELL bersamaan | false = searah EMA 20 M1
   int    cooldownSec;       // Jeda detik setelah Basket TP / Cut Loss (default 3)
};

// Modul 09: ZS-X BINGUNG (Hedging & Zone Recovery untuk Market Galau Bolak-Balik)
struct ZSXBingungParams
{
   double baseLot;           // Lot posisi awal Step 1 (default 0.01)
   double recoveryMult;      // Pengali lot tiap balik arah / Hedge (default 1.5)
   double maxLot;            // Batas maksimal lot per order (default 2.0)
   double zonePips;          // Lebar zona balik arah / Hedge (default 15 pips = 1.50 Gold)
   double tpPips;            // Target TP cepat saat Step 1 (default 10 pips, 0 = pakai targetMoney)
   double targetMoney;       // Net Profit Target penutup semua kaki recovery (default +5.0)
   int    maxRecoverySteps;  // Maksimal jumlah step recovery bolak-balik (default 6)
   double maxCycleLossMoney; // Cut Loss total siklus gabungan (default 500.0, 0 = OFF)
   int    emaPeriod;         // Periode EMA M5 untuk arah Step 1 (default 20)
   int    cooldownSec;       // Jeda detik setelah siklus selesai / Cut Loss (default 10)
};

struct ZSXScheduleConfig
{
   bool   enabled;
   int    utcOffsetHours;    // +7 untuk WIB, +8 untuk WITA
   int    startHour;
   int    startMinute;
   int    endHour;
   int    endMinute;
};

struct ZSXRemoteConfig
{
   bool                  power;
   ENUM_ZSX_STOP_MODE    stopMode;
   ENUM_ZSX_MODULE       targetModule;
   double                maxSpreadPoints;
   bool                  dailyTargetEnabled;
   double                dailyTargetUSC;
   bool                  equityGuardEnabled;
   double                equityGuardMaxDDPct;
   ENUM_ZSX_GUARD_ACTION equityGuardAction;
   ZSXScheduleConfig     schedule;
   ZSXGridParams         grid;
   ZSXEmaScalpParams     ema;
   ZSXSmartGridParams    smartGrid;
   ZSXGridLimitParams    gridLimit;
   ZSXVwapScalpParams    vwapScalp;
   ZSXRsiMartiParams     rsiMarti;
   ZSXTeposParams        tepos;
   ZSXGilinganParams     gilingan;
   ZSXBingungParams      bingung;
   long                  pendingCommandId;
   string                pendingCommandType; // "", "CLOSE_ALL", "RESET_GUARD"
};

struct ZSXTelemetry
{
   long            accountNumber;
   string          accountCurrency;
   string          symbol;
   double          bid;
   double          ask;
   double          spreadPoints;
   double          balance;
   double          equity;
   double          freeMargin;
   double          floatingPL;
   double          drawdownPct;
   double          todayProfit;
   int             openBuyCount;
   int             openSellCount;
   int             pendingCount;
   double          openBuyLots;
   double          openSellLots;
   double          trimProfitPool;
   ENUM_ZSX_MODULE activeModule;
   ENUM_ZSX_MODULE targetModule;
   ENUM_ZSX_STATE  state;
   string          stateReason;
   bool            equityGuardTriggered;
   long            lastAckCommandId;
   string          lastSyncStatus;
   datetime        lastSyncTime;
};

string ModuleToId(ENUM_ZSX_MODULE m)
{
   if(m == MOD_EMA_SCALPER) return "MOD_EMA_SCALPER";
   if(m == MOD_SMART_GRID)  return "MOD_SMART_GRID";
   if(m == MOD_GRID_LIMIT)  return "MOD_GRID_LIMIT";
   if(m == MOD_VWAP_SCALP)  return "MOD_VWAP_SCALP";
   if(m == MOD_RSI_MARTI)   return "MOD_RSI_MARTI";
   if(m == MOD_TEPOS)       return "MOD_TEPOS";
   if(m == MOD_GILINGAN)    return "MOD_GILINGAN";
   if(m == MOD_BINGUNG)     return "MOD_BINGUNG";
   return "MOD_GRID_SCALPER";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_EMA_SCALPER) return "EMA SCALPER";
   if(m == MOD_SMART_GRID)  return "SMART GRID BASKET";
   if(m == MOD_GRID_LIMIT)  return "GRID LIMIT SCALPER";
   if(m == MOD_VWAP_SCALP)  return "GOLD VWAP SCALP M5";
   if(m == MOD_RSI_MARTI)   return "ZS-X RSI MARTI";
   if(m == MOD_TEPOS)       return "ZS-X TEPOS";
   if(m == MOD_GILINGAN)    return "ZS-X GILINGAN";
   if(m == MOD_BINGUNG)     return "ZS-X BINGUNG";
   return "GRID STOP SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_GRID_SCALPER") return MOD_GRID_SCALPER;
   if(id == "MOD_EMA_SCALPER")  return MOD_EMA_SCALPER;
   if(id == "MOD_SMART_GRID")   return MOD_SMART_GRID;
   if(id == "MOD_GRID_LIMIT")   return MOD_GRID_LIMIT;
   if(id == "MOD_VWAP_SCALP")   return MOD_VWAP_SCALP;
   if(id == "MOD_RSI_MARTI")    return MOD_RSI_MARTI;
   if(id == "MOD_TEPOS")        return MOD_TEPOS;
   if(id == "MOD_GILINGAN")     return MOD_GILINGAN;
   if(id == "MOD_BINGUNG")      return MOD_BINGUNG;
   return fallback;
}

string StateToId(ENUM_ZSX_STATE st)
{
   switch(st)
   {
      case STATE_RUNNING:        return "RUNNING";
      case STATE_SAFE_STOP:      return "SAFE_STOP";
      case STATE_HARD_LOCK:      return "HARD_LOCK";
      case STATE_SWITCHING:      return "SWITCHING";
      case STATE_STANDBY:        return "STANDBY";
      case STATE_TARGET_HIT:     return "TARGET_HIT";
      case STATE_SCHEDULE_PAUSE: return "SCHEDULE_PAUSE";
      case STATE_EQUITY_GUARD:   return "EQUITY_GUARD";
   }
   return "UNKNOWN";
}

string StateToLabel(ENUM_ZSX_STATE st)
{
   switch(st)
   {
      case STATE_RUNNING:        return "ONLINE (AKTIF)";
      case STATE_SAFE_STOP:      return "MODE AMAN (KAWAL TP)";
      case STATE_HARD_LOCK:      return "KUNCI PENUH (LOCKED)";
      case STATE_SWITCHING:      return "GRACEFUL SWITCH";
      case STATE_STANDBY:        return "STANDBY (0 POSISI)";
      case STATE_TARGET_HIT:     return "TARGET HARIAN TERCAPAI (CLOSE ALL)";
      case STATE_SCHEDULE_PAUSE: return "DI LUAR JADWAL";
      case STATE_EQUITY_GUARD:   return "EQUITY GUARD AKTIF";
   }
   return "UNKNOWN";
}

ENUM_TIMEFRAMES MinutesToTimeframe(int mins)
{
   switch(mins)
   {
      case 1:   return PERIOD_M1;
      case 5:   return PERIOD_M5;
      case 15:  return PERIOD_M15;
      case 30:  return PERIOD_M30;
      case 60:  return PERIOD_H1;
      case 240: return PERIOD_H4;
      default:  return PERIOD_M5;
   }
}

#endif
