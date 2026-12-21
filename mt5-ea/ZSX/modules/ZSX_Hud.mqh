//+------------------------------------------------------------------+
//|                                                      ZSX_Hud.mqh |
//|           Clean On-Chart Status Display for ZS-X EA v5.20        |
//|         Recovery Split Layers (15 Core Params)                   |
//+------------------------------------------------------------------+
#ifndef __ZSX_HUD_MQH__
#define __ZSX_HUD_MQH__

#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

void ZSX_UpdateHud(const ZSXTelemetry &t, const ZSXRemoteConfig &cfg, const string extraModInfo = "")
{
   string schedText = cfg.schedule.enabled
                      ? StringFormat("ON (%02d:%02d - %02d:%02d UTC%+d)",
                                     cfg.schedule.startHour, cfg.schedule.startMinute,
                                     cfg.schedule.endHour, cfg.schedule.endMinute,
                                     cfg.schedule.utcOffsetHours)
                      : "NONAKTIF (24 JAM)";

   string targetText = cfg.dailyTargetEnabled
                       ? StringFormat("%.2f / %.2f %s", t.todayProfit, cfg.dailyTargetUSC, t.accountCurrency)
                       : StringFormat("%.2f %s (No Limit)", t.todayProfit, t.accountCurrency);

   string guardText = cfg.equityGuardEnabled
                      ? StringFormat("ON (Max DD %.1f%%)", cfg.equityGuardMaxDDPct)
                      : "OFF";

   double pipSz = ZSX_PipSize(t.symbol);

   string hud = "";
   hud += "========================================\n";
   hud += "  ZS-X GILINGAN RECOVERY v5.20 (SPLIT)  \n";
   hud += "========================================\n";
   hud += StringFormat("Status     : %s\n", StateToLabel(t.state));
   if(t.stateReason != "")
      hud += StringFormat("Info       : %s\n", t.stateReason);
   hud += "----------------------------------------\n";
   hud += StringFormat("Symbol     : %s (1p=%.2f) | Spread: %.1f (Max %.0f)\n",
                       t.symbol, pipSz, t.spreadPoints, cfg.maxSpreadPoints);
   hud += StringFormat("Balance    : %.2f %s\n", t.balance, t.accountCurrency);
   hud += StringFormat("Equity     : %.2f %s\n", t.equity, t.accountCurrency);
   hud += StringFormat("Floating   : %.2f %s (DD: %.2f%%)\n", t.floatingPL, t.accountCurrency, t.drawdownPct);
   hud += StringFormat("Profit Day : %s\n", targetText);
   hud += "----------------------------------------\n";
   hud += StringFormat("Open BUY   : %d pos (%.2f lot)\n", t.openBuyCount, t.openBuyLots);
   hud += StringFormat("Open SELL  : %d pos (%.2f lot)\n", t.openSellCount, t.openSellLots);
   hud += StringFormat("Pending    : %d orders\n", t.pendingCount);
   hud += StringFormat("Giling Rec : M%d RSI(%d) [%.0f/%.0f] | Step %.2f / Rec %.2f | Max %dL\n",
                       cfg.gilingRec.timeframeMinutes, cfg.gilingRec.rsiPeriod,
                       cfg.gilingRec.rsiSellLevel, cfg.gilingRec.rsiBuyLevel,
                       cfg.gilingRec.layerStepUSD, cfg.gilingRec.recoveryLayerStepUSD, cfg.gilingRec.maxLayers);
   hud += StringFormat("Rec TP/SL+ : Trig +%.1fp | TP +%.1fp | SL+ +%.1fp (Trail %.1fp)\n",
                       cfg.gilingRec.recoveryTriggerPips, cfg.gilingRec.tpPips,
                       cfg.gilingRec.slPlusLockPips, cfg.gilingRec.slPlusTrailPips);
   if(extraModInfo != "")
      hud += StringFormat("Giling Live: %s\n", extraModInfo);
   hud += "----------------------------------------\n";
   hud += StringFormat("Jadwal     : %s\n", schedText);
   hud += StringFormat("EquityGuard: %s\n", guardText);
   hud += StringFormat("Web Sync   : %s\n", t.lastSyncStatus);
   hud += "========================================";

   Comment(hud);
}

#endif
