//+------------------------------------------------------------------+
//|                                                 ZSX_MasterEA.mq5 |
//|           ZS-X Personal Multi-Module Master EA for MT5           |
//|   01: Grid Limit Scalper     | 02: RSI Smart Averaging           |
//|   03: Trend Breakout (SL/TS) | 04: Recovery Hedge (Takeover)     |
//|   05: 4-Part Session Box (Dominasi Body + 3-Layer Dynamic TP)    |
//+------------------------------------------------------------------+
#property copyright "ZS-X Personal EA System"
#property version   "1.21"
#property description "Master EA 5-Modul (Grid Scalper, RSI Averaging, Trend Breakout, Recovery Hedge, 4-Part Box) dengan Graceful Switch, Mode Aman, Equity Guard & Web Dashboard Sync."

#include <Trade\Trade.mqh>
#include "modules/ZSX_Types.mqh"
#include "modules/ZSX_Json.mqh"
#include "modules/ZSX_TradeUtils.mqh"
#include "modules/ZSX_ApiSync.mqh"
#include "modules/ZSX_ModGridScalper.mqh"
#include "modules/ZSX_ModRsiAveraging.mqh"
#include "modules/ZSX_ModTrendBreakout.mqh"
#include "modules/ZSX_ModRecoveryHedge.mqh"
#include "modules/ZSX_ModFourPartBox.mqh"
#include "modules/ZSX_Hud.mqh"

//--- 1. Koneksi Web Dashboard
input group "=== 1. WEB DASHBOARD & SYNC ==="
input string InpServerUrl       = "http://127.0.0.1:3080";     // URL Backend Web Dashboard
input string InpApiKey          = "zsx-personal-key-2026";     // API Key (samakan dengan .env)
input int    InpSyncIntervalSec = 3;                           // Interval sinkronisasi (detik)
input int    InpHttpTimeoutMs   = 3000;                        // Timeout HTTP WebRequest (ms)

//--- 2. Pengaturan Umum & Risiko (juga dipakai untuk Strategy Tester)
input group "=== 2. PENGATURAN UMUM & PROTEKSI ==="
input long                  InpMagicNumber        = 202607;               // Magic Number EA
input ENUM_ZSX_MODULE       InpInitialModule      = MOD_GRID_SCALPER;     // Modul Awal
input double                InpMaxSpreadPoints    = 400.0;                // Max Spread (points - Exness 3 digit: 400)
input int                   InpSlippagePoints     = 30;                   // Max Slippage (points)
input bool                  InpDailyTargetEnabled = true;                 // Aktifkan Target Profit Harian
input double                InpDailyTargetUSC     = 1000.0;               // Target Profit Harian (USC)
input bool                  InpEquityGuardEnabled = true;                 // Aktifkan Equity Guard (Max DD)
input double                InpEquityGuardMaxDD   = 25.0;                 // Max Drawdown (%)
input ENUM_ZSX_GUARD_ACTION InpEquityGuardAction  = GUARD_CLOSE_AND_LOCK; // Aksi saat Equity Guard aktif
input bool                  InpScheduleEnabled    = false;                // Aktifkan Jadwal ON/OFF
input int                   InpUtcOffsetHours     = 7;                    // Zona Waktu Jadwal Global (7 = WIB)
input string                InpScheduleStart      = "07:00";              // Jam Mulai (HH:MM)
input string                InpScheduleEnd        = "19:00";              // Jam Selesai (HH:MM)

//--- 3. Modul 01: Grid Limit Scalper
input group "=== 3. MODUL 01: GRID LIMIT SCALPER ==="
input double InpGridBaseLot           = 0.03; // Lot per Grid Level
input double InpGridStepUSD           = 1.00; // Jarak Grid (satuan harga Gold, misal 1.00)
input double InpGridTpUSD             = 1.00; // Take Profit per Level (satuan harga Gold)
input int    InpGridPendingLevels     = 6;    // Jumlah Antrean Pending per Sisi
input int    InpGridMaxOpenPerSide    = 20;   // Maksimal Posisi Aktif per Sisi
input bool   InpGridAutoTrim          = true; // Aktifkan Auto-Trim (Potong Layer Terjauh)
input int    InpGridAutoTrimMinLayers = 6;    // Mulai Auto-Trim jika Layer >=
input double InpGridAutoTrimBufferUSC = 1.0;  // Buffer Profit Surplus Auto-Trim (USC)

