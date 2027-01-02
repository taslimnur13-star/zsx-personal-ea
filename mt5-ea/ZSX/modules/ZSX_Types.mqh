//+------------------------------------------------------------------+
//|                                                    ZSX_Types.mqh |
//|           ZS-X Personal MT5 Master EA v6.00 - Shared Types       |
//|   Order Engine (Buy/Sell Stop) + Gilingan Recovery (Split Layer) |
//+------------------------------------------------------------------+
#ifndef __ZSX_TYPES_MQH__
#define __ZSX_TYPES_MQH__

// Nilai integer dipertahankan agar kompatibel dengan state lama
enum ENUM_ZSX_MODULE
{
   MOD_GILINGAN_RECOVERY = 11, // ZS-X Gilingan Recovery (Split Layer)
   MOD_STOP_BREAKOUT     = 12, // Order Engine: BUY STOP & SELL STOP Straddle
   MOD_LIMIT_BOUNCE      = 13, // Order Engine: BUY LIMIT & SELL LIMIT Bounce
   MOD_RSI_99_9          = 14, // RSI 99-9: Entry+Limit di RSI 9/99, TP di sisi lawan
   MOD_OB_STAR           = 15, // OB Star: SMC Order Block + BOS/CHoCH + FVG + Sweep
   MOD_RSI_ZONE          = 16, // RSI Zone 15/85: BUY/FULL BUY, SELL/FULL SELL -> TP RSI 50
   MOD_MACD_ZONE         = 17  // MACD Zone 5/10/85/90: Market + Limit -> TP 50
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
   STATE_EQUITY_GUARD    = 7
};

enum ENUM_ZSX_GUARD_ACTION
{
   GUARD_CLOSE_AND_LOCK = 0, // Tutup semua posisi & kunci EA
   GUARD_HARD_LOCK_ONLY = 1  // Hapus pending & kunci tanpa close posisi
};

// Engine v7.10: BUY/SELL STOP GRID STRADDLE (10+10 Pyramid Breakout Grid)
struct ZSXStopBreakoutParams
{
   double lotSize;          // Lot per order (default 0.01)
   int    layersPerSide;    // Jumlah Buy Stop & Sell Stop per sisi (default 10)
   double entryOffsetPips;  // Jarak Stop #1 dari harga (XAU 5p | BTC 50p)
   double gridStepPips;     // Jarak antar layer Stop (XAU 3p=0.30 USD | BTC 30p)
   double stopLossPips;     // Hard SL per order (pips, 0 = OFF)
   double takeProfitPips;   // Hard TP per order (pips, 0 = OFF)
   double basketTpMoney;    // Target profit gabungan tutup semua (0 = OFF)
   double basketSlMoney;    // Stop loss gabungan tutup semua (0 = OFF)
   bool   ocoEnabled;       // ON = 1 sisi terpicu, grid lawan otomatis dihapus
   double trailStartPips;   // Profit pemicu Trailing SL+ dari BEP (XAU 8p | BTC 80p)
   double beLockPips;       // Kunci SL+ minimal di atas/bawah BEP (pips)
   double trailStepPips;    // Jarak Trailing SL+ di belakang harga (pips)
   int    cooldownSec;      // Jeda detik setelah semua posisi close
   int    maxPendingAgeSec; // Auto-refresh grid pending jika diam terlalu lama (0 = OFF)
   bool   h1CycleEnabled;   // ON = Siklus H1 (close di menit 49, open baru di menit 1)
   int    h1CloseMinute;    // Menit tutup & hapus semua order di H1 (default 49)
   int    h1OpenMinute;     // Menit buka grid baru di H1 (default 1)
};

