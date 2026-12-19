//+------------------------------------------------------------------+
//|                                                 ZSX_MasterEA.mq5 |
//|         ZS-X GILINGAN RECOVERY EA v5.10 (Pure Baseline)          |
//|   Mode Awal Murni: 17 Parameter Inti + Multi-Pair XAUUSD/BTCUSD  |
//+------------------------------------------------------------------+
#property copyright "ZS-X Personal EA System"
#property version   "5.10"
#property description "ZS-X Gilingan Recovery Mode Awal Murni (17 Parameter Inti: RSI + Layer Menggiling + Cut Loss Reopen Lot Sama + TP/SL+ Post-Recovery)."

#include <Trade\Trade.mqh>
#include "modules/ZSX_Types.mqh"
#include "modules/ZSX_Json.mqh"
#include "modules/ZSX_TradeUtils.mqh"
#include "modules/ZSX_ApiSync.mqh"
#include "modules/ZSX_ModGilinganRecovery.mqh"
#include "modules/ZSX_Hud.mqh"

//--- 1. Koneksi Web Dashboard
input group "=== 1. WEB DASHBOARD & SYNC ==="
input string InpServerUrl       = "http://127.0.0.1:3080";     // URL Backend Web Dashboard
input string InpApiKey          = "zsx-personal-key-2026";     // API Key (samakan dengan .env)
input int    InpSyncIntervalSec = 3;                           // Interval sinkronisasi (detik)
input int    InpHttpTimeoutMs   = 3000;                        // Timeout HTTP WebRequest (ms)

//--- 2. Pengaturan Umum & Proteksi Dasar (juga dipakai untuk Strategy Tester)
input group "=== 2. PENGATURAN UMUM & PROTEKSI ==="
input long                  InpMagicNumber        = 202607;               // Magic Number EA (otomatis terpisah per Symbol)
input bool                  InpAutoBtcPreset      = true;                 // Auto-Preset BTCUSD (1p=1 USD) saat offline/Tester
input double                InpMaxSpreadPoints    = 400.0;                // Max Spread Global (XAU: 400 | BTC otomatis 6000)
input int                   InpSlippagePoints     = 30;                   // Max Slippage (points)
input bool                  InpDailyTargetEnabled = true;                 // Aktifkan Target Profit Harian (Auto Close All)
input double                InpDailyTargetUSC     = 1000.0;               // Target Profit Harian (satuan akun: USD/USC/IDR)
input bool                  InpEquityGuardEnabled = true;                 // Aktifkan Equity Guard (Max Floating DD)
input double                InpEquityGuardMaxDD   = 25.0;                 // Max Drawdown (%)
input ENUM_ZSX_GUARD_ACTION InpEquityGuardAction  = GUARD_CLOSE_AND_LOCK; // Aksi saat Equity Guard aktif
input bool                  InpScheduleEnabled    = false;                // Aktifkan Jadwal ON/OFF
input int                   InpUtcOffsetHours     = 7;                    // Zona Waktu Jadwal (7 = WIB, 8 = WITA)
input string                InpScheduleStart      = "07:00";              // Jam Mulai (HH:MM)
input string                InpScheduleEnd        = "19:00";              // Jam Selesai (HH:MM)

