//+------------------------------------------------------------------+
//|                                                      ZSX_Hud.mqh |
//|           Clean On-Chart Status Display for ZS-X Master EA       |
//+------------------------------------------------------------------+
#ifndef __ZSX_HUD_MQH__
#define __ZSX_HUD_MQH__

#include "ZSX_Types.mqh"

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

   string switchInfo = (t.activeModule != t.targetModule)
                       ? StringFormat("\n>>> GRACEFUL SWITCH -> %s (Sisa %d posisi) <<<",
                                      ModuleToLabel(t.targetModule), t.openBuyCount + t.openSellCount)
                       : "";

   string hud = "";
   hud += "========================================\n";
   hud += "          ZS-X PERSONAL MASTER EA       \n";
   hud += "========================================\n";
   hud += StringFormat("Status     : %s\n", StateToLabel(t.state));
   if(t.stateReason != "")
      hud += StringFormat("Info       : %s\n", t.stateReason);
   hud += StringFormat("Modul Aktif: %s%s\n", ModuleToLabel(t.activeModule), switchInfo);
   hud += "----------------------------------------\n";
   hud += StringFormat("Symbol     : %s | Spread: %.1f pts (Max %.0f)\n", t.symbol, t.spreadPoints, cfg.maxSpreadPoints);
   hud += StringFormat("Balance    : %.2f %s\n", t.balance, t.accountCurrency);
   hud += StringFormat("Equity     : %.2f %s\n", t.equity, t.accountCurrency);
   hud += StringFormat("Floating   : %.2f %s (DD: %.2f%%)\n", t.floatingPL, t.accountCurrency, t.drawdownPct);
   hud += StringFormat("Profit Day : %s\n", targetText);
   hud += "----------------------------------------\n";
   hud += StringFormat("Open BUY   : %d pos (%.2f lot)\n", t.openBuyCount, t.openBuyLots);
   hud += StringFormat("Open SELL  : %d pos (%.2f lot)\n", t.openSellCount, t.openSellLots);
   hud += StringFormat("Pending    : %d orders\n", t.pendingCount);
   if(t.activeModule == MOD_GRID_SCALPER)
      hud += StringFormat("Grid Stop  : %d+%d Lyr | Lot %.2f (%+.2f) | %.0fp | TP +%.0fp | SL %.0fp\n",
                          cfg.grid.layersPerSide, cfg.grid.layersPerSide,
                          cfg.grid.baseLot, cfg.grid.lotStep,
                          cfg.grid.stepPips, cfg.grid.tpAfterLastPips, cfg.grid.slPips);
   else if(t.activeModule == MOD_EMA_SCALPER)
      hud += StringFormat("EMA Scalp  : M%d EMA(%d) | TP %.1fp | L3 %.0fp | +%.0f / -%.0f\n",
                          cfg.ema.timeframeMinutes, cfg.ema.emaPeriod,
                          cfg.ema.tpPips, cfg.ema.layer3TpPips,
                          cfg.ema.maxFloatingProfit, cfg.ema.maxFloatingLoss);
   else if(t.activeModule == MOD_SMART_GRID)
      hud += StringFormat("SmartGrid  : %.2f x%.2f | Step %.0fp | Basket +%.1f | MaxSpd %.0f\n",
                          cfg.smartGrid.baseLot, cfg.smartGrid.lotMultiplier,
                          cfg.smartGrid.gridStepPips, cfg.smartGrid.basketTargetUSC,
                          cfg.smartGrid.maxSpreadPoints);
   else if(t.activeModule == MOD_GRID_LIMIT)
   {
      hud += StringFormat("Grid Limit : Lot %.2f | Step %.2f | TP %.2f | SL %.1f\n",
                          cfg.gridLimit.baseLot, cfg.gridLimit.gridStepUSD,
                          cfg.gridLimit.takeProfitUSD, cfg.gridLimit.stopLossUSD);
      hud += StringFormat("Limit Prot : CutSisi -%.0f | BskTP +%.1f | Trim %.2f\n",
                          cfg.gridLimit.sideCutLossUSC, cfg.gridLimit.sideBasketTpUSC,
                          cfg.gridLimit.autoTrimEnabled ? t.trimProfitPool : 0.0);
   }
   else if(t.activeModule == MOD_VWAP_SCALP)
   {
      hud += StringFormat("VWAP Scalp : M%d | %s | SL %.1fxATR | TP %.1fR/%.1fR\n",
                          cfg.vwapScalp.execTimeframeMin,
                          cfg.vwapScalp.useRiskPercent ? StringFormat("Risk %.2f%%", cfg.vwapScalp.riskPct) : StringFormat("Lot %.2f", cfg.vwapScalp.baseLot),
                          cfg.vwapScalp.slAtrMult, cfg.vwapScalp.tp1R, cfg.vwapScalp.tp2R);
      if(extraModInfo != "")
         hud += StringFormat("VWAP Live  : %s\n", extraModInfo);
   }
   else if(t.activeModule == MOD_RSI_MARTI)
   {
      hud += StringFormat("RSI Marti  : M%d RSI(%d) <=%.0f/>=%.0f | %.2f x%.2f | Step %.0fp\n",
                          cfg.rsiMarti.timeframeMinutes, cfg.rsiMarti.rsiPeriod,
                          cfg.rsiMarti.rsiOversold, cfg.rsiMarti.rsiOverbought,
                          cfg.rsiMarti.baseLot, cfg.rsiMarti.lotMultiplier, cfg.rsiMarti.stepPips);
      hud += StringFormat("Marti Prot : Basket +%.1f | CutSisi -%.0f | %s\n",
                          cfg.rsiMarti.basketTpMoney, cfg.rsiMarti.sideCutLossMoney, extraModInfo);
   }
   else if(t.activeModule == MOD_TEPOS)
   {
      hud += StringFormat("TEPOS Flat : M%d BB(%d/%.1f) | Lot %.2f | TP %.0fp | SL %.0fp\n",
                          cfg.tepos.timeframeMinutes, cfg.tepos.bbPeriod, cfg.tepos.bbDeviation,
                          cfg.tepos.baseLot, cfg.tepos.tpPips, cfg.tepos.slPips);
      if(extraModInfo != "")
         hud += StringFormat("TEPOS Live : %s\n", extraModInfo);
   }
   else if(t.activeModule == MOD_GILINGAN)
   {
      hud += StringFormat("GILINGAN   : Lot %.2f x%.2f | Step %.0fp | TP %.0fp | %s\n",
                          cfg.gilingan.baseLot, cfg.gilingan.lotMultiplier,
                          cfg.gilingan.stepPips, cfg.gilingan.tpPips,
                          cfg.gilingan.dualSide ? "2-Arah" : "1-Arah");
      hud += StringFormat("Giling Prot: Basket +%.1f | CutSisi -%.0f\n",
                          cfg.gilingan.basketTpMoney, cfg.gilingan.sideCutLossMoney);
   }
   else if(t.activeModule == MOD_BINGUNG)
   {
      hud += StringFormat("BINGUNG    : Lot %.2f x%.2f | Zona %.0fp | MaxStep %d | Cut -%.0f\n",
                          cfg.bingung.baseLot, cfg.bingung.recoveryMult,
                          cfg.bingung.zonePips, cfg.bingung.maxRecoverySteps,
                          cfg.bingung.maxCycleLossMoney);
      if(extraModInfo != "")
         hud += StringFormat("Recovery   : %s\n", extraModInfo);
   }
   hud += "----------------------------------------\n";
   hud += StringFormat("Jadwal     : %s\n", schedText);
   hud += StringFormat("EquityGuard: %s\n", guardText);
   hud += StringFormat("Web Sync   : %s\n", t.lastSyncStatus);
   hud += "========================================";

   Comment(hud);
}

#endif