// Engine v6.10: BUY LIMIT & SELL LIMIT Bounce
struct ZSXLimitBounceParams
{
   double lotSize;          // Fixed lot per order (default 0.01)
   double entryOffsetPips;  // Jarak Buy Limit / Sell Limit dari harga (XAU 15p | BTC 150p)
   double stopLossPips;     // Hard Stop Loss wajib (XAU 20p | BTC 200p)
   double takeProfitPips;   // Take Profit target (XAU 35p | BTC 350p)
   bool   ocoEnabled;       // ON = 1 sisi terpicu, sisi lawan otomatis dihapus
   bool   followPrice;      // ON = Pending bergeser mengikuti harga bila menjauh
   double trailStartPips;   // Mulai aktifkan Breakeven + Trail SL+ saat profit X pips
   double beLockPips;       // Kunci SL+ minimal di atas entry (pips)
   double trailStepPips;    // Jarak Trailing SL+ di belakang harga (pips)
   int    cooldownSec;      // Jeda detik setelah close sebelum pasang limit baru
   int    maxTradesPerDay;  // Batas maksimal trade harian (0 = tanpa batas)
   int    maxPendingAgeSec; // Auto-refresh pending jika diam terlalu lama (detik, 0 = OFF)
};

// Engine v6.50: RSI 99-9 (Hook Confirmation + Progressive Step + Layer Cooldown + Trailing TP)
struct ZSXRsi999Params
{
   double baseLot;             // Lot per posisi
   int    timeframeMinutes;    // Timeframe RSI (default 1 = M1)
   int    rsiPeriod;           // Periode RSI (default 3)
   double rsiBuyLevel;         // Entry BUY pertama (default 5.0)
   double rsiBuyReentryLevel;  // Re-entry BUY setelah reset (default 1.0)
   double rsiResetLevel;       // Level reset/re-arm di tengah (default 50.0)
   double rsiSellLevel;        // Entry SELL pertama (default 95.0)
   double rsiSellReentryLevel; // Re-entry SELL setelah reset (default 99.0)
   double rsiHookDelta;        // Konfirmasi pantulan RSI sebelum buka (0 = langsung)
   int    maxLayers;           // Maksimal layer open (default 5)
   double layerStepUSD;        // Jarak minimal awal antar layer (XAU 0.55 | BTC 60 USD)
   double stepMultiplier;      // Pengali jarak layer makin melebar (default 1.5x)
   double deepStepUSD;         // Jalur 2: Deep Averaging tanpa tunggu RSI reset (XAU 2.5 | BTC 250, 0=OFF)
   int    layerCooldownSec;    // Jeda detik minimal antar layer (default 60 dtk)
   double trailStartPips;      // Profit pemicu Trailing TP/SL+ (XAU 10p | BTC 100p)
   double trailDistancePips;   // Jarak Trailing TP/SL+ mengikuti profit (XAU 5p | BTC 50p)
   int    cooldownSec;         // Jeda detik setelah semua posisi close (default 3)
};

// Engine Cadangan: Gilingan Recovery Split Layer (16 Parameter Inti)
// Entry: RSI <= rsiBuyLevel (20) pasang BUY LIMIT + BUY STOP | RSI >= rsiSellLevel (75) pasang SELL LIMIT + SELL STOP
struct ZSXGilingRecParams
{
   double baseLot;              // Lot awal normal Layer 1 (default 0.01 XAU / 0.01 BTC)
   int    timeframeMinutes;     // Timeframe RSI (default 1 = M1, bisa M5/M15)
   int    rsiPeriod;            // Periode RSI (default 3)
   double rsiBuyLevel;          // Level RSI BUY (default 20.0 -> RSI <= 20 pasang BUY LIMIT & BUY STOP)
   double rsiSellLevel;         // Level RSI SELL (default 75.0 -> RSI >= 75 pasang SELL LIMIT & SELL STOP)
   double pendingOffsetPips;    // Jarak Limit/Stop dari harga saat RSI terpicu (XAU 5p | BTC 50p)
   double layerStepUSD;         // Jarak antar layer normal (XAU 0.55 USD | BTC 60.0 USD)
   double recoveryLayerStepUSD; // Jarak antar layer saat mode Recovery (lebih lebar: XAU 1.10 | BTC 120.0 USD)
   int    maxLayers;            // Maksimal layer menggiling & pembagi lot recovery (default 5)
   double maxLot;               // Batas aman maksimal lot recovery (jika lewat, reset ke baseLot)
   double cutLossStepUSD;       // Cut Loss otomatis jika sudah Max Layer & lawan arah X USD (0 = OFF)
   double recoveryTriggerPips;  // Pemicu muncul TP & SL+ di atas BEP+Hutang (pips)
   double tpPips;               // Target TP bersih di atas BEP Recovery (pips, 0 = Full Trail SL+)
   double slPlusLockPips;       // Kunci SL+ minimal di atas BEP Recovery (pips)
   double slPlusTrailPips;      // Jarak Trailing SL+ mengikuti harga (pips, 0 = OFF)
   int    cooldownSec;          // Jeda detik setelah tutup profit (setelah Cut Loss langsung reopen instan!)
};

