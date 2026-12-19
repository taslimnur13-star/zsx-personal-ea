//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|           ZS-X Personal MT5 Master EA v5.00 - Shared Types       |
//|              Single-Engine Focus: GILINGAN RECOVERY              |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

// Nilai integer 11 dipertahankan agar kompatibel 100% dengan state lama
enum ENUM_ZSX_MODULE
{
   MOD_GILINGAN_RECOVERY = 11  // Fokus Tunggal: ZS-X Gilingan Recovery (8 Pengaman + Anti-MC)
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
   STATE_STANDBY         = 4,
   STATE_TARGET_HIT      = 5,
   STATE_SCHEDULE_PAUSE  = 6,
   STATE_EQUITY_GUARD    = 7,
   STATE_DAILY_LOSS      = 8
};

enum ENUM_ZSX_GUARD_ACTION
{
   GUARD_CLOSE_AND_LOCK = 0, // Tutup semua posisi & kunci EA
   GUARD_HARD_LOCK_ONLY = 1  // Hapus pending & kunci tanpa close posisi
};

// Engine Utama: Gilingan Recovery (RSI + Layer Menggiling + Cut Loss Reopen + 8 Lapis Pengaman Anti-MC)
struct ZSXGilingRecParams
{
   double baseLot;             // Lot awal layer 1 (default 0.02 XAU / 0.01 BTC)
   int    timeframeMinutes;    // Timeframe evaluasi RSI: 1=M1, 5=M5, 15=M15, dst.
   int    rsiPeriod;           // Periode RSI (default 3)
   double rsiBuyLevel;         // Entry BUY saat RSI >= nilai ini (default 51.0)
   double rsiSellLevel;        // Entry SELL saat RSI <= nilai ini (default 49.0)
   double layerStepUSD;        // Jarak tambah layer (XAU 0.55 USD | BTC 60.0 USD)
   double lotMultiplier;       // Pengali lot antar layer (1.0 = lot sama; >1.0 = martingale)
   int    maxLayers;           // Maksimal layer menggiling sebelum Cut Loss (default 5)
   double maxLot;              // Batas aman maksimal lot per tiket (termasuk lot reopen!)
   double cutLossStepUSD;      // Cut Loss jarak setelah maxLayers tercapai (USD, 0 = OFF)
   double cutLossMoney;        // Cut Loss uang jika total floating sisi <= -X (0 = OFF)
   bool   reopenSameTotalLot;  // ON = Reopen lot = JUMLAH total lot layer Cut Loss | OFF = lot layer terakhir
   double recoveryTriggerPips; // Jarak profit di atas BEP+Hutang agar TP & SL+ muncul (pips)
   double tpPips;              // Target TP bersih di atas BEP Recovery (pips, 0 = full trail SL+)
   double slPlusLockPips;      // Kunci SL+ minimal di atas BEP Recovery saat recovery lulus (pips)
   double slPlusTrailPips;     // Jarak trailing SL+ mengikuti harga (pips, 0 = OFF)
   int    cooldownSec;         // Jeda detik setelah tutup profit
   bool   useRecoveryEmaFilter;// ON = Pengaman #1: Filter tren EMA khusus saat recovery
   int    recoveryEmaPeriod;   // Periode EMA khusus filter recovery (default 21)
   bool   useRecoveryStep;     // ON = Pengaman #2: Jarak layer otomatis melebar saat recovery
   double recoveryStepUSD;     // Jarak layer khusus fase recovery (USD)
   bool   useRsiZoneCap;       // ON = Pengaman #3: Batas jenuh Anti-Pucuk / Anti-Dasar
   double rsiBuyMax;           // Batas atas BUY Anti-Pucuk (default 85.0)
   double rsiSellMin;          // Batas bawah SELL Anti-Dasar (default 15.0)
   double basketTpMoney;       // Opsional Basket TP Uang di atas hutang (0 = OFF)
   bool   useMomentumRide;     // ON = Booster #4: Tahan TP saat candle ngebut -> Snap-TP saat balik
   double velocityPips10s;     // Ambang kecepatan candle ngebut (pips per 10 detik)
   double reversalSnapPips;    // Jarak pantulan balik dari puncak untuk Snap-TP instan (pips)
   bool   usePartialRecLock;   // ON = Pengaman #5: Kunci SL+ & Trailing begitu profit >= X% hutang
   double partialRecTriggerPct;// Persentase hutang untuk mulai Kunci Cicil SL+ (default 50.0%)
   double partialRecLockPct;   // Persentase minimal hutang yang dikunci SL+ saat cicil (default 35.0%)
   bool   useRecoveryLayerCap; // ON = Pengaman #6: Batasi Max Layer recovery + auto-kecilkan lot saat cicil
   int    maxRecoveryLayers;   // Maksimal layer khusus fase recovery (default 2 layer)
   bool   useAntiPingPong;     // ON = Pengaman #7: Jeda wajib stlh Cut Loss + Pause badai ping-pong
   int    cutLossCooldownSec;  // Jeda detik wajib setelah Cut Loss sebelum reopen (default 90 dtk)
   int    maxConsecCutLoss;    // Maksimal Cut Loss beruntun sebelum Pause panjang (default 2 kali)
   int    whipsawPauseMin;     // Durasi Pause panjang saat badai ping-pong (menit, default 15 mnt)
   bool   usePipsPartialLock;  // ON = Pengaman #8A: Cicil SL+ berbasis pips pasti saat recovery (anti MFE hangus!)
   double pipsPartialTrigger;  // Trigger profit pips di atas BEP posisi saat recovery (XAU 15p | BTC 120p)
   bool   useDebtResetGuard;   // ON = Pengaman #8B: Stop Balas Dendam (reset hutang & kembali ke baseLot)
   int    maxRecoveryCutCycles;// Maksimal total Cut Loss dlm 1 siklus hutang sebelum reset (default 4 kali)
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
   bool                  dailyLossEnabled;     // ON = Batas Rugi Harian (Realized + Floating) -> Auto Close All & Stop Besok
   double                dailyLossPct;         // Persentase maksimal rugi harian dari saldo awal hari (default 8.0%)
   bool                  usePeakEquityDD;      // ON = Equity Guard hitung DD dari Puncak Equity pair (tangkap Realized Loss!)
   ZSXScheduleConfig     schedule;
   ZSXGilingRecParams    gilingRec;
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
   return "MOD_GILINGAN_RECOVERY";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   return "GILINGAN RECOVERY";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   return MOD_GILINGAN_RECOVERY;
}

string StateToId(ENUM_ZSX_STATE st)
{
   switch(st)
   {
      case STATE_RUNNING:        return "RUNNING";
      case STATE_SAFE_STOP:      return "SAFE_STOP";
      case STATE_HARD_LOCK:      return "HARD_LOCK";
      case STATE_STANDBY:        return "STANDBY";
      case STATE_TARGET_HIT:     return "TARGET_HIT";
      case STATE_SCHEDULE_PAUSE: return "SCHEDULE_PAUSE";
      case STATE_EQUITY_GUARD:   return "EQUITY_GUARD";
      case STATE_DAILY_LOSS:     return "DAILY_LOSS";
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
      case STATE_STANDBY:        return "STANDBY (0 POSISI)";
      case STATE_TARGET_HIT:     return "TARGET HARIAN TERCAPAI (CLOSE ALL)";
      case STATE_SCHEDULE_PAUSE: return "DI LUAR JADWAL";
      case STATE_EQUITY_GUARD:   return "EQUITY GUARD AKTIF";
      case STATE_DAILY_LOSS:     return "BATAS RUGI HARIAN TERCAPAI (STOP BESOK)";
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