//--- 3. ZS-X Gilingan Recovery — Mode Awal Murni (17 Parameter Inti)
input group "=== 3. ZS-X GILINGAN RECOVERY (MURNI) ==="
input double InpGrBaseLot         = 0.02;  // Lot Awal Layer 1
input int    InpGrTfMin           = 1;     // Timeframe RSI (1=M1, 5=M5, 15=M15)
input int    InpGrRsiPeriod       = 3;     // Periode RSI (default 3)
input double InpGrRsiBuyLevel     = 51.0;  // Level RSI BUY (RSI >= 51 -> BUY)
input double InpGrRsiSellLevel    = 49.0;  // Level RSI SELL (RSI <= 49 -> SELL)
input double InpGrLayerStepUSD    = 0.55;  // Jarak Antar Layer (XAU: 0.55 USD | BTC: 60 USD)
input double InpGrLotMultiplier   = 1.0;   // Pengali Lot Layer (1.0 = Lot Tetap, >1.0 = Martingale)
input int    InpGrMaxLayers       = 5;     // Maksimal Layer Menggiling Sebelum Cut Loss
input double InpGrMaxLot          = 1.00;  // Batas Aman Maksimal Lot (termasuk Lot Reopen)
input double InpGrCutLossStepUSD  = 1.10;  // Cut Loss Jarak setelah Max Layer (USD, 0 = OFF)
input double InpGrCutLossMoney    = 0.0;   // Cut Loss Uang Floating Minus (0 = OFF)
input bool   InpGrReopenSameTotal = true;  // ON = Reopen pakai TOTAL Lot Cut Loss | OFF = Lot Layer Terakhir
input double InpGrRecTriggerPips  = 6.0;   // Trigger Muncul TP & SL+ di Atas BEP+Hutang (Pips)
input double InpGrTpPips          = 10.0;  // Target TP Bersih di Atas BEP Recovery (Pips, 0 = Full Trail SL+)
input double InpGrSlPlusLockPips  = 2.0;   // Kunci SL+ Minimal di Atas BEP Recovery (Pips)
input double InpGrSlPlusTrailPips = 4.0;   // Jarak Trailing SL+ Mengikuti Harga (Pips, 0 = OFF)
input int    InpGrCooldownSec     = 3;     // Jeda Detik Setelah Profit (Cut Loss langsung Reopen Instan!)

//--- Global Objects & State
CTrade                g_trade;
CModGilinganRecovery  g_modGilingRec;

ZSXRemoteConfig  g_cfg;
ZSXTelemetry     g_tel;

ENUM_ZSX_MODULE  g_activeModule          = MOD_GILINGAN_RECOVERY;
ENUM_ZSX_STATE   g_state                 = STATE_RUNNING;
string           g_stateReason           = "";
bool             g_equityGuardTriggered  = false;
long             g_lastAckCommandId      = 0;
string           g_gvTargetDayKey        = "";
string           g_gvTargetValKey        = "";
int              g_dailyTargetReachedDay = 0;   // YYYYMMDD lokal saat target harian tercapai
double           g_dailyTargetHitAmount  = 0.0; // Nilai target saat tercapai

//+------------------------------------------------------------------+
//| Hitung kode tanggal lokal (YYYYMMDD) sesuai zona waktu user      |
//+------------------------------------------------------------------+
int GetLocalDayKey(int utcOffsetHours)
{
   datetime localNow = TimeGMT() + utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);
   return dt.year * 10000 + dt.mon * 100 + dt.day;
}