// Engine v6.80: OB Star (SMC Order Block + BOS/CHoCH + FVG + Liquidity Sweep)
struct ZSXObStarParams
{
   int    timeframeMinutes; // Timeframe analisis (default 15 = M15)
   int    swingLen;         // Panjang swing kiri/kanan (default 5)
   int    lookbackBars;     // Jumlah candle dianalisis (default 200)
   int    minStars;         // Minimal bintang OB 1-3 (default 2)
   double riskPct;          // Risiko per posisi % balance (default 1.0)
   double fixedLot;         // Fixed lot jika > 0 (0 = pakai riskPct)
   double minRR;            // Risk-Reward minimal ke target likuiditas (default 2.0)
   double slBufferATR;      // Tambahan jarak SL (x ATR14, default 0.10)
   int    expiryBars;       // Limit order batal setelah N candle (default 32)
   double beAtRR;           // Pindah SL ke BE+ saat profit X*R (0 = OFF)
   bool   rrFallback;       // ON = pakai TP entry +/- minRR jika tak ada likuiditas
};

// Engine v6.90: RSI Zone 15/85 (BUY/FULL BUY, SELL/FULL SELL -> TP RSI 50)
struct ZSXRsiZoneParams
{
   double baseLot;          // Lot per layer (default 0.01)
   int    timeframeMinutes; // Timeframe RSI (default 1 = M1)
   int    rsiPeriod;        // Periode RSI (default 14)
   double buyLevel;         // Zona BUY cicil (default 15.0)
   double fullBuyLevel;     // Zona FULL BUY (default 10.0)
   double sellLevel;        // Zona SELL cicil (default 85.0)
   double fullSellLevel;    // Zona FULL SELL (default 90.0)
   double tpLevel;          // Level TP di garis tengah (default 50.0)
   int    maxNormalLayers;  // Maks layer di zona normal (default 4)
   int    maxTotalLayers;   // Maks total layer saat FULL (default 8)
   double layerStepUSD;     // Jarak minimal antar layer USD (XAU 1.0 | BTC 100)
   int    layerCooldownSec; // Jeda detik minimal antar layer (default 15)
   double minProfitMoney;   // Minimal profit basket saat TP RSI 50 (default 0)
   int    cooldownSec;      // Jeda detik setelah semua posisi close (default 5)
};

