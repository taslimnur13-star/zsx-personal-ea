//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

// Nilai integer dipertahankan (1, 3, 9) agar kompatibel saat upgrade dari versi lama
enum ENUM_ZSX_MODULE
{
   MOD_EMA_SCALPER  = 1,  // 01: EMA Scalper (1 EMA + TP 2p + L3 TP 10p + TP/SL Uang + Cut Sisi)
   MOD_GRID_LIMIT   = 3,  // 02: Grid Limit Scalper (Dual-Side Limit + Auto-Trim + Hard SL + Cut Sisi + Basket TP)
   MOD_VOLUME_TREND = 9   // 03: Volume Trend (Vol Hijau=BUY / Merah=SELL + Opsi EMA 21 + BE + Trail)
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

// Modul 01: EMA Scalper (1 EMA + TP 2p + Layer-3 TP 10p + TP +10000 / Cut -1000 / Cut Sisi -100)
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

// Modul 02: Grid Limit Scalper (Dual-Side Pending Limit Grid + Auto-Trim + SL/Basket Proteksi)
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
   double sideCutLossUSC;    // Cut Loss per sisi jika total floating sisi tsb <= -X (default 500, 0 = OFF)
   double sideBasketTpUSC;   // Basket TP per sisi jika >=2 layer & net floating >= +X (default 10, 0 = OFF)
   int    cutCooldownSec;    // Jeda detik sisi yang kena Cut Loss sebelum pasang limit baru (default 15)
};

// Modul 03: Volume Trend (Volume Hijau=BUY / Merah=SELL + Opsi EMA 21 + Auto BE + Trailing + Pyramid Profit)
struct ZSXVolumeTrendParams
{
   double baseLot;           // Lot per entry (default 0.02, tanpa martingale)
   int    timeframeMinutes;  // Timeframe Volume & EMA: 1, 5, 15, 30, 60 (default 5 = M5)
   bool   useEmaFilter;      // Aktifkan Filter Tren EMA (ON = ikuti arah EMA; OFF = murni Volume)
   int    emaPeriod;         // Periode EMA Tren (default 21, bisa diganti-ganti)
   int    volMaPeriod;       // Periode Rata-rata Volume (default 20 candle)
   double volMultiplier;     // Kekuatan Volume min (0 = Vol>Prev, 1.0 = >=Rata-rata, 1.3 = Spike)
   double tpPips;            // Take Profit per posisi (default 25 pips, 0 = biarkan lari pakai Trail)
   double slPips;            // Hard Stop Loss di broker (default 15 pips, 0 = OFF)
   double beTriggerPips;     // Auto Breakeven saat profit >= X pips (default 8 pips, 0 = OFF)
   double trailDistPips;     // Jarak Trailing Stop setelah BE (default 6 pips, 0 = OFF)
   bool   closeOnOpposite;   // Tutup posisi otomatis jika muncul Volume lawan terkonfirmasi
   int    maxOpenPerSide;    // Maksimal posisi searah tren (Positive Pyramiding, default 2)
   int    cooldownSec;       // Jeda detik antar entry baru (default 10)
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
   ZSXEmaScalpParams     ema;
   ZSXGridLimitParams    gridLimit;
   ZSXVolumeTrendParams  volumeTrend;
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
   if(m == MOD_EMA_SCALPER)  return "MOD_EMA_SCALPER";
   if(m == MOD_VOLUME_TREND) return "MOD_VOLUME_TREND";
   return "MOD_GRID_LIMIT";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_EMA_SCALPER)  return "EMA SCALPER";
   if(m == MOD_VOLUME_TREND) return "VOLUME TREND";
   return "GRID LIMIT SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_EMA_SCALPER")  return MOD_EMA_SCALPER;
   if(id == "MOD_GRID_LIMIT")   return MOD_GRID_LIMIT;
   if(id == "MOD_VOLUME_TREND") return MOD_VOLUME_TREND;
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