//+------------------------------------------------------------------+
//| Muat konfigurasi awal dari Input EA                              |
//+------------------------------------------------------------------+
void LoadDefaultConfigFromInputs()
{
   g_cfg.power               = true;
   g_cfg.stopMode            = STOP_SAFE;
   g_cfg.targetModule        = MOD_GILINGAN_RECOVERY;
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

   g_cfg.gilingRec.baseLot             = InpGrBaseLot;
   g_cfg.gilingRec.timeframeMinutes    = InpGrTfMin;
   g_cfg.gilingRec.rsiPeriod           = InpGrRsiPeriod;
   g_cfg.gilingRec.rsiBuyLevel         = InpGrRsiBuyLevel;
   g_cfg.gilingRec.rsiSellLevel        = InpGrRsiSellLevel;
   g_cfg.gilingRec.layerStepUSD        = InpGrLayerStepUSD;
   g_cfg.gilingRec.lotMultiplier       = InpGrLotMultiplier;
   g_cfg.gilingRec.maxLayers           = InpGrMaxLayers;
   g_cfg.gilingRec.maxLot              = InpGrMaxLot;
   g_cfg.gilingRec.cutLossStepUSD      = InpGrCutLossStepUSD;
   g_cfg.gilingRec.cutLossMoney        = InpGrCutLossMoney;
   g_cfg.gilingRec.reopenSameTotalLot  = InpGrReopenSameTotal;
   g_cfg.gilingRec.recoveryTriggerPips = InpGrRecTriggerPips;
   g_cfg.gilingRec.tpPips              = InpGrTpPips;
   g_cfg.gilingRec.slPlusLockPips      = InpGrSlPlusLockPips;
   g_cfg.gilingRec.slPlusTrailPips     = InpGrSlPlusTrailPips;
   g_cfg.gilingRec.cooldownSec         = InpGrCooldownSec;

   // Pengaman skala otomatis saat dipasang di chart BTCUSD (1 Pip BTC = 1.00 USD)
   if(InpAutoBtcPreset && ZSX_IsBtcSymbol(_Symbol))
   {
      g_cfg.maxSpreadPoints               = 6000.0;
      g_cfg.gilingRec.baseLot             = 0.01;
      g_cfg.gilingRec.layerStepUSD        = 60.0;
      g_cfg.gilingRec.cutLossStepUSD      = 120.0;
      g_cfg.gilingRec.recoveryTriggerPips = 60.0;
      g_cfg.gilingRec.tpPips              = 120.0;
      g_cfg.gilingRec.slPlusLockPips      = 25.0;
      g_cfg.gilingRec.slPlusTrailPips     = 45.0;
   }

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
   g_tel.activeModule         = MOD_GILINGAN_RECOVERY;
   g_tel.targetModule         = MOD_GILINGAN_RECOVERY;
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
      g_modGilingRec.ResetRecoveryState();
      g_cfg.power      = false;
      g_cfg.stopMode   = STOP_HARD_LOCK;
      g_state          = STATE_HARD_LOCK;
      g_stateReason    = "Emergency Close All dari Dashboard";
      PrintFormat("[ZS-X CMD] CLOSE_ALL dieksekusi: %d pending dihapus, %d posisi ditutup.", delOrd, clsPos);
   }
   else if(g_cfg.pendingCommandType == "RESET_GUARD")
   {
      g_equityGuardTriggered = false;
      g_modGilingRec.ResetRecoveryState();
      g_stateReason          = "Equity Guard & Recovery di-reset oleh user";
      Print("[ZS-X CMD] Equity Guard & Recovery State di-reset dari Dashboard.");
   }

   g_lastAckCommandId = g_cfg.pendingCommandId;
}

//+------------------------------------------------------------------+
//| Sinkronkan state terbaru ke HUD                                  |
//+------------------------------------------------------------------+
void RenderHud()
{
   g_tel.activeModule         = MOD_GILINGAN_RECOVERY;
   g_tel.targetModule         = MOD_GILINGAN_RECOVERY;
   g_tel.state                = g_state;
   g_tel.stateReason          = g_stateReason;
   g_tel.equityGuardTriggered = g_equityGuardTriggered;
   g_tel.lastAckCommandId     = g_lastAckCommandId;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE))
      return;
   ZSX_UpdateHud(g_tel, g_cfg, g_modGilingRec.GetHudLine());
}

//+------------------------------------------------------------------+
//| Bersihkan sisa objek chart lama (jika upgrade dari versi lama)   |
//+------------------------------------------------------------------+
void CleanupLegacyChartObjects()
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "ZSX_4P_") == 0)
         ObjectDelete(0, name);
   }
}