// Engine v7.00: MACD Zone 5/10/85/90 (Normalized 0-100: Market + Limit -> TP 50)
struct ZSXMacdZoneParams
{
   double baseLot;          // Lot per market & limit order (default 0.01)
   int    timeframeMinutes; // Timeframe MACD (default 15 = M15)
   int    fastEMA;          // MACD Fast EMA (default 12)
   int    slowEMA;          // MACD Slow EMA (default 26)
   int    signalSMA;        // MACD Signal SMA (default 9)
   int    normBars;         // Jumlah bar normalisasi simetris 0-100 (default 120)
   double buyLevel;         // Garis BUY + Buy Limit (default 10.0)
   double deepBuyLevel;     // Garis BUY + Buy Limit dalam (default 5.0)
   double sellLevel;        // Garis SELL + Sell Limit (default 85.0)
   double deepSellLevel;    // Garis SELL + Sell Limit dalam (default 90.0)
   double tpLevel;          // Garis TP tengah (default 50.0)
   int    limitLayers;      // Jumlah pending Limit per sinyal (default 4, 0=hanya market)
   double limitStepUSD;     // Jarak antar layer Limit USD (XAU 1.0 | BTC 100)
   int    maxTotalLayers;   // Maks total posisi + limit per sisi (default 10)
   double minProfitMoney;   // Minimal profit basket saat TP di 50 (default 0)
   int    cooldownSec;      // Jeda detik setelah semua posisi close (default 5)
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
   int                   layerCloseMinLayers;
   double                layerClosePct;
   bool                  equityGuardEnabled;
   double                equityGuardMaxDDPct;
   ENUM_ZSX_GUARD_ACTION equityGuardAction;
   ZSXScheduleConfig     schedule;
   ZSXStopBreakoutParams stopBreakout;
   ZSXLimitBounceParams  limitBounce;
   ZSXRsi999Params       rsi999;
   ZSXGilingRecParams    gilingRec;
   ZSXObStarParams       obStar;
   ZSXRsiZoneParams      rsiZone;
   ZSXMacdZoneParams     macdZone;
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
   int             todayTrades;
   int             todayWins;
   double          allTimeProfit;
   int             allTimeTrades;
   int             allTimeWins;
   double          startBalance;
   string          startDate;
   double          buyStopPrice;
   double          sellStopPrice;
   double          buyLimitPrice;
   double          sellLimitPrice;
   int             cooldownLeftSec;
   string          activePositionsJson;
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
   if(m == MOD_STOP_BREAKOUT) return "MOD_STOP_BREAKOUT";
   if(m == MOD_LIMIT_BOUNCE)  return "MOD_LIMIT_BOUNCE";
   if(m == MOD_RSI_99_9)      return "MOD_RSI_99_9";
   if(m == MOD_OB_STAR)       return "MOD_OB_STAR";
   if(m == MOD_RSI_ZONE)      return "MOD_RSI_ZONE";
   if(m == MOD_MACD_ZONE)     return "MOD_MACD_ZONE";
   return "MOD_GILINGAN_RECOVERY";
}

string ModuleToLabel(ENUM_ZSX_MODULE m)
{
   if(m == MOD_STOP_BREAKOUT) return "BUY/SELL STOP GRID";
   if(m == MOD_LIMIT_BOUNCE)  return "BUY/SELL LIMIT";
   if(m == MOD_RSI_99_9)      return "RSI 99-9";
   if(m == MOD_OB_STAR)       return "OB STAR (SMC)";
   if(m == MOD_RSI_ZONE)      return "RSI ZONE 15/85";
   if(m == MOD_MACD_ZONE)     return "MACD 5/10/85/90";
   return "GILINGAN RECOVERY";
}

ENUM_ZSX_MODULE IdToModule(const string id, ENUM_ZSX_MODULE fallback)
{
   if(id == "MOD_STOP_BREAKOUT")     return MOD_STOP_BREAKOUT;
   if(id == "MOD_LIMIT_BOUNCE")      return MOD_LIMIT_BOUNCE;
   if(id == "MOD_RSI_99_9")          return MOD_RSI_99_9;
   if(id == "MOD_OB_STAR")           return MOD_OB_STAR;
   if(id == "MOD_RSI_ZONE")          return MOD_RSI_ZONE;
   if(id == "MOD_MACD_ZONE")         return MOD_MACD_ZONE;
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
