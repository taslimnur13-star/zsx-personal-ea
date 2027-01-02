//+------------------------------------------------------------------+
//|                                                 ZSX_MasterEA.mq5 |
//|   ZS-X MASTER EA v7.20 — 7 Modul Trading Terpadu                 |
//| STOP GRID | LIMIT | GILINGAN | RSI 99-9 | OB | ZONE | MACD       |
//+------------------------------------------------------------------+
#property copyright "ZS-X Personal EA System"
#property version   "7.20"
#property description "ZS-X v7.20: Stop Grid Siklus H1 (ON/OFF, close menit 49, open menit 1) + Retry CloseAll & Fix Target Harian."

#include <Trade\Trade.mqh>
#include "modules/ZSX_Types.mqh"
#include "modules/ZSX_Json.mqh"
#include "modules/ZSX_TradeUtils.mqh"
#include "modules/ZSX_ApiSync.mqh"
#include "modules/ZSX_ModStopBreakout.mqh"
#include "modules/ZSX_ModLimitGrid.mqh"
#include "modules/ZSX_ModGilinganRecovery.mqh"
#include "modules/ZSX_ModRsi999.mqh"
#include "modules/ZSX_ModObStar.mqh"
#include "modules/ZSX_ModRsiZone.mqh"
#include "modules/ZSX_ModMacdZone.mqh"
#include "modules/ZSX_Hud.mqh"

//--- 1. Koneksi Web Dashboard
input group "=== 1. WEB DASHBOARD & SYNC ==="
input string InpServerUrl       = "http://127.0.0.1:3080";     // URL Backend Web Dashboard
input string InpApiKey          = "zsx-personal-key-2026";     // API Key (samakan dengan .env)
input int    InpSyncIntervalSec = 3;                           // Interval sinkronisasi (detik)
input int    InpHttpTimeoutMs   = 3000;                        // Timeout HTTP WebRequest (ms)

//--- 2. Pengaturan Umum & Proteksi Dasar
input group "=== 2. PENGATURAN UMUM & PROTEKSI ==="
input ENUM_ZSX_MODULE       InpDefaultModule      = MOD_STOP_BREAKOUT;    // Modul Utama (STOP / LIMIT / RECOVERY / RSI 99-9)
input long                  InpMagicNumber        = 202607;               // Magic Number EA (otomatis terpisah per Symbol)
input bool                  InpAutoBtcPreset      = true;                 // Auto-Preset BTCUSD (1p=1 USD)
input double                InpMaxSpreadPoints    = 400.0;                // Max Spread Global (XAU: 400 | BTC otomatis 6000)
input int                   InpSlippagePoints     = 30;                   // Max Slippage (points)
input double                InpStartBalance       = 0.0;                  // Start Balance All-Time (0 = otomatis saat EA mulai)
input bool                  InpDailyTargetEnabled  = true;                 // Aktifkan Target Profit Harian
input double                InpDailyTargetUSC      = 1000.0;               // Target Profit Harian (satuan akun)
input int                   InpLayerCloseMinLayers = 5;                    // Quick-Close: Minimal layer terbuka (0 = OFF)
input double                InpLayerClosePct       = 10.0;                 // Quick-Close: % dari Target Harian (default 10%)
input bool                  InpEquityGuardEnabled  = true;                 // Aktifkan Equity Guard (Max Floating DD)
input double                InpEquityGuardMaxDD   = 25.0;                 // Max Drawdown (%)
input ENUM_ZSX_GUARD_ACTION InpEquityGuardAction  = GUARD_CLOSE_AND_LOCK; // Aksi saat Equity Guard aktif
input bool                  InpScheduleEnabled    = false;                // Aktifkan Jadwal ON/OFF
input int                   InpUtcOffsetHours     = 7;                    // Zona Waktu (7 = WIB, 8 = WITA, 9 = WIT)
input string                InpScheduleStart      = "07:00";              // Jam Mulai (HH:MM)
input string                InpScheduleEnd        = "19:00";              // Jam Selesai (HH:MM)

//--- 3. Order Engine: BUY/SELL STOP GRID STRADDLE (10+10 Pyramid)
input group "=== 3. BUY/SELL STOP GRID STRADDLE ==="
input double InpSbLotSize          = 0.01;  // Lot per order
input int    InpSbLayersPerSide    = 10;    // Jumlah Buy Stop & Sell Stop per sisi (default 10)
input double InpSbEntryOffsetPips  = 5.0;   // Jarak Stop #1 dari harga (XAU: 5p | BTC: 50p)
input double InpSbGridStepPips     = 3.0;   // Jarak antar layer Stop (XAU: 3p=0.30 USD | BTC: 30p)
input double InpSbStopLossPips     = 0.0;   // Hard SL per order (pips, 0 = OFF)
input double InpSbTakeProfitPips   = 0.0;   // Hard TP per order (pips, 0 = OFF)
input double InpSbBasketTpMoney    = 0.0;   // Target profit gabungan tutup semua (0 = OFF)
input double InpSbBasketSlMoney    = 0.0;   // Stop loss gabungan tutup semua (0 = OFF)
input bool   InpSbOcoEnabled       = true;  // OCO: 1 sisi aktif, grid lawan otomatis hapus
input double InpSbTrailStartPips   = 8.0;   // Profit pemicu Trailing SL+ dari BEP (pips, 0=OFF)
input double InpSbBeLockPips       = 2.0;   // Kunci SL+ minimal di atas/bawah BEP (pips)
input double InpSbTrailStepPips    = 4.0;   // Jarak Trailing SL+ di belakang harga (pips)
input int    InpSbCooldownSec      = 10;    // Cooldown detik setelah semua posisi close
input int    InpSbMaxPendingAgeSec = 180;   // Auto-refresh grid pending jika diam X detik (0 = OFF)
input bool   InpSbH1CycleEnabled   = true;  // Siklus H1 (ON/OFF): close menit 49, open menit 1
input int    InpSbH1CloseMinute    = 49;    // Menit close & hapus semua order di H1 (default 49)
input int    InpSbH1OpenMinute     = 1;     // Menit open grid baru di H1 (default 1)

