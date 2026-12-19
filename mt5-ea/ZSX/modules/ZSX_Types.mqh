//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|                     ZS-X Personal MT5 Master EA - Shared Types   |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

// Nilai integer dipertahankan (1, 3, 10, 11) agar kompatibel saat upgrade dari versi lama
enum ENUM_ZSX_MODULE
{
   MOD_EMA_SCALPER       = 1,  // 01: EMA Scalper (1 EMA + TP 2p + L3 TP 10p + TP/SL Uang + Cut Sisi)
   MOD_GRID_LIMIT        = 3,  // 02: Grid Limit Scalper (Dual-Side Limit + Auto-Trim + Hard SL + Cut Sisi + Basket TP)
   MOD_PSAR_TREND        = 10, // 03: PSAR Trend Pro (Parabolic SAR + Opsi Flip/Re-Entry/HTF/EMA21/Volume + PSAR Trail)
   MOD_GILINGAN_RECOVERY = 11  // 04: Gilingan Recovery (RSI 3 [49/51] + Layer 0.55 USD + Cut Loss Reopen Lot Sama + TP/SL+ Post-Recovery)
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
   STATE_EQUITY_GUARD    = 7,
   STATE_DAILY_LOSS      = 8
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

// Modul 03: PSAR Trend Pro (Parabolic SAR + Ide A Fresh Flip + Ide B Re-Entry + Ide C HTF + EMA 21 + Volume)
struct ZSXPsarTrendParams
{
   double baseLot;            // Lot per entry (default 0.02, tanpa martingale)
   int    timeframeMinutes;   // Timeframe eksekusi PSAR: 1, 5, 15, 30, 60 (default 5 = M5)
   double psarStep;           // Parabolic SAR Step (default 0.02; 0.01 lebih kalem di Gold)
   double psarMax;            // Parabolic SAR Max (default 0.20)
   bool   freshFlipOnly;      // ON = Ide A (hanya awal flip PSAR, anti pucuk) | OFF = Ide B (boleh Re-Entry setelah TP)
   bool   useHtfPsar;         // ON = Ide C (wajib searah PSAR Timeframe Besar, anti sideways)
   int    htfMinutes;         // Timeframe Bias Besar untuk Ide C (default 15 = M15)
   bool   useEmaFilter;       // ON = Wajib searah tren EMA (default ON) | OFF = abaikan EMA
   int    emaPeriod;          // Periode EMA Tren (default 21, bebas ganti)
   bool   useVolFilter;       // ON = Wajib konfirmasi Candle + Volume kuat | OFF = murni PSAR (+EMA)
   double volMultiplier;      // Kekuatan Volume min jika useVolFilter ON (0 = Vol>Prev, 1.0 = >=Avg)
   bool   usePsarTrail;       // ON = SL & Trailing otomatis mengikuti titik PSAR
   double psarBufferPips;     // Jarak aman tambahan di luar titik PSAR (default 3 pips)
   double tpPips;             // Take Profit per posisi (default 30 pips, 0 = full lari ikut PSAR Trail)
   double slPips;             // Hard SL Pips / batas max SL (default 20 pips, 0 = murni jarak PSAR)
   double beTriggerPips;      // Auto Breakeven saat profit >= X pips (default 8 pips, 0 = OFF)
   bool   closeOnPsarFlip;    // Tutup posisi otomatis saat titik PSAR berbalik arah (default ON)
   double maxDistFromEmaPips; // Anti beli di pucuk: tolak entry jika jarak ke EMA > X pips (0 = OFF)
   int    maxOpenPerSide;     // Maksimal posisi searah (1 = single rapi, 2 = pyramid saat profit)
   int    cooldownSec;        // Jeda detik antar entry baru (default 10)
};

// Modul 04: Gilingan Recovery (RSI 3 [49/51] + Layer 0.55 USD + Cut Loss Reopen Lot Sama + TP & SL+ Post-Recovery)
struct ZSXGilingRecParams
{
   double baseLot;             // Lot awal normal Layer 1 (default 0.02)
   int    timeframeMinutes;    // Timeframe RSI (default 1 = M1, bisa M5/M15)
   int    rsiPeriod;           // Periode RSI (default 3)
   double rsiBuyLevel;         // Level RSI BUY (default 51.0 -> RSI >= 51 BUY)
   double rsiSellLevel;        // Level RSI SELL (default 49.0 -> RSI <= 49 SELL)
   double layerStepUSD;        // Jarak antar layer dalam USD Gold (default 0.55 = 55 poin Gold / 550 pts 3-digit)
   double lotMultiplier;       // Pengali lot layer (1.0 = Lot Tetap rata, >1.0 = Marti halus)
   int    maxLayers;           // Maksimal layer menggiling sebelum zona Cut Loss (default 5)
   double maxLot;              // Batas aman maksimal lot per entry (termasuk lot ulang Cut Loss, default 0.30)
   double cutLossStepUSD;      // Cut Loss otomatis jika sudah Max Layer & lawan arah X USD (default 1.10, 0 = OFF)
   double cutLossMoney;        // Cut Loss otomatis jika floating sisi <= -X uang akun (default 0 = OFF)
   bool   reopenSameTotalLot;  // ON = Reopen pakai TOTAL lot yg di-cut loss | OFF = pakai lot layer terakhir
   double recoveryTriggerPips; // Pemicu muncul TP & SL+ di atas BEP+Hutang (default 6.0 pips = 0.60 USD)
   double tpPips;              // Target TP bersih di atas BEP Recovery (default 10.0 pips = 1.00 USD, 0 = Trail SL+)
   double slPlusLockPips;      // Kunci SL+ minimal di atas BEP Recovery (default 2.0 pips = 0.20 USD profit)
   double slPlusTrailPips;     // Jarak Trailing SL+ mengikuti harga (default 4.0 pips, 0 = OFF)
   int    cooldownSec;         // Jeda detik setelah tutup profit (setelah Cut Loss tetap reopen INSTAN!)
   bool   useRecoveryEmaFilter;// ON = Saat recovery, wajib searah tren EMA (OFF = murni RSI 49/51)
   int    recoveryEmaPeriod;   // Periode EMA khusus filter recovery (default 21)
   bool   useRecoveryStep;     // ON = Saat recovery, jarak layer otomatis melebar ke recoveryStepUSD
   double recoveryStepUSD;     // Jarak layer khusus saat fase recovery (default 1.00 USD)
   bool   useRsiZoneCap;       // ON = Batas jenuh Anti-Pucuk / Anti-Dasar (BUY 51-85, SELL 15-49)
   double rsiBuyMax;           // Batas atas BUY Anti-Pucuk (default 85.0 -> jika RSI > 85 tahan dulu!)
   double rsiSellMin;          // Batas bawah SELL Anti-Dasar (default 15.0 -> jika RSI < 15 tahan dulu!)
   double basketTpMoney;       // Opsional Basket TP Uang (0 = OFF, misal 10000 IDR -> lunas hutang + 10K langsung tutup!)
   bool   useMomentumRide;     // ON = Tahan TP saat candle ngebut searah profit, lalu Snap-TP instan saat berbalik arah!
   double velocityPips10s;     // Ambang kecepatan candle ngebut (pips per 10 detik, default 4.0 pips = 0.40 USD)
   double reversalSnapPips;    // Jarak pantulan balik dari puncak profit untuk Snap-TP instan (default 3.0 pips = 0.30 USD)
   bool   usePartialRecLock;   // ON = Pengaman #5: Kunci SL+ & Trailing begitu profit mencapai X% hutang recovery (cicil!)
   double partialRecTriggerPct;// Persentase hutang untuk mulai Kunci Cicil SL+ (default 50.0% = 1/2 hutang)
   double partialRecLockPct;   // Persentase minimal hutang yang dikunci SL+ saat cicil aktif (default 35.0%)
   bool   useRecoveryLayerCap; // ON = Pengaman #6: Batasi Max Layer saat recovery + perkecil lot otomatis saat hutang dicicil
   int    maxRecoveryLayers;   // Maksimal layer saat fase recovery (default 2 layer, anti ledakan lot berantai!)
   bool   useAntiPingPong;     // ON = Pengaman #7: Jeda wajib setelah Cut Loss + Pause panjang saat Cut Loss beruntun
   int    cutLossCooldownSec;  // Jeda detik wajib setelah Cut Loss sebelum reopen recovery (default 90 dtk)
   int    maxConsecCutLoss;    // Maksimal Cut Loss beruntun sebelum masuk Pause panjang (default 2 kali)
   int    whipsawPauseMin;     // Durasi Pause panjang saat badai ping-pong (menit, default 15 menit)
   bool   usePipsPartialLock;  // ON = Pengaman #8A: Cicil SL+ berbasis pips pasti saat recovery (anti profit MFE hangus!)
   double pipsPartialTrigger;  // Trigger profit pips di atas BEP posisi saat recovery untuk kunci SL+ (XAU 15p | BTC 120p)
   bool   useDebtResetGuard;   // ON = Pengaman #8B: Stop Balas Dendam (reset hutang & kembali ke baseLot setelah Xx Cut Loss)
   int    maxRecoveryCutCycles;// Maksimal total Cut Loss dalam 1 siklus hutang sebelum reset ke baseLot (default 4 kali)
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
   ZSXEmaScalpParams     ema;
   ZSXGridLimitParams    gridLimit;
   ZSXPsarTrendParams    psarTrend;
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
   if(m == MOD_EMA_SCALPER)       return "MOD_EMA_SCALPER";
   if(m == MOD_PSAR_TREND)        return "MOD_PSAR_TREND";
   if(m == MOD_GILINGAN_RECOVERY) return "MOD_GILINGAN_RECOVERY";
   return "MOD_GRID_LIMIT";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_EMA_SCALPER)       return "EMA SCALPER";
   if(m == MOD_PSAR_TREND)        return "PSAR TREND PRO";
   if(m == MOD_GILINGAN_RECOVERY) return "GILINGAN RECOVERY";
   return "GRID LIMIT SCALPER";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_EMA_SCALPER")       return MOD_EMA_SCALPER;
   if(id == "MOD_GRID_LIMIT")        return MOD_GRID_LIMIT;
   if(id == "MOD_PSAR_TREND")        return MOD_PSAR_TREND;
   if(id == "MOD_GILINGAN_RECOVERY") return MOD_GILINGAN_RECOVERY;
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
      case STATE_SWITCHING:      return "GRACEFUL SWITCH";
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
