//+------------------------------------------------------------------+
//|                                                      ZSX_Hud.mqh |
//|           Clean On-Chart Status Display for ZS-X Master EA       |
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
                      ? StringFormat("ON (Max DD %.1f%% %s)",
                                     cfg.equityGuardMaxDDPct,
                                     cfg.usePeakEquityDD ? "PeakEq" : "Float")
                      : "OFF";
   string dLossText = cfg.dailyLossEnabled
                      ? StringFormat("ON (-%.1f%%/hari)", cfg.dailyLossPct)
                      : "OFF";

   string switchInfo = (t.activeModule != t.targetModule)
                       ? StringFormat("\n>>> GRACEFUL SWITCH -> %s (Sisa %d posisi) <<<",
                                      ModuleToLabel(t.targetModule), t.openBuyCount + t.openSellCount)
                       : "";

   double pipSz = ZSX_PipSize(t.symbol);

   string hud = "";
   hud += "========================================\n";
   hud += "     ZS-X PERSONAL MASTER EA v4.30      \n";
   hud += "========================================\n";
   hud += StringFormat("Status     : %s\n", StateToLabel(t.state));
   if(t.stateReason != "")
      hud += StringFormat("Info       : %s\n", t.stateReason);
   hud += StringFormat("Modul Aktif: %s%s\n", ModuleToLabel(t.activeModule), switchInfo);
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
   if(t.activeModule == MOD_EMA_SCALPER)
      hud += StringFormat("EMA Scalp  : M%d EMA(%d) | TP %.1fp | L3 %.0fp | +%.0f / -%.0f\n",
                          cfg.ema.timeframeMinutes, cfg.ema.emaPeriod,
                          cfg.ema.tpPips, cfg.ema.layer3TpPips,
                          cfg.ema.maxFloatingProfit, cfg.ema.maxFloatingLoss);
   else if(t.activeModule == MOD_GRID_LIMIT)
   {
      hud += StringFormat("Grid Limit : Lot %.2f | Step %.2f | TP %.2f | SL %.1f\n",
                          cfg.gridLimit.baseLot, cfg.gridLimit.gridStepUSD,
                          cfg.gridLimit.takeProfitUSD, cfg.gridLimit.stopLossUSD);
      hud += StringFormat("Limit Prot : CutSisi -%.0f | BskTP +%.1f | Trim %.2f\n",
                          cfg.gridLimit.sideCutLossUSC, cfg.gridLimit.sideBasketTpUSC,
                          cfg.gridLimit.autoTrimEnabled ? t.trimProfitPool : 0.0);
   }
   else if(t.activeModule == MOD_PSAR_TREND)
   {
      hud += StringFormat("PSAR Trend : M%d (%.3f/%.2f) | %s | EMA(%d) %s | Vol %s\n",
                          cfg.psarTrend.timeframeMinutes, cfg.psarTrend.psarStep, cfg.psarTrend.psarMax,
                          cfg.psarTrend.freshFlipOnly ? "Flip" : "ReEntry",
                          cfg.psarTrend.emaPeriod, cfg.psarTrend.useEmaFilter ? "ON" : "OFF",
                          cfg.psarTrend.useVolFilter ? "ON" : "OFF");
      hud += StringFormat("PSAR Stops : TP %.0fp | SL %.0fp | TrailPSAR: %s | BE +%.0fp\n",
                          cfg.psarTrend.tpPips, cfg.psarTrend.slPips,
                          cfg.psarTrend.usePsarTrail ? "ON" : "OFF",
                          cfg.psarTrend.beTriggerPips);
      if(extraModInfo != "")
         hud += StringFormat("PSAR Live  : %s\n", extraModInfo);
   }
   else if(t.activeModule == MOD_GILINGAN_RECOVERY)
   {
      hud += StringFormat("Giling Rec : M%d RSI(%d) [%.0f/%.0f] | Step %.2f USD | Max %dL (x%.2f)\n",
                          cfg.gilingRec.timeframeMinutes, cfg.gilingRec.rsiPeriod,
                          cfg.gilingRec.rsiSellLevel, cfg.gilingRec.rsiBuyLevel,
                          cfg.gilingRec.layerStepUSD, cfg.gilingRec.maxLayers, cfg.gilingRec.lotMultiplier);
      hud += StringFormat("Rec TP/SL+ : Trig +%.1fp | TP +%.1fp | SL+ +%.1fp (Trail %.1fp)\n",
                          cfg.gilingRec.recoveryTriggerPips, cfg.gilingRec.tpPips,
                          cfg.gilingRec.slPlusLockPips, cfg.gilingRec.slPlusTrailPips);
      hud += StringFormat("Rec Guard  : EMA(%d) %s | StepRec %.2f %s | Zona %s (%.0f-%.0f)\n",
                          cfg.gilingRec.recoveryEmaPeriod, cfg.gilingRec.useRecoveryEmaFilter ? "ON" : "OFF",
                          cfg.gilingRec.recoveryStepUSD, cfg.gilingRec.useRecoveryStep ? "ON" : "OFF",
                          cfg.gilingRec.useRsiZoneCap ? "ON" : "OFF",
                          cfg.gilingRec.rsiSellMin, cfg.gilingRec.rsiBuyMax);
      hud += StringFormat("Mom Rider  : %s (Ngebut >=%.1fp/10s | SnapBalik %.1fp)\n",
                          cfg.gilingRec.useMomentumRide ? "ON" : "OFF",
                          cfg.gilingRec.velocityPips10s, cfg.gilingRec.reversalSnapPips);
      hud += StringFormat("Cicil/Cap  : %s (%.0f%%->%.0f%%) | PipsLock %s (+%.0fp) | MaxRecL %d (%s)\n",
                          cfg.gilingRec.usePartialRecLock ? "ON" : "OFF",
                          cfg.gilingRec.partialRecTriggerPct, cfg.gilingRec.partialRecLockPct,
                          cfg.gilingRec.usePipsPartialLock ? "ON" : "OFF",
                          cfg.gilingRec.pipsPartialTrigger,
                          cfg.gilingRec.maxRecoveryLayers, cfg.gilingRec.useRecoveryLayerCap ? "ON" : "OFF");
      hud += StringFormat("AntiPingPng: %s (%ds | %dx->%dm) | ResetHutang %s (%dx Cut)\n",
                          cfg.gilingRec.useAntiPingPong ? "ON" : "OFF",
                          cfg.gilingRec.cutLossCooldownSec,
                          cfg.gilingRec.maxConsecCutLoss, cfg.gilingRec.whipsawPauseMin,
                          cfg.gilingRec.useDebtResetGuard ? "ON" : "OFF",
                          cfg.gilingRec.maxRecoveryCutCycles);
      if(extraModInfo != "")
         hud += StringFormat("Giling Live: %s\n", extraModInfo);
   }
   hud += "----------------------------------------\n";
   hud += StringFormat("Jadwal     : %s\n", schedText);
   hud += StringFormat("EquityGuard: %s | DailyLoss: %s\n", guardText, dLossText);
   hud += StringFormat("Web Sync   : %s\n", t.lastSyncStatus);
   hud += "========================================";

   Comment(hud);
}

#endif