//--- 4. Order Engine: BUY LIMIT & SELL LIMIT Bounce
input group "=== 4. ORDER ENGINE (BUY LIMIT & SELL LIMIT) ==="
input double InpLbLotSize          = 0.01;  // Fixed Lot per order
input double InpLbEntryOffsetPips  = 15.0;  // Jarak Buy/Sell Limit dari harga (XAU: 15p | BTC: 150p)
input double InpLbStopLossPips     = 20.0;  // Hard Stop Loss wajib (XAU: 20p | BTC: 200p)
input double InpLbTakeProfitPips   = 35.0;  // Take Profit target (XAU: 35p | BTC: 350p)
input bool   InpLbOcoEnabled       = true;  // OCO: 1 sisi aktif, sisi lawan langsung hapus
input bool   InpLbFollowPrice      = true;  // Smart Pending Trailing mengikuti harga
input double InpLbTrailStartPips   = 12.0;  // Profit pemicu BE + Trailing SL+ (pips)
input double InpLbBeLockPips       = 3.0;   // Kunci SL+ minimal di atas entry (pips)
input double InpLbTrailStepPips    = 8.0;   // Jarak Trailing SL+ di belakang harga (pips)
input int    InpLbCooldownSec      = 15;    // Cooldown detik setelah posisi close
input int    InpLbMaxTradesPerDay  = 0;     // Maksimal trade per hari (0 = unlimited)
input int    InpLbMaxPendingAgeSec = 180;   // Auto-refresh pending jika diam X detik (0 = OFF)

//--- 5. ZS-X Gilingan Recovery — Split Layer (RSI Limit+Stop)
input group "=== 5. ZS-X GILINGAN RECOVERY (SPLIT LAYER) ==="
input double InpGrBaseLot           = 0.01;  // Lot Awal Layer 1 (Normal)
input int    InpGrTfMin             = 1;     // Timeframe RSI (1=M1, 5=M5, 15=M15)
input int    InpGrRsiPeriod         = 3;     // Periode RSI (default 3)
input double InpGrRsiBuyLevel       = 20.0;  // RSI <= 20 -> Pasang BUY LIMIT & BUY STOP
input double InpGrRsiSellLevel      = 75.0;  // RSI >= 75 -> Pasang SELL LIMIT & SELL STOP
input double InpGrPendingOffsetPips = 5.0;   // Jarak Limit/Stop dari harga (XAU: 5p | BTC: 50p)
input double InpGrLayerStepUSD      = 0.55;  // Jarak Antar Layer Normal (XAU: 0.55 | BTC: 60 USD)
input double InpGrRecLayerStepUSD   = 1.10;  // Jarak Antar Layer Recovery (XAU: 1.10 | BTC: 120 USD)
input int    InpGrMaxLayers         = 5;     // Maksimal Layer & Pembagi Lot Recovery (default 5)
input double InpGrMaxLot            = 1.00;  // Batas Aman Max Lot Recovery (lewat -> reset baseLot)
input double InpGrCutLossStepUSD    = 1.10;  // Cut Loss Jarak setelah Max Layer (USD, 0 = OFF)
input double InpGrRecTriggerPips    = 6.0;   // Trigger Muncul TP & SL+ di Atas BEP+Hutang (Pips)
input double InpGrTpPips            = 10.0;  // Target TP Bersih di Atas BEP Recovery (Pips)
input double InpGrSlPlusLockPips    = 2.0;   // Kunci SL+ Minimal di Atas BEP Recovery (Pips)
input double InpGrSlPlusTrailPips   = 4.0;   // Jarak Trailing SL+ Mengikuti Harga (Pips)
input int    InpGrCooldownSec       = 3;     // Jeda Detik Setelah Profit

//--- 6. RSI 99-9 (Hook + Progressive Step + Layer Cooldown + Trailing TP)
input group "=== 6. MODUL RSI 99-9 (ANTI-FALLING KNIFE) ==="
input double InpR9BaseLot        = 0.01;  // Lot per posisi
input int    InpR9TfMin          = 1;     // Timeframe RSI (1=M1, 5=M5, 15=M15)
input int    InpR9RsiPeriod      = 3;     // Periode RSI (default 3)
input double InpR9RsiBuyLevel    = 5.0;   // Entry BUY pertama (default 5)
input double InpR9RsiBuyReentry  = 1.0;   // Re-entry BUY setelah reset (default 1)
input double InpR9RsiResetLevel  = 50.0;  // Level Reset/Re-arm di tengah (default 50)
input double InpR9RsiSellLevel   = 95.0;  // Entry SELL pertama (default 95)
input double InpR9RsiSellReentry = 99.0;  // Re-entry SELL setelah reset (default 99)
input double InpR9HookDelta      = 2.0;   // Konfirmasi pantulan RSI (0 = langsung tanpa tunggu)
input int    InpR9MaxLayers      = 5;     // Maksimal layer open (default 5)
input double InpR9LayerStepUSD   = 0.55;  // Jarak minimal awal antar layer (XAU: 0.55 | BTC: 60)
input double InpR9StepMultiplier = 1.5;   // Pengali jarak layer makin melebar (default 1.5x)
input double InpR9DeepStepUSD    = 2.5;   // Jalur 2 Deep Averaging tanpa reset (XAU: 2.5 | BTC: 250, 0=OFF)
input int    InpR9LayerCooldown  = 60;    // Jeda detik minimal antar layer (default 60 dtk)
input double InpR9TrailStartPips = 10.0;  // Profit pemicu Trailing TP/SL+ (XAU: 10p | BTC: 100p)
input double InpR9TrailDistPips  = 5.0;   // Jarak Trailing TP/SL+ (XAU: 5p | BTC: 50p)
input int    InpR9CooldownSec    = 3;     // Jeda detik setelah semua posisi close