//+------------------------------------------------------------------+
//| Inisialisasi EA                                                  |
//+------------------------------------------------------------------+
int OnInit()
{
   int devPts = ZSX_IsBtcSymbol(_Symbol) ? MathMax(InpSlippagePoints, 300) : InpSlippagePoints;
   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints(devPts);
   g_trade.SetTypeFillingBySymbol(_Symbol);

   LoadDefaultConfigFromInputs();
   CleanupLegacyChartObjects();

   string gvPrefix   = StringFormat("ZSX_%I64d_%s_%I64d",
                                    AccountInfoInteger(ACCOUNT_LOGIN), _Symbol, InpMagicNumber);
   g_gvTargetDayKey  = gvPrefix + "_TGTDAY";
   g_gvTargetValKey  = gvPrefix + "_TGTVAL";

   g_activeModule          = MOD_GILINGAN_RECOVERY;
   g_cfg.targetModule      = MOD_GILINGAN_RECOVERY;
   g_dailyTargetReachedDay = 0;
   g_dailyTargetHitAmount  = 0.0;

   if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(g_gvTargetDayKey))
   {
      g_dailyTargetReachedDay = (int)GlobalVariableGet(g_gvTargetDayKey);
      if(GlobalVariableCheck(g_gvTargetValKey))
         g_dailyTargetHitAmount = GlobalVariableGet(g_gvTargetValKey);
   }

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
   PrintFormat("[ZS-X] Gilingan Recovery EA v5.10 (Mode Awal Murni - 17 Param) aktif pada %s (1p=%.2f) | Magic: %I64d",
               _Symbol, ZSX_PipSize(_Symbol), InpMagicNumber);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Deinisialisasi EA                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   g_modGilingRec.Deinit();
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
//| Event transaksi: Recovery Gilingan                               |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Main State Machine di setiap Tick                                |
//+------------------------------------------------------------------+
void OnTick()
{
   RefreshTelemetry();
   int  openPos  = g_tel.openBuyCount + g_tel.openSellCount;
   bool spreadOk = (g_cfg.maxSpreadPoints <= 0.0 || g_tel.spreadPoints <= g_cfg.maxSpreadPoints);

   // 1. PRIORITAS TERTINGGI: Equity Guard (Max Floating DD)
   if(g_cfg.equityGuardEnabled && !g_equityGuardTriggered &&
      g_cfg.equityGuardMaxDDPct > 0.0 && g_tel.drawdownPct >= g_cfg.equityGuardMaxDDPct)
   {
      g_equityGuardTriggered = true;
      g_state                = STATE_EQUITY_GUARD;
      ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);

      if(g_cfg.equityGuardAction == GUARD_CLOSE_AND_LOCK)
      {
         ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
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

   // 2. TARGET PROFIT HARIAN -> OTOMATIS CLOSE SEMUA LAYER & PENDING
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
         g_dailyTargetReachedDay = todayKey;
         g_dailyTargetHitAmount  = g_cfg.dailyTargetUSC;
         g_modGilingRec.ResetRecoveryState();
         if(!MQLInfoInteger(MQL_TESTER))
         {
            GlobalVariableSet(g_gvTargetDayKey, (double)g_dailyTargetReachedDay);
            GlobalVariableSet(g_gvTargetValKey, g_dailyTargetHitAmount);
         }
         PrintFormat("[ZS-X TARGET HARIAN] Target %.2f tercapai! (Realized=%.2f, Floating=%.2f) -> Auto Close All Layer & Stop sampai besok.",
                     g_cfg.dailyTargetUSC, g_tel.todayProfit, g_tel.floatingPL);
      }

      if(g_dailyTargetReachedDay == todayKey)
      {
         g_state = STATE_TARGET_HIT;
         if(g_tel.pendingCount > 0)
            ZSX_DeleteAllPending(g_trade, _Symbol, InpMagicNumber);
         if(openPos > 0)
         {
            ZSX_CloseAllPositions(g_trade, _Symbol, InpMagicNumber);
            g_modGilingRec.ResetRecoveryState();
            RefreshTelemetry();
         }

         g_stateReason = StringFormat("Target %.0f tercapai -> Semua layer ditutup (Net %.2f)",
                                      g_cfg.dailyTargetUSC, g_tel.todayProfit);
         RenderHud();
         return;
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

   // 4. CEK KONDISI MODE AMAN (Power OFF Safe / Di Luar Jadwal)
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
         g_stateReason = (openPos > 0) ? StringFormat("Mode Aman: mengawal %d posisi hingga TP/SL", openPos)
                                       : "Mode Aman: 0 posisi (Standby)";
      }

      if(openPos > 0)
         g_modGilingRec.OnTick(g_trade, g_cfg.gilingRec, true, spreadOk);

      RenderHud();
      return;
   }

   // 5. MODE NORMAL (ONLINE & AKTIF — MODE AWAL MURNI)
   g_state = STATE_RUNNING;
   g_modGilingRec.OnTick(g_trade, g_cfg.gilingRec, false, spreadOk);
   if(!spreadOk)
      g_stateReason = StringFormat("Menunggu spread turun (%.1f > %.0f)", g_tel.spreadPoints, g_cfg.maxSpreadPoints);
   else
      g_stateReason = "Berjalan normal";
   RenderHud();
}
//+------------------------------------------------------------------+
