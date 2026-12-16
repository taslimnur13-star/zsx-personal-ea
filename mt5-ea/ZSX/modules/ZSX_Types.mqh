//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

enum ENUM_ZSX_MODULE
{
   MOD_GRID_SCALPER    = 0,  // 01: Grid Stop Scalper (Buy/Sell Stop 3-Layer + TP/SL Auto-Clear)
   MOD_TREND_BREAKOUT  = 1,  // 02: Trend Breakout (Donchian + EMA + SL/BE/Trailing)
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

// Modul 01: Grid Stop Scalper (Buy Stop & Sell Stop bersamaan)
struct ZSXGridParams
{
   double baseLot;           // Lot Layer 1 (cth: 0.03)
   double lotMultiplier;     // Pengali lot per layer (cth: 2.0 -> 0.03, 0.06, 0.12; 1.0 = flat)
   int    layersPerSide;     // Jumlah layer per sisi (default 3 -> 3 Buy Stop + 3 Sell Stop)
   double stepPips;          // Jarak antar layer dalam pips (default 10 pips = 1.00 Gold)
   double tpAfterLastPips;   // TP dalam pips setelah melewati layer terakhir (default 5 pips = 0.50 Gold)
   double slPips;            // SL dalam pips di belakang Layer 1 / harga awal (default 10 pips, 0 = OFF)
   int    cooldownSec;       // Jeda detik setelah siklus kena TP/SL sebelum pasang siklus baru
};

// Modul 02: Trend Breakout (Non-Grid, SL + Breakeven + Trailing)
struct ZSXTrendParams
{
   double baseLot;             // Lot single-entry (cth: 0.03)
   int    timeframeMinutes;    // Timeframe breakout: 5, 15, 30, 60
   int    lookbackBars;        // Jumlah candle Donchian High/Low (default 20)
   bool   useEmaFilter;        // Filter arah tren dengan EMA
   int    emaPeriod;           // Periode EMA tren (default 100)
   int    atrPeriod;           // Periode ATR untuk SL dinamis (default 14)
   double slAtrMultiplier;     // Pengali ATR untuk Stop Loss (default 1.8)
   double minSlUSD;            // Jarak SL minimal dalam USD (default 3.0)
   double rrRatio;             // Rasio TP terhadap SL (default 2.5 -> TP = 2.5x SL)
   double breakevenTriggerUSD; // Geser SL ke BE setelah profit sekian USD (default 2.5)
   double breakevenLockUSD;    // Kunci profit kecil di atas entry saat BE (default 0.3)
   double trailingStartUSD;    // Mulai trailing stop setelah profit sekian USD (default 4.0)
   double trailingDistUSD;     // Jarak trailing SL dari harga berjalan (default 2.0)
   int    maxOpenPositions;    // Maksimal posisi Trend terbuka bersamaan (default 1)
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
   ZSXTrendParams        trend;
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
   if(m == MOD_TREND_BREAKOUT)  return "MOD_TREND_BREAKOUT";
   if(m == MOD_CANDLE_MOMENTUM) return "MOD_CANDLE_MOMENTUM";
   return "MOD_GRID_SCALPER";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_TREND_BREAKOUT)  return "TREND BREAKOUT";
   if(m == MOD_CANDLE_MOMENTUM) return "CANDLE MOMENTUM";
   return "GRID STOP SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_GRID_SCALPER")    return MOD_GRID_SCALPER;
   if(id == "MOD_TREND_BREAKOUT")  return MOD_TREND_BREAKOUT;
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
      default:  return PERIOD_M15;
   }
}

#endif