//--- 7. OB Star (SMC Order Block + BOS/CHoCH + FVG + Liquidity Sweep)
input group "=== 7. MODUL OB STAR (SMC LIMIT) ==="
input int    InpObTfMin       = 15;   // Timeframe analisis (15=M15, 5=M5, 60=H1)
input int    InpObSwingLen    = 5;    // Panjang swing kiri/kanan (default 5)
input int    InpObLookback    = 200;  // Jumlah candle dianalisis (default 200)
input int    InpObMinStars    = 2;    // Minimal bintang OB (1-3)
input double InpObRiskPct     = 1.0;  // Risiko per posisi (% balance)
input double InpObFixedLot    = 0.0;  // Fixed Lot (0 = pakai Risk %)
input double InpObMinRR       = 2.0;  // RR minimal ke target likuiditas
input double InpObSlBufferATR = 0.10; // Tambahan jarak SL (x ATR14)
input int    InpObExpiryBars  = 32;   // Limit order batal setelah N candle
input double InpObBeAtRR      = 1.0;  // Pindah SL ke BE+ saat profit X*R (0=OFF)
input bool   InpObRrFallback  = true; // Fallback TP minRR jika tak ada likuiditas

//--- 8. RSI Zone 15/85 (BUY/FULL BUY, SELL/FULL SELL -> TP RSI 50)
input group "=== 8. MODUL RSI ZONE 15/85 (TP RSI 50) ==="
input double InpZnBaseLot         = 0.01; // Lot per layer
input int    InpZnTfMin           = 1;    // Timeframe RSI (1=M1, 5=M5, 15=M15)
input int    InpZnRsiPeriod       = 14;   // Periode RSI (default 14)
input double InpZnBuyLevel        = 15.0; // Zona BUY cicil (default 15)
input double InpZnFullBuyLevel    = 10.0; // Zona FULL BUY (default 10)
input double InpZnSellLevel       = 85.0; // Zona SELL cicil (default 85)
input double InpZnFullSellLevel   = 90.0; // Zona FULL SELL (default 90)
input double InpZnTpLevel         = 50.0; // Level TP garis tengah (default 50)
input int    InpZnMaxNormalLayers = 4;    // Maks layer zona normal (15/85)
input int    InpZnMaxTotalLayers  = 8;    // Maks total layer saat FULL (10/90)
input double InpZnLayerStepUSD    = 1.0;  // Jarak minimal antar layer (XAU: 1.0 | BTC: 100)
input int    InpZnLayerCooldown   = 15;   // Jeda detik minimal antar layer
input double InpZnMinProfitMoney  = 0.0;  // Min profit basket saat TP RSI 50
input int    InpZnCooldownSec     = 5;    // Jeda detik setelah semua posisi close

//--- 9. MACD Zone 5/10/85/90 (Market + Limit -> TP 50)
input group "=== 9. MODUL MACD ZONE 5/10/85/90 ==="
input double InpMcBaseLot        = 0.01; // Lot per posisi & limit order
input int    InpMcTfMin          = 15;   // Timeframe MACD (15=M15, 5=M5, 1=M1)
input int    InpMcFastEMA        = 12;   // MACD Fast EMA
input int    InpMcSlowEMA        = 26;   // MACD Slow EMA
input int    InpMcSignalSMA      = 9;    // MACD Signal SMA
input int    InpMcNormBars       = 120;  // Lookback bar skala 0-100 (0 = 50.00)
input double InpMcBuyLevel       = 10.0; // Garis BUY + Buy Limit (default 10)
input double InpMcDeepBuyLevel   = 5.0;  // Garis BUY + Buy Limit dalam (default 5)
input double InpMcSellLevel      = 85.0; // Garis SELL + Sell Limit (default 85)
input double InpMcDeepSellLevel  = 90.0; // Garis SELL + Sell Limit dalam (default 90)
input double InpMcTpLevel        = 50.0; // Garis TP tengah (default 50)
input int    InpMcLimitLayers    = 4;    // Jumlah pending Limit per sinyal (0=market saja)
input double InpMcLimitStepUSD   = 1.0;  // Jarak antar Limit USD (XAU: 1.0 | BTC: 100)
input int    InpMcMaxTotalLayers = 10;   // Maks total posisi + limit per sisi
input double InpMcMinProfitMoney = 0.0;  // Min profit basket saat TP di 50
input int    InpMcCooldownSec    = 5;    // Jeda detik setelah semua posisi close

//--- Global Objects & State
CTrade                g_trade;
CModStopBreakout      g_modStop;
CModLimitGrid         g_modLimit;
CModGilinganRecovery  g_modGilingRec;
CModRsi999            g_modRsi999;
CModObStar            g_modObStar;
CModRsiZone           g_modRsiZone;
CModMacdZone          g_modMacdZone;

ZSXRemoteConfig  g_cfg;
ZSXTelemetry     g_tel;

ENUM_ZSX_MODULE  g_activeModule          = MOD_STOP_BREAKOUT;
ENUM_ZSX_STATE   g_state                 = STATE_RUNNING;
string           g_stateReason           = "";
bool             g_equityGuardTriggered  = false;
long             g_lastAckCommandId      = 0;
string           g_gvTargetDayKey        = "";
string           g_gvTargetValKey        = "";
string           g_gvStartBalKey         = "";
int              g_dailyTargetReachedDay = 0;
double           g_dailyTargetHitAmount  = 0.0;
double           g_startBalance          = 0.0;
string           g_startDateStr          = "";

int GetLocalDayKey(int utcOffsetHours)
{
   datetime localNow = TimeGMT() + utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);
   return dt.year * 10000 + dt.mon * 100 + dt.day;
}

void ComputeTradeStats(int &todayTrades, int &todayWins, double &todayProfit,
                       int &allTrades, int &allWins, double &allProfit)
{
   todayTrades = 0; todayWins = 0; todayProfit = 0.0;
   allTrades   = 0; allWins   = 0; allProfit   = 0.0;

   datetime nowServer      = TimeCurrent();
   datetime nowGMT         = TimeGMT();
   long     serverMinusGMT = (long)nowServer - (long)nowGMT;

   datetime localNow = nowGMT + g_cfg.schedule.utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime localMidnightServer = (datetime)((long)(StructToTime(dt) - g_cfg.schedule.utcOffsetHours * 3600) + serverMinusGMT);

   if(!HistorySelect(0, nowServer + 60))
      return;

   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket == 0) continue;
      if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != InpMagicNumber) continue;

      ENUM_DEAL_TYPE dtype = (ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

      double net = HistoryDealGetDouble(dealTicket, DEAL_PROFIT) +
                   HistoryDealGetDouble(dealTicket, DEAL_SWAP) +
                   HistoryDealGetDouble(dealTicket, DEAL_COMMISSION) +
                   HistoryDealGetDouble(dealTicket, DEAL_FEE);

      datetime dTime = (datetime)HistoryDealGetInteger(dealTicket, DEAL_TIME);
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket, DEAL_ENTRY);

      allProfit += net;
      if(dTime >= localMidnightServer)
         todayProfit += net;

      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
      {
         allTrades++;
         if(net > 0.0) allWins++;
         if(dTime >= localMidnightServer)
         {
            todayTrades++;
            if(net > 0.0) todayWins++;
         }
      }
   }
}