//--- 4. Modul 02: RSI Smart Averaging
input group "=== 4. MODUL 02: RSI SMART AVERAGING ==="
input double InpRsiBaseLot             = 0.03;  // Lot Awal Layer 1
input int    InpRsiTimeframeMin        = 5;     // Timeframe Indikator (1, 5, 15, 30, 60)
input int    InpRsiPeriod              = 14;    // Periode RSI
input double InpRsiOverbought          = 70.0;  // Level RSI Overbought (SELL)
input double InpRsiOversold            = 30.0;  // Level RSI Oversold (BUY)
input bool   InpRsiUseEmaFilter        = true;  // Filter Arah Tren dengan EMA
input int    InpRsiEmaPeriod           = 200;   // Periode EMA Filter
input int    InpRsiAtrPeriod           = 14;    // Periode ATR (Dynamic Step)
input double InpRsiAtrMultiplier       = 1.8;   // Pengali ATR untuk Jarak Layer
input double InpRsiMinStepUSD          = 2.00;  // Jarak Minimal antar Layer (USD)
input double InpRsiLotMultiplier       = 1.25;  // Pengali Lot Halus (disarankan 1.15 - 1.35)
input double InpRsiMaxLot              = 0.25;  // Batas Lot Maksimal per Layer
input int    InpRsiMaxLayersPerSide    = 10;    // Maksimal Layer per Sisi
input double InpRsiBasketTpUSD         = 1.20;  // Basket TP dari Harga Rata-Rata (USD)
input double InpRsiBasketTpUSC         = 0.0;   // Target Basket TP Nominal (0 = pakai USD)
input bool   InpRsiAllowRecoveryInSafe = true;  // Izinkan Recovery Layer saat Mode Aman

//--- 5. Modul 03: Trend Breakout (Non-Grid, SL + Breakeven + Trailing)
input group "=== 5. MODUL 03: TREND BREAKOUT ==="
input double InpTrendBaseLot          = 0.03; // Lot Single-Entry
input int    InpTrendTimeframeMin     = 15;   // Timeframe Breakout (5, 15, 30, 60)
input int    InpTrendLookbackBars     = 20;   // Jumlah Candle Donchian High/Low
input bool   InpTrendUseEmaFilter     = true; // Filter Arah Tren dengan EMA
input int    InpTrendEmaPeriod        = 100;  // Periode EMA Filter
input int    InpTrendAtrPeriod        = 14;   // Periode ATR untuk SL Dinamis
input double InpTrendSlAtrMult        = 1.8;  // Pengali ATR untuk Stop Loss
input double InpTrendMinSlUSD         = 3.00; // Jarak SL Minimal (USD)
input double InpTrendRrRatio          = 2.5;  // Rasio Reward:Risk (TP = SL x Rasio)
input double InpTrendBeTriggerUSD     = 2.50; // Profit Trigger Auto-Breakeven (USD)
input double InpTrendBeLockUSD        = 0.30; // Profit Terkunci saat Breakeven (USD)
input double InpTrendTrailStartUSD    = 4.00; // Profit Trigger Trailing Stop (USD)
input double InpTrendTrailDistUSD     = 2.00; // Jarak Trailing SL (USD)
input int    InpTrendMaxOpenPos       = 1;    // Maksimal Posisi Trend Aktif

//--- 6. Modul 04: Recovery Hedge (Instant Takeover + Hedge + Step-Trim)
input group "=== 6. MODUL 04: RECOVERY HEDGE ==="
input double InpRecHedgeRatio         = 0.50; // Rasio Lot Hedge (0.5 = 50% dari selisih lot)
input double InpRecMaxHedgeLot        = 0.30; // Batas Lot Maksimal per Order Hedge
input int    InpRecMaxHedgeOrders     = 3;    // Maksimal Order Hedge Aktif
input double InpRecTriggerLoss        = 50.0; // Mulai Hedge jika Floating <= -angka ini (0 = langsung)
input double InpRecHedgeTpUSD         = 2.50; // Take Profit Order Hedge ke Trim Pool (USD)
input double InpRecHedgeSlUSD         = 3.50; // Stop Loss Order Hedge (0 = Pure Lock tanpa SL)
input int    InpRecHedgeCooldownSec   = 30;   // Jeda antar Order Hedge (detik)
input double InpRecTrimBuffer         = 1.0;  // Buffer Surplus sebelum Pangkas Layer Terjauh
input double InpRecBasketExitProfit   = 5.0;  // Tutup Semua Serentak jika Total Profit >= angka ini

