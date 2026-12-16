//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

enum ENUM_ZSX_MODULE
{
   MOD_GRID_SCALPER  = 0,  // Grid Limit Scalper (Dual-Side + Auto-Trim)
   MOD_RSI_AVERAGING = 1   // RSI Smart Averaging (Dynamic ATR + Basket TP)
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

struct ZSXGridParams
{
   double baseLot;           // Lot per grid level (cth: 0.03)
   double gridStepUSD;       // Jarak antar grid dalam satuan harga chart (cth: 1.00)
   double takeProfitUSD;     // TP per level dalam satuan harga chart (cth: 1.00)
   int    pendingLevels;     // Jumlah antrean pending per sisi (atas & bawah)
   int    maxOpenPerSide;    // Maksimal posisi aktif per sisi (Buy/Sell)
   bool   autoTrimEnabled;   // Aktifkan pemotong layer terjauh
   int    autoTrimMinLayers; // Mulai Auto-Trim jika layer >= angka ini
   double autoTrimBufferUSC; // Surplus profit tambahan sebelum memotong layer
};

struct ZSXRsiParams
{
   double baseLot;           // Lot awal Layer 1 (cth: 0.03)
   int    timeframeMinutes;  // Timeframe indikator: 1, 5, 15, 30, 60
   int    rsiPeriod;         // Periode RSI (default 14)
   double rsiOverbought;     // Level jenuh beli (default 70)
   double rsiOversold;       // Level jenuh jual (default 30)
   bool   useEmaFilter;      // Filter arah tren dengan EMA
   int    emaPeriod;         // Periode EMA (default 200)
   int    atrPeriod;         // Periode ATR untuk jarak layer dinamis
   double atrMultiplier;     // Pengali ATR untuk jarak layer (default 1.8)
   double minStepUSD;        // Jarak minimal antar layer (cth: 2.00)
   double lotMultiplier;     // Pengali lot halus (cth: 1.25)
   double maxLot;            // Batas lot maksimal per layer (cth: 0.25)
   int    maxLayersPerSide;  // Maksimal layer per sisi (cth: 10)
   double basketTpUSD;       // Jarak Basket TP dari harga rata-rata (cth: 1.20)
   double basketTpUSC;       // Target Basket TP nominal USC (0 = pakai jarak USD)
   bool   allowRecoveryInSafe; // Izinkan averaging lanjutan pada basket aktif saat Mode Aman
};

struct ZSXScheduleConfig
{
   bool   enabled;
   int    utcOffsetHours;    // +7 untuk WIB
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
   ZSXRsiParams          rsi;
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
   if(m == MOD_RSI_AVERAGING) return "MOD_RSI_AVERAGING";
   return "MOD_GRID_SCALPER";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_RSI_AVERAGING) return "RSI SMART AVERAGING";
   return "GRID LIMIT SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_GRID_SCALPER")  return MOD_GRID_SCALPER;
   if(id == "MOD_RSI_AVERAGING") return MOD_RSI_AVERAGING;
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
      case STATE_TARGET_HIT:     return "TARGET HARIAN TERCAPAI";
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