string BuildActivePositionsJson()
{
   int    digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   string out    = "[";
   int    added  = 0;
   int    total  = PositionsTotal();
   for(int i = 0; i < total && added < 8; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double vol   = PositionGetDouble(POSITION_VOLUME);
      double px    = PositionGetDouble(POSITION_PRICE_OPEN);
      double pl    = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      if(added > 0) out += ",";
      out += "{\"side\":\"" + (side == POSITION_TYPE_BUY ? "BUY" : "SELL") + "\",";
      out += "\"lot\":" + DoubleToString(vol, 2) + ",";
      out += "\"price\":" + DoubleToString(px, digits) + ",";
      out += "\"profit\":" + DoubleToString(pl, 2) + "}";
      added++;
   }
   out += "]";
   return out;
}

void LoadDefaultConfigFromInputs()
{
   g_cfg.power               = true;
   g_cfg.stopMode            = STOP_SAFE;
   g_cfg.targetModule        = InpDefaultModule;
   g_cfg.maxSpreadPoints     = InpMaxSpreadPoints;

   g_cfg.dailyTargetEnabled  = InpDailyTargetEnabled;
   g_cfg.dailyTargetUSC      = InpDailyTargetUSC;
   g_cfg.layerCloseMinLayers = InpLayerCloseMinLayers;
   g_cfg.layerClosePct       = InpLayerClosePct;

   g_cfg.equityGuardEnabled  = InpEquityGuardEnabled;
   g_cfg.equityGuardMaxDDPct = InpEquityGuardMaxDD;
   g_cfg.equityGuardAction   = InpEquityGuardAction;

   g_cfg.schedule.enabled        = InpScheduleEnabled;
   g_cfg.schedule.utcOffsetHours = InpUtcOffsetHours;
   g_cfg.schedule.startHour      = 7;
   g_cfg.schedule.startMinute    = 0;
   g_cfg.schedule.endHour        = 19;
   g_cfg.schedule.endMinute      = 0;
   ZSX_ParseHHMM(InpScheduleStart, g_cfg.schedule.startHour, g_cfg.schedule.startMinute);
   ZSX_ParseHHMM(InpScheduleEnd,   g_cfg.schedule.endHour,   g_cfg.schedule.endMinute);

   g_cfg.stopBreakout.lotSize          = InpSbLotSize;
   g_cfg.stopBreakout.layersPerSide    = InpSbLayersPerSide;
   g_cfg.stopBreakout.entryOffsetPips  = InpSbEntryOffsetPips;
   g_cfg.stopBreakout.gridStepPips     = InpSbGridStepPips;
   g_cfg.stopBreakout.stopLossPips     = InpSbStopLossPips;
   g_cfg.stopBreakout.takeProfitPips   = InpSbTakeProfitPips;
   g_cfg.stopBreakout.basketTpMoney    = InpSbBasketTpMoney;
   g_cfg.stopBreakout.basketSlMoney    = InpSbBasketSlMoney;
   g_cfg.stopBreakout.ocoEnabled       = InpSbOcoEnabled;
   g_cfg.stopBreakout.trailStartPips   = InpSbTrailStartPips;
   g_cfg.stopBreakout.beLockPips       = InpSbBeLockPips;
   g_cfg.stopBreakout.trailStepPips    = InpSbTrailStepPips;
   g_cfg.stopBreakout.cooldownSec      = InpSbCooldownSec;
   g_cfg.stopBreakout.maxPendingAgeSec = InpSbMaxPendingAgeSec;
   g_cfg.stopBreakout.h1CycleEnabled   = InpSbH1CycleEnabled;
   g_cfg.stopBreakout.h1CloseMinute    = InpSbH1CloseMinute;
   g_cfg.stopBreakout.h1OpenMinute     = InpSbH1OpenMinute;

   g_cfg.limitBounce.lotSize          = InpLbLotSize;
   g_cfg.limitBounce.entryOffsetPips  = InpLbEntryOffsetPips;
   g_cfg.limitBounce.stopLossPips     = InpLbStopLossPips;
   g_cfg.limitBounce.takeProfitPips   = InpLbTakeProfitPips;
   g_cfg.limitBounce.ocoEnabled       = InpLbOcoEnabled;
   g_cfg.limitBounce.followPrice      = InpLbFollowPrice;
   g_cfg.limitBounce.trailStartPips   = InpLbTrailStartPips;
   g_cfg.limitBounce.beLockPips       = InpLbBeLockPips;
   g_cfg.limitBounce.trailStepPips    = InpLbTrailStepPips;
   g_cfg.limitBounce.cooldownSec      = InpLbCooldownSec;
   g_cfg.limitBounce.maxTradesPerDay  = InpLbMaxTradesPerDay;
   g_cfg.limitBounce.maxPendingAgeSec = InpLbMaxPendingAgeSec;

   g_cfg.rsi999.baseLot             = InpR9BaseLot;
   g_cfg.rsi999.timeframeMinutes    = InpR9TfMin;
   g_cfg.rsi999.rsiPeriod           = InpR9RsiPeriod;
   g_cfg.rsi999.rsiBuyLevel         = InpR9RsiBuyLevel;
   g_cfg.rsi999.rsiBuyReentryLevel  = InpR9RsiBuyReentry;
   g_cfg.rsi999.rsiResetLevel       = InpR9RsiResetLevel;
   g_cfg.rsi999.rsiSellLevel        = InpR9RsiSellLevel;
   g_cfg.rsi999.rsiSellReentryLevel = InpR9RsiSellReentry;
   g_cfg.rsi999.rsiHookDelta        = InpR9HookDelta;
   g_cfg.rsi999.maxLayers           = InpR9MaxLayers;
   g_cfg.rsi999.layerStepUSD        = InpR9LayerStepUSD;
   g_cfg.rsi999.stepMultiplier      = InpR9StepMultiplier;
   g_cfg.rsi999.deepStepUSD         = InpR9DeepStepUSD;
   g_cfg.rsi999.layerCooldownSec    = InpR9LayerCooldown;
   g_cfg.rsi999.trailStartPips      = InpR9TrailStartPips;
   g_cfg.rsi999.trailDistancePips   = InpR9TrailDistPips;
   g_cfg.rsi999.cooldownSec         = InpR9CooldownSec;

   g_cfg.gilingRec.baseLot              = InpGrBaseLot;
   g_cfg.gilingRec.timeframeMinutes     = InpGrTfMin;
   g_cfg.gilingRec.rsiPeriod            = InpGrRsiPeriod;
   g_cfg.gilingRec.rsiBuyLevel          = InpGrRsiBuyLevel;
   g_cfg.gilingRec.rsiSellLevel         = InpGrRsiSellLevel;
   g_cfg.gilingRec.pendingOffsetPips    = InpGrPendingOffsetPips;
   g_cfg.gilingRec.layerStepUSD         = InpGrLayerStepUSD;
   g_cfg.gilingRec.recoveryLayerStepUSD = InpGrRecLayerStepUSD;
   g_cfg.gilingRec.maxLayers            = InpGrMaxLayers;
   g_cfg.gilingRec.maxLot               = InpGrMaxLot;
   g_cfg.gilingRec.cutLossStepUSD       = InpGrCutLossStepUSD;
   g_cfg.gilingRec.recoveryTriggerPips  = InpGrRecTriggerPips;
   g_cfg.gilingRec.tpPips               = InpGrTpPips;
   g_cfg.gilingRec.slPlusLockPips       = InpGrSlPlusLockPips;
   g_cfg.gilingRec.slPlusTrailPips      = InpGrSlPlusTrailPips;
   g_cfg.gilingRec.cooldownSec          = InpGrCooldownSec;

   g_cfg.obStar.timeframeMinutes = InpObTfMin;
   g_cfg.obStar.swingLen         = InpObSwingLen;
   g_cfg.obStar.lookbackBars     = InpObLookback;
   g_cfg.obStar.minStars         = InpObMinStars;
   g_cfg.obStar.riskPct          = InpObRiskPct;
   g_cfg.obStar.fixedLot         = InpObFixedLot;
   g_cfg.obStar.minRR            = InpObMinRR;
   g_cfg.obStar.slBufferATR      = InpObSlBufferATR;
   g_cfg.obStar.expiryBars       = InpObExpiryBars;
   g_cfg.obStar.beAtRR           = InpObBeAtRR;
   g_cfg.obStar.rrFallback       = InpObRrFallback;

   g_cfg.rsiZone.baseLot          = InpZnBaseLot;
   g_cfg.rsiZone.timeframeMinutes = InpZnTfMin;
   g_cfg.rsiZone.rsiPeriod        = InpZnRsiPeriod;
   g_cfg.rsiZone.buyLevel         = InpZnBuyLevel;
   g_cfg.rsiZone.fullBuyLevel     = InpZnFullBuyLevel;
   g_cfg.rsiZone.sellLevel        = InpZnSellLevel;
   g_cfg.rsiZone.fullSellLevel    = InpZnFullSellLevel;
   g_cfg.rsiZone.tpLevel          = InpZnTpLevel;
   g_cfg.rsiZone.maxNormalLayers  = InpZnMaxNormalLayers;
   g_cfg.rsiZone.maxTotalLayers   = InpZnMaxTotalLayers;
   g_cfg.rsiZone.layerStepUSD     = InpZnLayerStepUSD;
   g_cfg.rsiZone.layerCooldownSec = InpZnLayerCooldown;
   g_cfg.rsiZone.minProfitMoney   = InpZnMinProfitMoney;
   g_cfg.rsiZone.cooldownSec      = InpZnCooldownSec;

   g_cfg.macdZone.baseLot          = InpMcBaseLot;
   g_cfg.macdZone.timeframeMinutes = InpMcTfMin;
   g_cfg.macdZone.fastEMA          = InpMcFastEMA;
   g_cfg.macdZone.slowEMA          = InpMcSlowEMA;
   g_cfg.macdZone.signalSMA        = InpMcSignalSMA;
   g_cfg.macdZone.normBars         = InpMcNormBars;
   g_cfg.macdZone.buyLevel         = InpMcBuyLevel;
   g_cfg.macdZone.deepBuyLevel     = InpMcDeepBuyLevel;
   g_cfg.macdZone.sellLevel        = InpMcSellLevel;
   g_cfg.macdZone.deepSellLevel    = InpMcDeepSellLevel;
   g_cfg.macdZone.tpLevel          = InpMcTpLevel;
   g_cfg.macdZone.limitLayers      = InpMcLimitLayers;
   g_cfg.macdZone.limitStepUSD     = InpMcLimitStepUSD;
   g_cfg.macdZone.maxTotalLayers   = InpMcMaxTotalLayers;
   g_cfg.macdZone.minProfitMoney   = InpMcMinProfitMoney;
   g_cfg.macdZone.cooldownSec      = InpMcCooldownSec;

   if(InpAutoBtcPreset && ZSX_IsBtcSymbol(_Symbol))
   {
      g_cfg.maxSpreadPoints                = 6000.0;
      g_cfg.stopBreakout.entryOffsetPips   = 50.0;
      g_cfg.stopBreakout.gridStepPips      = 30.0;
      g_cfg.stopBreakout.trailStartPips    = 80.0;
      g_cfg.stopBreakout.beLockPips        = 20.0;
      g_cfg.stopBreakout.trailStepPips     = 40.0;
      g_cfg.limitBounce.entryOffsetPips    = 150.0;
      g_cfg.limitBounce.stopLossPips       = 200.0;
      g_cfg.limitBounce.takeProfitPips     = 350.0;
      g_cfg.limitBounce.trailStartPips     = 120.0;
      g_cfg.limitBounce.beLockPips         = 30.0;
      g_cfg.limitBounce.trailStepPips      = 80.0;
      g_cfg.rsi999.layerStepUSD            = 60.0;
      g_cfg.rsi999.deepStepUSD             = 250.0;
      g_cfg.rsi999.trailStartPips          = 100.0;
      g_cfg.rsi999.trailDistancePips       = 50.0;
      g_cfg.rsiZone.layerStepUSD           = 100.0;
      g_cfg.macdZone.limitStepUSD          = 100.0;
      g_cfg.gilingRec.baseLot              = 0.01;
      g_cfg.gilingRec.pendingOffsetPips    = 50.0;
      g_cfg.gilingRec.layerStepUSD         = 60.0;
      g_cfg.gilingRec.recoveryLayerStepUSD = 120.0;
      g_cfg.gilingRec.cutLossStepUSD       = 120.0;
      g_cfg.gilingRec.recoveryTriggerPips  = 60.0;
      g_cfg.gilingRec.tpPips               = 120.0;
      g_cfg.gilingRec.slPlusLockPips       = 25.0;
      g_cfg.gilingRec.slPlusTrailPips      = 45.0;
   }

   g_cfg.pendingCommandId   = 0;
   g_cfg.pendingCommandType = "";
}