//--- 7. Modul 05: 4-Part Session Box (Dominasi Box + 3-Layer Dobel)
input group "=== 7. MODUL 05: 4-PART SESSION BOX ==="
input double InpFpBaseLot             = 0.03;    // Lot Layer 1
input double InpFpLotMultiplier       = 2.0;     // Pengali Lot (2.0 = Dobel: 0.03 -> 0.06 -> 0.12)
input double InpFpMaxLot              = 0.50;    // Batas Lot Maksimal per Layer
input int    InpFpMaxLayers           = 3;       // Maksimal Layer per Siklus (default 3)
input int    InpFpTimeframeMin        = 15;      // Timeframe Candle Box (default 15 = M15)
input int    InpFpUtcOffset           = 8;       // Zona Waktu Box (default +8 = WITA / UTC+8)
input string InpFpBoxStart            = "07:00"; // Jam Mulai Box (HH:MM)
input string InpFpBoxEnd              = "23:00"; // Jam Selesai Box (HH:MM)
input string InpFpEntryStart          = "10:00"; // Jam Mulai Entry Siklus Baru (HH:MM)
input string InpFpEntryEnd            = "17:00"; // Jam Batas Entry Siklus Baru (HH:MM)
input double InpFpMinDominancePct     = 51.0;    // Minimal % Dominasi Box (default 51%)
input double InpFpLayer2LossUSC       = 50.0;    // Floating Loss Trigger Layer 2 (default 50 USC)
input double InpFpLayer3LossUSC       = 100.0;   // Floating Loss Trigger Layer 3 (default 100 USC)
input double InpFpLayer2TpPct         = 50.0;    // TP Layer 2 (% Box, default 50%)
input double InpFpLayer3SellTpPct     = 70.0;    // TP Layer 3 SELL (% Box, default 70% | BUY 30%)
input double InpFpMinTpRoomUSD        = 1.00;    // Jarak Minimal ke TP Layer 1 (USD)
input int    InpFpCycleCooldownSec    = 60;      // Jeda Detik setelah TP sebelum Siklus Baru
input bool   InpFpUseEmaFilter        = false;   // Filter Tambahan EMA 20 (opsional)
input int    InpFpEmaPeriod           = 20;      // Periode EMA Filter
input bool   InpFpAllowRecInSafe      = true;    // Izinkan Layer 2/3 saat Mode Aman
input bool   InpFpEnsureProfitTp      = false;   // Paksa TP Minimal di Atas Harga Rata-Rata
input bool   InpFpDrawBoxOnChart      = true;    // Gambar Kotak 4-Part & Garis di Chart MT5

//--- Global Objects & State
CTrade            g_trade;
CModGridScalper   g_modGrid;
CModRsiAveraging  g_modRsi;
CModTrendBreakout g_modTrend;
CModRecoveryHedge g_modRecovery;
CModFourPartBox   g_modFourPart;

ZSXRemoteConfig   g_cfg;
ZSXTelemetry      g_tel;

ENUM_ZSX_MODULE   g_activeModule         = MOD_GRID_SCALPER;
ENUM_ZSX_STATE    g_state                = STATE_RUNNING;
string            g_stateReason          = "";
bool              g_equityGuardTriggered = false;
long              g_lastAckCommandId     = 0;
double            g_trimProfitPool       = 0.0;
string            g_gvModuleKey          = "";

