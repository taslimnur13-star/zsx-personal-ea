//+------------------------------------------------------------------+
//|                                                      ZSX_Hud.mqh |
//|           Clean On-Chart Status Display for ZS-X EA v6.00        |
//|     Order Engine (Buy/Sell Stop) + Gilingan Recovery (Split)     |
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
                      : "OFF (24H)";

   string targetText = cfg.dailyTargetEnabled
                       ? StringFormat("%.2f / %.2f %s", t.todayProfit, cfg.dailyTargetUSC, t.accountCurrency)
                       : StringFormat("%.2f %s", t.todayProfit, t.accountCurrency);

   string guardText = cfg.equityGuardEnabled
                      ? StringFormat("%.1f%% / %.1f%%", t.drawdownPct, cfg.equityGuardMaxDDPct)
                      : StringFormat("%.1f%% / OFF", t.drawdownPct);

   double todayWR = (t.todayTrades > 0) ? ((double)t.todayWins / (double)t.todayTrades * 100.0) : 0.0;
   double pipSz   = ZSX_PipSize(t.symbol);

   string hud = "";
   hud += "========================================\n";
   hud += StringFormat("  ZS-X V6.0 | %s  \n", ModuleToLabel(t.activeModule));
   hud += "========================================\n";
   hud += StringFormat("Status     : %s\n", StateToLabel(t.state));
   if(t.stateReason != "")
      hud += StringFormat("Info       : %s\n", t.stateReason);
   hud += "----------------------------------------\n";
   hud += StringFormat("Symbol     : %s (1p=%.2f) | Spread: %.1f\n", t.symbol, pipSz, t.spreadPoints);
   hud += StringFormat("Balance    : %.2f | Equity: %.2f\n", t.balance, t.equity);
   hud += StringFormat("Floating   : %.2f %s | DD: %s\n", t.floatingPL, t.accountCurrency, guardText);
   hud += StringFormat("Today P/L  : %s (%dT | WR %.0f%%)\n", targetText, t.todayTrades, todayWR);
   hud += "----------------------------------------\n";
   hud += StringFormat("Open BUY   : %d pos (%.2f lot)\n", t.openBuyCount, t.openBuyLots);
   hud += StringFormat("Open SELL  : %d pos (%.2f lot)\n", t.openSellCount, t.openSellLots);
   if(extraModInfo != "")
      hud += StringFormat("Engine     : %s\n", extraModInfo);
   hud += "----------------------------------------\n";
   hud += StringFormat("Session    : %s\n", schedText);
   hud += StringFormat("Web Sync   : %s\n", t.lastSyncStatus);
   hud += "========================================";

   Comment(hud);
}

#endif