void RefreshTelemetry()
{
   int    bCnt = 0, sCnt = 0, pCnt = 0;
   double bLots = 0.0, sLots = 0.0, fltPL = 0.0;
   ZSX_CountExposure(_Symbol, InpMagicNumber, bCnt, sCnt, bLots, sLots, fltPL, pCnt);

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double dd  = (bal > 0.0 && fltPL < 0.0) ? (-fltPL / bal * 100.0) : 0.0;

   int tTrades = 0, tWins = 0, aTrades = 0, aWins = 0;
   double tProf = 0.0, aProf = 0.0;
   ComputeTradeStats(tTrades, tWins, tProf, aTrades, aWins, aProf);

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
   g_tel.todayProfit          = tProf;
   g_tel.todayTrades          = tTrades;
   g_tel.todayWins            = tWins;
   g_tel.allTimeProfit        = aProf;
   g_tel.allTimeTrades        = aTrades;
   g_tel.allTimeWins          = aWins;
   g_tel.startBalance         = (g_startBalance > 0.0) ? g_startBalance : bal;
   g_tel.startDate            = g_startDateStr;
   g_tel.buyStopPrice         = (g_activeModule == MOD_STOP_BREAKOUT) ? g_modStop.GetBuyStopPrice() : 0.0;
   g_tel.sellStopPrice        = (g_activeModule == MOD_STOP_BREAKOUT) ? g_modStop.GetSellStopPrice() : 0.0;
   g_tel.buyLimitPrice        = (g_activeModule == MOD_LIMIT_BOUNCE)  ? g_modLimit.GetBuyLimitPrice()
                              : (g_activeModule == MOD_OB_STAR)       ? g_modObStar.GetBuyLimitPrice()
                              : (g_activeModule == MOD_MACD_ZONE)     ? g_modMacdZone.GetBuyLimitPrice() : 0.0;
   g_tel.sellLimitPrice       = (g_activeModule == MOD_LIMIT_BOUNCE)  ? g_modLimit.GetSellLimitPrice()
                              : (g_activeModule == MOD_OB_STAR)       ? g_modObStar.GetSellLimitPrice()
                              : (g_activeModule == MOD_MACD_ZONE)     ? g_modMacdZone.GetSellLimitPrice() : 0.0;
   g_tel.cooldownLeftSec      = (g_activeModule == MOD_STOP_BREAKOUT) ? g_modStop.GetCooldownLeft()
                              : (g_activeModule == MOD_LIMIT_BOUNCE)  ? g_modLimit.GetCooldownLeft() : 0;
   g_tel.activePositionsJson  = BuildActivePositionsJson();
   g_tel.openBuyCount         = bCnt;
   g_tel.openSellCount        = sCnt;
   g_tel.pendingCount         = pCnt;
   g_tel.openBuyLots          = bLots;
   g_tel.openSellLots         = sLots;
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
}