//+------------------------------------------------------------------+
//| Muat konfigurasi awal dari Input EA                              |
//+------------------------------------------------------------------+
void LoadDefaultConfigFromInputs()
{
   g_cfg.power               = true;
   g_cfg.stopMode            = STOP_SAFE;
   g_cfg.targetModule        = InpInitialModule;
   g_cfg.maxSpreadPoints     = InpMaxSpreadPoints;

   g_cfg.dailyTargetEnabled  = InpDailyTargetEnabled;
   g_cfg.dailyTargetUSC      = InpDailyTargetUSC;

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

   g_cfg.grid.baseLot           = InpGridBaseLot;
   g_cfg.grid.gridStepUSD       = InpGridStepUSD;
   g_cfg.grid.takeProfitUSD     = InpGridTpUSD;
   g_cfg.grid.pendingLevels     = InpGridPendingLevels;
   g_cfg.grid.maxOpenPerSide    = InpGridMaxOpenPerSide;
   g_cfg.grid.autoTrimEnabled   = InpGridAutoTrim;
   g_cfg.grid.autoTrimMinLayers = InpGridAutoTrimMinLayers;
   g_cfg.grid.autoTrimBufferUSC = InpGridAutoTrimBufferUSC;

   g_cfg.rsi.baseLot             = InpRsiBaseLot;
   g_cfg.rsi.timeframeMinutes    = InpRsiTimeframeMin;
   g_cfg.rsi.rsiPeriod           = InpRsiPeriod;
   g_cfg.rsi.rsiOverbought       = InpRsiOverbought;
   g_cfg.rsi.rsiOversold         = InpRsiOversold;
   g_cfg.rsi.useEmaFilter        = InpRsiUseEmaFilter;
   g_cfg.rsi.emaPeriod           = InpRsiEmaPeriod;
   g_cfg.rsi.atrPeriod           = InpRsiAtrPeriod;
   g_cfg.rsi.atrMultiplier       = InpRsiAtrMultiplier;
   g_cfg.rsi.minStepUSD          = InpRsiMinStepUSD;
   g_cfg.rsi.lotMultiplier       = InpRsiLotMultiplier;
   g_cfg.rsi.maxLot              = InpRsiMaxLot;
   g_cfg.rsi.maxLayersPerSide    = InpRsiMaxLayersPerSide;
   g_cfg.rsi.basketTpUSD         = InpRsiBasketTpUSD;
   g_cfg.rsi.basketTpUSC         = InpRsiBasketTpUSC;
   g_cfg.rsi.allowRecoveryInSafe = InpRsiAllowRecoveryInSafe;

   g_cfg.trend.baseLot             = InpTrendBaseLot;
   g_cfg.trend.timeframeMinutes    = InpTrendTimeframeMin;
   g_cfg.trend.lookbackBars        = InpTrendLookbackBars;
   g_cfg.trend.useEmaFilter        = InpTrendUseEmaFilter;
   g_cfg.trend.emaPeriod           = InpTrendEmaPeriod;
   g_cfg.trend.atrPeriod           = InpTrendAtrPeriod;
   g_cfg.trend.slAtrMultiplier     = InpTrendSlAtrMult;
   g_cfg.trend.minSlUSD            = InpTrendMinSlUSD;
   g_cfg.trend.rrRatio             = InpTrendRrRatio;
   g_cfg.trend.breakevenTriggerUSD = InpTrendBeTriggerUSD;
   g_cfg.trend.breakevenLockUSD    = InpTrendBeLockUSD;
   g_cfg.trend.trailingStartUSD    = InpTrendTrailStartUSD;
   g_cfg.trend.trailingDistUSD     = InpTrendTrailDistUSD;
   g_cfg.trend.maxOpenPositions    = InpTrendMaxOpenPos;

   g_cfg.recovery.hedgeRatio        = InpRecHedgeRatio;
   g_cfg.recovery.maxHedgeLot       = InpRecMaxHedgeLot;
   g_cfg.recovery.maxHedgeOrders    = InpRecMaxHedgeOrders;
   g_cfg.recovery.triggerLossAmount = InpRecTriggerLoss;
   g_cfg.recovery.hedgeTpUSD        = InpRecHedgeTpUSD;
   g_cfg.recovery.hedgeSlUSD        = InpRecHedgeSlUSD;
   g_cfg.recovery.hedgeCooldownSec  = InpRecHedgeCooldownSec;
   g_cfg.recovery.trimBufferAmount  = InpRecTrimBuffer;
   g_cfg.recovery.basketExitProfit  = InpRecBasketExitProfit;

   g_cfg.fourPart.baseLot             = InpFpBaseLot;
   g_cfg.fourPart.lotMultiplier       = InpFpLotMultiplier;
   g_cfg.fourPart.maxLot              = InpFpMaxLot;
   g_cfg.fourPart.maxLayers           = InpFpMaxLayers;
   g_cfg.fourPart.timeframeMinutes    = InpFpTimeframeMin;
   g_cfg.fourPart.utcOffsetHours      = InpFpUtcOffset;
   g_cfg.fourPart.boxStartHour        = 7;  g_cfg.fourPart.boxStartMinute   = 0;
   g_cfg.fourPart.boxEndHour          = 23; g_cfg.fourPart.boxEndMinute     = 0;
   g_cfg.fourPart.entryStartHour      = 10; g_cfg.fourPart.entryStartMinute = 0;
   g_cfg.fourPart.entryEndHour        = 17; g_cfg.fourPart.entryEndMinute   = 0;
   ZSX_ParseHHMM(InpFpBoxStart,   g_cfg.fourPart.boxStartHour,   g_cfg.fourPart.boxStartMinute);
   ZSX_ParseHHMM(InpFpBoxEnd,     g_cfg.fourPart.boxEndHour,     g_cfg.fourPart.boxEndMinute);
   ZSX_ParseHHMM(InpFpEntryStart, g_cfg.fourPart.entryStartHour, g_cfg.fourPart.entryStartMinute);
   ZSX_ParseHHMM(InpFpEntryEnd,   g_cfg.fourPart.entryEndHour,   g_cfg.fourPart.entryEndMinute);
   g_cfg.fourPart.minDominancePct     = InpFpMinDominancePct;
   g_cfg.fourPart.layer2LossUSC       = InpFpLayer2LossUSC;
   g_cfg.fourPart.layer3LossUSC       = InpFpLayer3LossUSC;
   g_cfg.fourPart.layer2TpPct         = InpFpLayer2TpPct;
   g_cfg.fourPart.layer3SellTpPct     = InpFpLayer3SellTpPct;
   g_cfg.fourPart.minTpRoomUSD        = InpFpMinTpRoomUSD;
   g_cfg.fourPart.cycleCooldownSec    = InpFpCycleCooldownSec;
   g_cfg.fourPart.useEmaFilter        = InpFpUseEmaFilter;
   g_cfg.fourPart.emaPeriod           = InpFpEmaPeriod;
   g_cfg.fourPart.allowRecoveryInSafe = InpFpAllowRecInSafe;
   g_cfg.fourPart.ensureProfitTp      = InpFpEnsureProfitTp;
   g_cfg.fourPart.drawBoxOnChart      = InpFpDrawBoxOnChart;

   g_cfg.pendingCommandId   = 0;
   g_cfg.pendingCommandType = "";
}

