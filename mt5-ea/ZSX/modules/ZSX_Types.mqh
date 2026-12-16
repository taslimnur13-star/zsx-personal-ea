//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

enum ENUM_ZSX_MODULE
{
   MOD_GRID_SCALPER   = 0,  // 01: Grid Limit Scalper (Dual-Side + Auto-Trim)
   MOD_RSI_AVERAGING  = 1,  // 02: RSI Smart Averaging (Dynamic ATR + Basket TP)
   MOD_TREND_BREAKOUT = 2,  // 03: Trend Breakout (Donchian + EMA + SL/BE/Trailing)
   MOD_RECOVERY_HEDGE = 3,  // 04: Recovery Hedge (Instant Takeover + Hedge + Trim)
   MOD_FOUR_PART_BOX  = 4   // 05: 4-Part Session Box + Dominasi Body + 3-Layer Dynamic TP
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
   double baseLot;             // Lot awal Layer 1 (cth: 0.03)
   int    timeframeMinutes;    // Timeframe indikator: 1, 5, 15, 30, 60
   int    rsiPeriod;           // Periode RSI (default 14)
   double rsiOverbought;       // Level jenuh beli (default 70)
   double rsiOversold;         // Level jenuh jual (default 30)
   bool   useEmaFilter;        // Filter arah tren dengan EMA
   int    emaPeriod;           // Periode EMA (default 200)
   int    atrPeriod;           // Periode ATR untuk jarak layer dinamis
   double atrMultiplier;       // Pengali ATR untuk jarak layer (default 1.8)
   double minStepUSD;          // Jarak minimal antar layer (cth: 2.00)
   double lotMultiplier;       // Pengali lot halus (cth: 1.25)
   double maxLot;              // Batas lot maksimal per layer (cth: 0.25)
   int    maxLayersPerSide;    // Maksimal layer per sisi (cth: 10)
   double basketTpUSD;         // Jarak Basket TP dari harga rata-rata (cth: 1.20)
   double basketTpUSC;         // Target Basket TP nominal (0 = pakai jarak USD)
   bool   allowRecoveryInSafe; // Izinkan averaging lanjutan pada basket aktif saat Mode Aman
};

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

struct ZSXRecoveryParams
{
   double hedgeRatio;          // Rasio lot hedging terhadap selisih lot nyangkut (0.25 - 1.0)
   double maxHedgeLot;         // Batas maksimal lot per order hedge (cth: 0.30)
   int    maxHedgeOrders;      // Maksimal order hedge aktif bersamaan (cth: 3)
   double triggerLossAmount;   // Mulai hedge jika floating minus <= -angka ini (0 = langsung)
   double hedgeTpUSD;          // TP order hedge untuk panen ke Trim Pool (cth: 2.5)
   double hedgeSlUSD;          // SL order hedge jika harga balik arah (0 = tanpa SL / pure lock)
   int    hedgeCooldownSec;    // Jeda minimal antar pembukaan order hedge (detik)
   double trimBufferAmount;    // Buffer profit surplus sebelum pangkas layer terjauh
   double basketExitProfit;    // Tutup semua posisi serentak jika total floating >= angka ini
};

struct ZSXFourPartParams
{
   double baseLot;             // Lot awal Layer 1 (cth: 0.03)
   double lotMultiplier;       // Pengali lot per layer (default 2.0 = dobel)
   double maxLot;              // Batas lot maksimal per layer (cth: 0.50)
   int    maxLayers;           // Maksimal layer per siklus (default 3)
   int    timeframeMinutes;    // Timeframe candle box (default 15 = M15)
   int    utcOffsetHours;      // Zona waktu box (default +8 = WITA / Vela UTC+8)
   int    boxStartHour;        // Jam mulai hitung box (default 07:00)
   int    boxStartMinute;
   int    boxEndHour;          // Jam selesai hitung box (default 23:00)
   int    boxEndMinute;
   int    entryStartHour;      // Jam mulai entry siklus baru (default 10:00)
   int    entryStartMinute;
   int    entryEndHour;        // Jam batas entry siklus baru (default 17:00)
   int    entryEndMinute;
   double minDominancePct;     // Minimal % dominasi box untuk entry (default 51.0)
   double layer2LossUSC;       // Trigger Layer 2 saat total floating <= -angka ini (default 50)
   double layer3LossUSC;       // Trigger Layer 3 saat total floating <= -angka ini (default 100)
   double layer2TpPct;         // Target TP Layer 2 dalam % Box (default 50%)
   double layer3SellTpPct;     // Target TP Layer 3 SELL dalam % Box (default 70%, BUY simetris 30%)
   double minTpRoomUSD;        // Jarak minimal harga ke TP Layer 1 (USD) agar tidak entry di ujung box
   int    cycleCooldownSec;    // Jeda detik setelah siklus close sebelum buka siklus baru
   bool   useEmaFilter;        // Opsional filter tren EMA 20
   int    emaPeriod;           // Periode EMA (default 20)
   bool   allowRecoveryInSafe; // Izinkan Layer 2/3 berjalan pada siklus aktif saat Mode Aman
   bool   ensureProfitTp;      // Paksa TP minimal di atas rata-rata entry (cegah TP rugi)
   bool   drawBoxOnChart;      // Gambar kotak 4-Part & garis 0/25/50/75/100% di chart MT5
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
   ZSXTrendParams        trend;
   ZSXRecoveryParams     recovery;
   ZSXFourPartParams     fourPart;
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
   switch(m)
   {
      case MOD_RSI_AVERAGING:  return "MOD_RSI_AVERAGING";
      case MOD_TREND_BREAKOUT: return "MOD_TREND_BREAKOUT";
      case MOD_RECOVERY_HEDGE: return "MOD_RECOVERY_HEDGE";
      case MOD_FOUR_PART_BOX:  return "MOD_FOUR_PART_BOX";
      default:                 return "MOD_GRID_SCALPER";
   }
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   switch(m)
   {
      case MOD_RSI_AVERAGING:  return "RSI SMART AVERAGING";
      case MOD_TREND_BREAKOUT: return "TREND BREAKOUT";
      case MOD_RECOVERY_HEDGE: return "RECOVERY HEDGE";
      case MOD_FOUR_PART_BOX:  return "4-PART BOX";
      default:                 return "GRID LIMIT SCALPER";
   }
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_GRID_SCALPER")   return MOD_GRID_SCALPER;
   if(id == "MOD_RSI_AVERAGING")  return MOD_RSI_AVERAGING;
   if(id == "MOD_TREND_BREAKOUT") return MOD_TREND_BREAKOUT;
   if(id == "MOD_RECOVERY_HEDGE") return MOD_RECOVERY_HEDGE;
   if(id == "MOD_FOUR_PART_BOX")  return MOD_FOUR_PART_BOX;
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