void ProcessPendingCommand()
{
   if(g_cfg.pendingCommandId <= 0 || g_cfg.pendingCommandId <= g_lastAckCommandId)
      return;

   if(g_cfg.pendingCommandType == "CLOSE_ALL")
   {
      int delOrd = ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      int clsPos = ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
      g_modStop.ResetState();
      g_modLimit.ResetState();
      g_modRsi999.ResetState();
      g_modObStar.ResetState();
      g_modRsiZone.ResetState();
      g_modMacdZone.ResetState();
      g_modGilingRec.ResetRecoveryState();
      g_cfg.power    = false;
      g_cfg.stopMode = STOP_HARD_LOCK;
      g_state        = STATE_HARD_LOCK;
      g_stateReason  = "Emergency Close All dari Dashboard";
      PrintFormat("[ZS-X CMD] CLOSE_ALL dieksekusi: %d pending dihapus, %d posisi ditutup.", delOrd, clsPos);
   }
   else if(g_cfg.pendingCommandType == "RESET_GUARD")
   {
      g_equityGuardTriggered = false;
      g_modStop.ResetState();
      g_modLimit.ResetState();
      g_modRsi999.ResetState();
      g_modObStar.ResetState();
      g_modRsiZone.ResetState();
      g_modMacdZone.ResetState();
      g_modGilingRec.ResetRecoveryState();
      g_stateReason = "Equity Guard di-reset oleh user";
      Print("[ZS-X CMD] Equity Guard di-reset dari Dashboard.");
   }

   g_lastAckCommandId = g_cfg.pendingCommandId;
}

void RenderHud()
{
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   string modLine = (g_activeModule == MOD_STOP_BREAKOUT) ? g_modStop.GetHudLine()
                  : (g_activeModule == MOD_LIMIT_BOUNCE)  ? g_modLimit.GetHudLine()
                  : (g_activeModule == MOD_RSI_99_9)      ? g_modRsi999.GetHudLine()
                  : (g_activeModule == MOD_OB_STAR)       ? g_modObStar.GetHudLine()
                  : (g_activeModule == MOD_RSI_ZONE)      ? g_modRsiZone.GetHudLine()
                  : (g_activeModule == MOD_MACD_ZONE)     ? g_modMacdZone.GetHudLine()
                  : g_modGilingRec.GetHudLine();
   ZSX_UpdateHud(g_tel, g_cfg, modLine);
}

