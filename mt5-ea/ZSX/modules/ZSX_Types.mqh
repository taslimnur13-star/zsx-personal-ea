//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

enum ENUM_ZSX_MODULE
{
   MOD_GRID_SCALPER    = 0,  // 01: Grid Stop Scalper (Buy/Sell Stop 4-Layer 0.04->0.01)
   MOD_EMA_SCALPER     = 1,  // 02: EMA Scalper (1 EMA + TP 2 Pips + Re-Entry + Cut Loss)
   MOD_CANDLE_MOMENTUM = 2   // 03: Candle Momentum (Momentum Body + TP/SL + Trailing)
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

// Modul 02: EMA Scalper (1 EMA + TP 2 Pips + Basket Exit + Cut Loss Sisi -100 / Total -1000)
struct ZSXEmaScalpParams
{
   double baseLot;           // Lot per entry (default 0.03)
   int    timeframeMinutes;  // Timeframe EMA: 1, 5, 15, 30, 60 (default 1 = M1)
   int    emaPeriod;         // Periode 1 EMA (default 50; Harga > EMA = BUY, Harga < EMA = SELL)
   double tpPips;            // Take Profit per posisi / basket dalam pips (default 2 pips = 0.20 Gold)
   double layerStepPips;     // Jarak tambah layer jika posisi nyangkut (default 10 pips = 1.00 Gold)
   int    maxOpenPerSide;    // Maksimal layer aktif per sisi Buy / Sell (default 10)
   double maxSingleLoss;     // Cut Loss per sisi jika 1 entry terjauh/terbawah minus X (default 100 USC, 0 = OFF)
   double maxFloatingLoss;   // Cut Loss total gabungan semua posisi (default 1000 USC, 0 = OFF)
   bool   basketExitEnabled; // Aktifkan Basket Exit per sisi (tutup serentak saat gabungan >= 2 layer net profit)
   double basketProfitUSC;   // Minimal net profit basket (>= 2 layer) untuk close serentak (default 0.50 USC)
   int    cooldownSec;       // Jeda detik setelah Cut Loss sebelum sisi tsb buka posisi lagi (default 5)
};

// Modul 03: Candle Momentum (Entry Candle Kuat + TP/SL + Trailing)
struct ZSXMomentumParams
{
   double baseLot;               // Lot per entry (cth: 0.03)
   int    timeframeMinutes;      // Timeframe candle momentum: 1, 5, 15, 30, 60, 240
   double minBodyPips;           // Minimal panjang body candle momentum (pips, default 15)
   double minBodyRatioPct;       // Minimal % body solid dibanding total High-Low (default 65%)
   int    avgBodyBars;           // Jumlah candle pembanding rata-rata body (default 10)
   double bodyMultiplier;        // Body harus >= X kali rata-rata body (default 1.5; 1.0 = OFF)
   bool   useEmaFilter;          // Filter arah tren dengan EMA (default true)
   int    emaPeriod;             // Periode EMA filter (default 50)
   double tpPips;                // Take Profit dalam pips (default 15, bisa diatur)
   double slPips;                // Stop Loss dalam pips (default 10, bisa diatur)
   bool   trailingEnabled;       // Geser SL otomatis mengikuti arah momentum (default true)
   double trailingStartPips;     // Mulai trailing setelah profit X pips (default 8)
   double trailingDistPips;      // Jarak trailing SL dari harga berjalan (default 5)
   bool   closeOnOppositeCandle; // Tutup posisi jika muncul candle momentum berlawanan arah
   int    maxOpenPositions;      // Maksimal posisi terbuka bersamaan (default 1)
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
   ZSXMomentumParams     momentum;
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
   if(m == MOD_EMA_SCALPER)     return "MOD_EMA_SCALPER";
   if(m == MOD_CANDLE_MOMENTUM) return "MOD_CANDLE_MOMENTUM";
   return "MOD_GRID_SCALPER";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_EMA_SCALPER)     return "EMA SCALPER";
   if(m == MOD_CANDLE_MOMENTUM) return "CANDLE MOMENTUM";
   return "GRID STOP SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_GRID_SCALPER")    return MOD_GRID_SCALPER;
   if(id == "MOD_EMA_SCALPER")     return MOD_EMA_SCALPER;
   if(id == "MOD_CANDLE_MOMENTUM") return MOD_CANDLE_MOMENTUM;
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