//+------------------------------------------------------------------+
//| Perbarui snapshot telemetry akun & posisi                        |
//+------------------------------------------------------------------+
void RefreshTelemetry()
{
   int    bCnt = 0, sCnt = 0, pCnt = 0;
   double bLots = 0.0, sLots = 0.0, fltPL = 0.0;
   ZSX_CountExposure(_Symbol, InpMagicNumber, bCnt, sCnt, bLots, sLots, fltPL, pCnt);

   if(bCnt + sCnt == 0)
      g_trimProfitPool = 0.0;

   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double dd  = (bal > 0.0 && fltPL < 0.0) ? (-fltPL / bal * 100.0) : 0.0;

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
   g_tel.todayProfit          = ZSX_CalculateTodayProfit(_Symbol, InpMagicNumber, g_cfg.schedule.utcOffsetHours);
   g_tel.openBuyCount         = bCnt;
   g_tel.openSellCount        = sCnt;
   g_tel.pendingCount         = pCnt;
   g_tel.openBuyLots          = bLots;
   g_tel.openSellLots         = sLots;
   g_tel.trimProfitPool       = g_trimProfitPool;
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
}

//+------------------------------------------------------------------+
//| Jalankan perintah darurat sekali-jalan dari Dashboard            |
//+------------------------------------------------------------------+
void ProcessPendingCommand()
{
   if(g_cfg.pendingCommandId <= 0 || g_cfg.pendingCommandId <= g_lastAckCommandId)
      return;

   if(g_cfg.pendingCommandType == "CLOSE_ALL")
   {
      int delOrd = ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      int clsPos = ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
      g_trimProfitPool = 0.0;
      g_cfg.power      = false;
      g_cfg.stopMode   = STOP_HARD_LOCK;
      g_state          = STATE_HARD_LOCK;
      g_stateReason    = "Emergency Close All dari Dashboard";
      PrintFormat("[ZS-X CMD] CLOSE_ALL dieksekusi: %d pending dihapus, %d posisi ditutup.", delOrd, clsPos);
   }
   else if(g_cfg.pendingCommandType == "RESET_GUARD")
   {
      g_equityGuardTriggered = false;
      g_stateReason          = "Equity Guard di-reset oleh user";
      Print("[ZS-X CMD] Equity Guard di-reset dari Dashboard.");
   }

   g_lastAckCommandId = g_cfg.pendingCommandId;
}