int OnInit()
{
   int devPts = ZSX_IsBtcSymbol(_Symbol) ? MathMax(InpSlippagePoints, 300) : InpSlippagePoints;
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(devPts);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   LoadDefaultConfigFromInputs();

   string gvPrefix   = StringFormat("ZSX_%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvTargetDayKey  = gvPrefix + "_TGTDAY";
   g_gvTargetValKey  = gvPrefix + "_TGTVAL";
   g_gvStartBalKey   = gvPrefix + "_STARTBAL";

   g_activeModule          = g_cfg.targetModule;
   g_dailyTargetReachedDay = 0;
   g_dailyTargetHitAmount  = 0.0;

   if(InpStartBalance > 0.0)
      g_startBalance = InpStartBalance;
   else if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvStartBalKey))
      g_startBalance = GlobalVariableGet(g_gvStartBalKey);
   else
   {
      g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      if(!MQLInfoInteger(MQL_TESTER) && g_startBalance > 0.0)
         GlobalVariableSet(g_gvStartBalKey, g_startBalance);
   }

   MqlDateTime sdt;
   TimeToStruct(TimeGMT() + g_cfg.schedule.utcOffsetHours * 3600, sdt);
   g_startDateStr = StringFormat("%04d-%02d-%02d", sdt.year, sdt.mon, sdt.day);

   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvTargetDayKey))
   {
      g_dailyTargetReachedDay = (int)GlobalVariableGet(g_gvTargetDayKey);
      if(GlobalVariableCheck(g_gvTargetValKey))
         g_dailyTargetHitAmount = GlobalVariableGet(g_gvTargetValKey);
   }

   g_modStop.Init(_Symbol, InpMagicNumber);
   g_modLimit.Init(_Symbol, InpMagicNumber);
   g_modRsi999.Init(_Symbol, InpMagicNumber);
   g_modObStar.Init(_Symbol, InpMagicNumber);
   g_modRsiZone.Init(_Symbol, InpMagicNumber);
   g_modMacdZone.Init(_Symbol, InpMagicNumber);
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
   PrintFormat("[ZS-X] Master EA v7.20 aktif pada %s (Modul: %s) | Magic: %I64d",
               _Symbol, ModuleToLabel(g_activeModule), InpMagicNumber);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   g_modRsi999.Deinit();
   g_modObStar.Deinit();
   g_modRsiZone.Deinit();
   g_modMacdZone.Deinit();
   g_modGilingRec.Deinit();
   Comment("");
}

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

   if(g_activeModule == MOD_STOP_BREAKOUT) { g_modStop.OnDealClosed(); return; }
   if(g_activeModule == MOD_LIMIT_BOUNCE)  { g_modLimit.OnDealClosed(); return; }
   if(g_activeModule == MOD_RSI_99_9)      { g_modRsi999.OnDealClosed(); return; }
   if(g_activeModule == MOD_OB_STAR)       { g_modObStar.OnDealClosed(); return; }
   if(g_activeModule == MOD_RSI_ZONE)      { g_modRsiZone.OnDealClosed(); return; }
   if(g_activeModule == MOD_MACD_ZONE)     { g_modMacdZone.OnDealClosed(); return; }

   double netProfit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
                      HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                      HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double dealVol   = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   int    remOpen   = ZSX_CountTotalPositions(_Symbol, InpMagicNumber);

   bool locked = (!g_cfg.power && g_cfg.stopMode == STOP_HARD_LOCK) ||
                 g_equityGuardTriggered ||
                 (g_state == STATE_TARGET_HIT);
   g_modGilingRec.OnDealClosed(netProfit, dealVol, remOpen, g_cfg.gilingRec, !locked);
}