//+------------------------------------------------------------------+
//| Sinkronkan state terbaru ke HUD                                  |
//+------------------------------------------------------------------+
void RenderHud()
{
   g_tel.activeModule         = g_activeModule;
   g_tel.targetModule         = g_cfg.targetModule;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
   g_tel.trimProfitPool       = g_trimProfitPool;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   ZSX_UpdateHud(g_tel, g_cfg);
}

//+------------------------------------------------------------------+
//| Eksekusi modul yang aktif                                        |
//+------------------------------------------------------------------+
void ExecuteActiveModule(const bool manageOnly, const bool spreadOk)
{
   if(g_activeModule != MOD_FOUR_PART_BOX)
      g_modFourPart.ClearVisuals();

   if(g_activeModule == MOD_GRID_SCALPER)
      g_modGrid.OnTick(g_trade, g_cfg.grid, manageOnly, spreadOk, g_trimProfitPool);
   else if(g_activeModule == MOD_RSI_AVERAGING)
      g_modRsi.OnTick(g_trade, g_cfg.rsi, manageOnly, spreadOk);
   else if(g_activeModule == MOD_TREND_BREAKOUT)
      g_modTrend.OnTick(g_trade, g_cfg.trend, manageOnly, spreadOk);
   else if(g_activeModule == MOD_RECOVERY_HEDGE)
      g_modRecovery.OnTick(g_trade, g_cfg.recovery, manageOnly, spreadOk, g_trimProfitPool);
   else if(g_activeModule == MOD_FOUR_PART_BOX)
      g_modFourPart.OnTick(g_trade, g_cfg.fourPart, manageOnly, spreadOk);
}

//+------------------------------------------------------------------+
//| Inisialisasi EA                                                  |
//+------------------------------------------------------------------+
int OnInit()
{
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(InpSlippagePoints);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   LoadDefaultConfigFromInputs();

   // Pulihkan modul terakhir jika MT5 baru restart
   g_gvModuleKey = StringFormat("ZSX_MOD_%I64d_%s_%I64d",
                                AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvModuleKey))
   {
      int savedMod = (int)GlobalVariableGet(g_gvModuleKey);
      if(savedMod >= (int)MOD_GRID_SCALPER && savedMod <= (int)MOD_FOUR_PART_BOX)
      {
         g_activeModule     = (ENUM_ZSX_MODULE)savedMod;
         g_cfg.targetModule = g_activeModule;
      }
   }
   else
   {
      g_activeModule = InpInitialModule;
   }

   g_modGrid.Init(_Symbol, InpMagicNumber);
   g_modRsi.Init(_Symbol, InpMagicNumber);
   g_modTrend.Init(_Symbol, InpMagicNumber);
   g_modRecovery.Init(_Symbol, InpMagicNumber);
   g_modFourPart.Init(_Symbol, InpMagicNumber);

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
   PrintFormat("[ZS-X] Master EA v1.21 aktif pada %s | Modul: %s | Magic: %I64d",
               _Symbol, ModuleToLabel(g_activeModule), InpMagicNumber);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Deinisialisasi EA                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_modRsi.Deinit();
   g_modTrend.Deinit();
   g_modFourPart.Deinit();
   Comment("");
}

//+------------------------------------------------------------------+
//| Sinkronisasi berkala dengan Web Dashboard                        |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Catat profit realized untuk kolam Auto-Trim (Grid & Recovery)    |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;

   bool trackPool = ((g_activeModule == MOD_GRID_SCALPER && g_cfg.grid.autoTrimEnabled) ||
                     g_activeModule == MOD_RECOVERY_HEDGE);
   if(!trackPool)
      return;

   if(!HistoryDealSelect(trans.deal))
      return;

   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber) return;

   ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

   double netProfit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) +
                      HistoryDealGetDouble(trans.deal, DEAL_SWAP) +
                      HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);

   if(netProfit > 0.0 && ZSX_CountTotalPositions(_Symbol, InpMagicNumber) > 0)
      g_trimProfitPool += netProfit;
}