void OnTick()
{
   RefreshTelemetry();
   int  openPos  = g_tel.openBuyCount + g_tel.openSellCount;
   bool spreadOk = (g_cfg.maxSpreadPoints <= 0.0 || g_tel.spreadPoints <= g_cfg.maxSpreadPoints);

   // Graceful module switch ketika 0 posisi aktif
   if(openPos == 0 && g_cfg.targetModule != g_activeModule)
   {
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      g_modStop.ResetState();
      g_modLimit.ResetState();
      g_modRsi999.ResetState();
      g_modObStar.ResetState();
      g_modRsiZone.ResetState();
      g_modMacdZone.ResetState();
      g_activeModule = g_cfg.targetModule;
      PrintFormat("[ZS-X] Modul aktif beralih ke: %s", ModuleToLabel(g_activeModule));
   }

   // 1. PRIORITAS TERTINGGI: Equity Guard
   if(g_cfg.equityGuardEnabled && !g_equityGuardTriggered &&
      g_cfg.equityGuardMaxDDPct > 0.0 && g_tel.drawdownPct >= g_cfg.equityGuardMaxDDPct)
   {
      g_equityGuardTriggered = true;
      g_state                = STATE_EQUITY_GUARD;
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(g_cfg.equityGuardAction == GUARD_CLOSE_AND_LOCK)
      {
         ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
         g_modStop.ResetState();
         g_modLimit.ResetState();
         g_modRsi999.ResetState();
         g_modObStar.ResetState();
         g_modRsiZone.ResetState();
         g_modMacdZone.ResetState();
         g_modGilingRec.ResetRecoveryState();
         g_stateReason = StringFormat("Max DD %.2f%% tercapai -> Close All & Lock", g_tel.drawdownPct);
      }
      else
      {
         g_stateReason = StringFormat("Max DD %.2f%% tercapai -> Kunci Penuh", g_tel.drawdownPct);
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

   // 2. TARGET PROFIT HARIAN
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

      bool hitNow = (g_tel.todayProfit >= g_cfg.dailyTargetUSC ||
                     (g_tel.todayProfit + g_tel.floatingPL) >= g_cfg.dailyTargetUSC);

      if(hitNow && g_dailyTargetReachedDay != todayKey)
      {
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            RefreshTelemetry();
            openPos = g_tel.openBuyCount + g_tel.openSellCount;
         }

         if(openPos == 0)
         {
            g_dailyTargetReachedDay = todayKey;
            g_dailyTargetHitAmount  = g_cfg.dailyTargetUSC;
            g_modStop.ResetState();
            g_modLimit.ResetState();
            g_modRsi999.ResetState();
            g_modObStar.ResetState();
            g_modRsiZone.ResetState();
            g_modMacdZone.ResetState();
            g_modGilingRec.ResetRecoveryState();
            if(!MQLInfoInteger(MQL_TESTER))
            {
               GlobalVariableSet(g_gvTargetDayKey, (double)g_dailyTargetReachedDay);
               GlobalVariableSet(g_gvTargetValKey, g_dailyTargetHitAmount);
            }
            PrintFormat("[ZS-X TARGET HARIAN] Target %.2f tercapai! -> Auto Close All & Stop (Net %.2f).",
                        g_cfg.dailyTargetUSC, g_tel.todayProfit);
         }
         else
         {
            g_state       = STATE_TARGET_HIT;
            g_stateReason = StringFormat("Target %.0f -> RETRY CLOSE (%d pos sisa!)", g_cfg.dailyTargetUSC, openPos);
            PrintFormat("[ZS-X TARGET HARIAN] Masih %d posisi belum tertutup, akan retry tick berikutnya!", openPos);
            RenderHud();
            return;
         }
      }

      if(g_dailyTargetReachedDay == todayKey)
      {
         g_state = STATE_TARGET_HIT;
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_modStop.ResetState();
            g_modLimit.ResetState();
            g_modRsi999.ResetState();
            g_modObStar.ResetState();
            g_modRsiZone.ResetState();
            g_modMacdZone.ResetState();
            g_modGilingRec.ResetRecoveryState();
            RefreshTelemetry();
         }
         g_stateReason = StringFormat("Target %.0f tercapai (Net %.2f)", g_cfg.dailyTargetUSC, g_tel.todayProfit);
         RenderHud();
         return;
      }

      // 2b. QUICK-CLOSE: Saat >= N layer terbuka & profit floating >= X% dari Target Harian
      if(g_cfg.layerCloseMinLayers > 0 && g_cfg.layerClosePct > 0.0 && openPos >= g_cfg.layerCloseMinLayers)
      {
         double quickTarget = g_cfg.dailyTargetUSC * (g_cfg.layerClosePct / 100.0);
         if(g_tel.floatingPL >= quickTarget)
         {
            int delOrd = ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
            int clsPos = ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_modStop.ResetState();
            g_modLimit.ResetState();
            g_modRsi999.ResetState();
            g_modObStar.ResetState();
            g_modRsiZone.ResetState();
            g_modMacdZone.ResetState();
            g_modGilingRec.ResetRecoveryState();
            PrintFormat("[ZS-X QUICK CLOSE] %d layer terbuka & Floating +%.2f >= %.1f%% target harian (%.2f) -> Close All instan (%d pos, %d pnd).",
                        openPos, g_tel.floatingPL, g_cfg.layerClosePct, quickTarget, clsPos, delOrd);
            RefreshTelemetry();
            RenderHud();
            return;
         }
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

   // 4. MODE AMAN / DI LUAR JADWAL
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
         g_stateReason = (openPos > 0) ? StringFormat("Mode Aman: kawal %d posisi", openPos)
                                       : "Mode Aman: 0 posisi (Standby)";
      }

      if(openPos > 0)
      {
         if(g_activeModule == MOD_STOP_BREAKOUT)
            g_modStop.OnTick(g_trade, g_cfg.stopBreakout, true, spreadOk, g_tel.todayTrades);
         else if(g_activeModule == MOD_LIMIT_BOUNCE)
            g_modLimit.OnTick(g_trade, g_cfg.limitBounce, true, spreadOk, g_tel.todayTrades);
         else if(g_activeModule == MOD_RSI_99_9)
            g_modRsi999.OnTick(g_trade, g_cfg.rsi999, true, spreadOk);
         else if(g_activeModule == MOD_OB_STAR)
            g_modObStar.OnTick(g_trade, g_cfg.obStar, true, spreadOk);
         else if(g_activeModule == MOD_RSI_ZONE)
            g_modRsiZone.OnTick(g_trade, g_cfg.rsiZone, true, spreadOk);
         else if(g_activeModule == MOD_MACD_ZONE)
            g_modMacdZone.OnTick(g_trade, g_cfg.macdZone, true, spreadOk);
         else
            g_modGilingRec.OnTick(g_trade, g_cfg.gilingRec, true, spreadOk);
      }
      RenderHud();
      return;
   }

   // 5. MODE NORMAL (ONLINE & AKTIF)
   g_state = STATE_RUNNING;
   if(g_activeModule == MOD_STOP_BREAKOUT)
      g_modStop.OnTick(g_trade, g_cfg.stopBreakout, false, spreadOk, g_tel.todayTrades);
   else if(g_activeModule == MOD_LIMIT_BOUNCE)
      g_modLimit.OnTick(g_trade, g_cfg.limitBounce, false, spreadOk, g_tel.todayTrades);
   else if(g_activeModule == MOD_RSI_99_9)
      g_modRsi999.OnTick(g_trade, g_cfg.rsi999, false, spreadOk);
   else if(g_activeModule == MOD_OB_STAR)
      g_modObStar.OnTick(g_trade, g_cfg.obStar, false, spreadOk);
   else if(g_activeModule == MOD_RSI_ZONE)
      g_modRsiZone.OnTick(g_trade, g_cfg.rsiZone, false, spreadOk);
   else if(g_activeModule == MOD_MACD_ZONE)
      g_modMacdZone.OnTick(g_trade, g_cfg.macdZone, false, spreadOk);
   else
      g_modGilingRec.OnTick(g_trade, g_cfg.gilingRec, false, spreadOk);

   if(!spreadOk)
      g_stateReason = StringFormat("Menunggu spread turun (%.1f > %.0f)", g_tel.spreadPoints, g_cfg.maxSpreadPoints);
   else
      g_stateReason = StringFormat("%s aktif", ModuleToLabel(g_activeModule));
   RenderHud();
}
//+------------------------------------------------------------------+