//+------------------------------------------------------------------+
//| Main State Machine di setiap Tick                                |
//+------------------------------------------------------------------+
void OnTick()
{
   RefreshTelemetry();
   int openPos = g_tel.openBuyCount + g_tel.openSellCount;
   bool spreadOk = (g_cfg.maxSpreadPoints <= 0.0 || g_tel.spreadPoints <= g_cfg.maxSpreadPoints);

   // 1. PRIORITAS TERTINGGI: Equity Guard (Max Drawdown Protection)
   if(g_cfg.equityGuardEnabled && !g_equityGuardTriggered &&
      g_cfg.equityGuardMaxDDPct > 0.0 && g_tel.drawdownPct >= g_cfg.equityGuardMaxDDPct)
   {
      g_equityGuardTriggered = true;
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(g_cfg.equityGuardAction == GUARD_CLOSE_AND_LOCK)
      {
         ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
         g_trimProfitPool = 0.0;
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
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      RenderHud();
      return;
   }

   // 2. KUNCI PENUH (INSTAN)
   if(!g_cfg.power && g_cfg.stopMode == STOP_HARD_LOCK)
   {
      g_state       = STATE_HARD_LOCK;
      g_stateReason = "System Core OFF (Kunci Penuh Instan)";
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
      RenderHud();
      return;
   }

   // 3. GRACEFUL SWITCH (atau INSTANT TAKEOVER khusus ke Modul 04 Recovery Hedge)
   if(g_activeModule != g_cfg.targetModule)
   {
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      bool instantTakeover = (g_cfg.targetModule == MOD_RECOVERY_HEDGE);
      if(openPos == 0 || instantTakeover)
      {
         g_activeModule = g_cfg.targetModule;
         if(openPos == 0) g_trimProfitPool = 0.0;
         if(g_activeModule != MOD_FOUR_PART_BOX)
            g_modFourPart.ClearVisuals();
         if(!MQLInfoInteger(MQL_TESTER))
            GlobalVariableSet(g_gvModuleKey, (double)g_activeModule);
         PrintFormat("[ZS-X Switch] %s -> Modul aktif: %s",
                     instantTakeover ? "Instant Takeover" : "Graceful Switch (0 pos)",
                     ModuleToLabel(g_activeModule));
      }
      else
      {
         g_state       = STATE_SWITCHING;
         g_stateReason = StringFormat("Kawal %d posisi sebelum ganti ke %s",
                                      openPos, ModuleToLabel(g_cfg.targetModule));
         ExecuteActiveModule(true, spreadOk); // manageOnly = true
         RenderHud();
         return;
      }
   }

   // 4. CEK KONDISI MODE AMAN (Power OFF Safe / Target Profit Harian / Jadwal OFF)
   bool targetHit  = (g_cfg.dailyTargetEnabled && g_cfg.dailyTargetUSC > 0.0 && g_tel.todayProfit >= g_cfg.dailyTargetUSC);
   bool outOfSched = !ZSX_IsWithinSchedule(g_cfg.schedule);
   bool manualSafe = (!g_cfg.power && g_cfg.stopMode == STOP_SAFE);

   if(manualSafe || targetHit || outOfSched)
   {
      if(g_tel.pendingCount > 0)
         ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(targetHit)
      {
         g_state       = STATE_TARGET_HIT;
         g_stateReason = StringFormat("Target %.0f tercapai (%.2f)", g_cfg.dailyTargetUSC, g_tel.todayProfit);
      }
      else if(outOfSched)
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
         g_stateReason = (openPos > 0) ? StringFormat("Mode Aman: mengawal %d posisi hingga TP", openPos)
                                       : "Mode Aman: 0 posisi (Standby)";
      }

      if(openPos > 0)
         ExecuteActiveModule(true, spreadOk); // Kawal posisi sisa hingga TP

      RenderHud();
      return;
   }

   // 5. MODE NORMAL (ONLINE & AKTIF)
   g_state = STATE_RUNNING;
   ExecuteActiveModule(false, spreadOk);

   if(!spreadOk)
      g_stateReason = StringFormat("Menunggu spread turun (%.1f > %.0f)", g_tel.spreadPoints, g_cfg.maxSpreadPoints);
   else if(g_activeModule == MOD_RECOVERY_HEDGE && openPos == 0)
      g_stateReason = "Recovery Standby (0 posisi terbuka)";
   else if(g_activeModule == MOD_FOUR_PART_BOX)
      g_stateReason = g_modFourPart.BuildSummaryText();
   else
      g_stateReason = "Berjalan normal";

   RenderHud();
}
//+------------------------------------------------------------------+
