//+------------------------------------------------------------------+
//|                                                  ZSX_ApiSync.mqh |
//|           HTTP WebRequest Sync Client for ZS-X Web Dashboard     |
//+------------------------------------------------------------------+
#ifndef __ZSX_APISYNC_MQH__
#define __ZSX_APISYNC_MQH__

#include "ZSX_Types.mqh"
#include "ZSX_Json.mqh"

string ZSX_BuildTelemetryJson(const ZSXTelemetry &t)
{
   string j = "{";
   j += "\"accountNumber\":" + IntegerToString(t.accountNumber) + ",";
   j += "\"accountCurrency\":\"" + ZSX_JsonEscape(t.accountCurrency) + "\",";
   j += "\"symbol\":\"" + ZSX_JsonEscape(t.symbol) + "\",";
   j += "\"bid\":" + DoubleToString(t.bid, (int)SymbolInfoInteger(t.symbol, SYMBOL_DIGITS)) + ",";
   j += "\"ask\":" + DoubleToString(t.ask, (int)SymbolInfoInteger(t.symbol, SYMBOL_DIGITS)) + ",";
   j += "\"spreadPoints\":" + DoubleToString(t.spreadPoints, 1) + ",";
   j += "\"balance\":" + DoubleToString(t.balance, 2) + ",";
   j += "\"equity\":" + DoubleToString(t.equity, 2) + ",";
   j += "\"freeMargin\":" + DoubleToString(t.freeMargin, 2) + ",";
   j += "\"floatingPL\":" + DoubleToString(t.floatingPL, 2) + ",";
   j += "\"drawdownPct\":" + DoubleToString(t.drawdownPct, 2) + ",";
   j += "\"todayProfit\":" + DoubleToString(t.todayProfit, 2) + ",";
   j += "\"openBuyCount\":" + IntegerToString(t.openBuyCount) + ",";
   j += "\"openSellCount\":" + IntegerToString(t.openSellCount) + ",";
   j += "\"pendingCount\":" + IntegerToString(t.pendingCount) + ",";
   j += "\"openBuyLots\":" + DoubleToString(t.openBuyLots, 2) + ",";
   j += "\"openSellLots\":" + DoubleToString(t.openSellLots, 2) + ",";
   j += "\"trimProfitPool\":" + DoubleToString(t.trimProfitPool, 2) + ",";
   j += "\"activeModule\":\"" + ModuleToId(t.activeModule) + "\",";
   j += "\"targetModule\":\"" + ModuleToId(t.targetModule) + "\",";
   j += "\"state\":\"" + StateToId(t.state) + "\",";
   j += "\"stateLabel\":\"" + ZSX_JsonEscape(StateToLabel(t.state)) + "\",";
   j += "\"stateReason\":\"" + ZSX_JsonEscape(t.stateReason) + "\",";
   j += "\"equityGuardTriggered\":" + (t.equityGuardTriggered ? "true" : "false") + ",";
   j += "\"lastAckCommandId\":" + IntegerToString(t.lastAckCommandId);
   j += "}";
   return j;
}

void ZSX_ParseHHMM(const string hhmm, int &hourOut, int &minOut)
{
   int sep = StringFind(hhmm, ":");
   if(sep <= 0) return;
   int h = (int)StringToInteger(StringSubstr(hhmm, 0, sep));
   int m = (int)StringToInteger(StringSubstr(hhmm, sep + 1));
   if(h >= 0 && h <= 23 && m >= 0 && m <= 59)
   {
      hourOut = h;
      minOut  = m;
   }
}

bool ZSX_ApplyConfigJson(const string responseJson, ZSXRemoteConfig &cfg)
{
   string cfgObj = ZSX_JsonGetObject(responseJson, "config");
   if(cfgObj == "") cfgObj = responseJson;

   cfg.power           = ZSX_JsonGetBool(cfgObj, "power", cfg.power);
   string stopModeStr  = ZSX_JsonGetString(cfgObj, "stopMode", "");
   if(stopModeStr == "HARD_LOCK") cfg.stopMode = STOP_HARD_LOCK;
   else if(stopModeStr == "SAFE") cfg.stopMode = STOP_SAFE;

   string targetModStr = ZSX_JsonGetString(cfgObj, "targetModule", "");
   if(targetModStr != "")
      cfg.targetModule = IdToModule(targetModStr, cfg.targetModule);

   cfg.maxSpreadPoints = ZSX_JsonGetDouble(cfgObj, "maxSpreadPoints", cfg.maxSpreadPoints);

   // Daily target
   string dailyObj = ZSX_JsonGetObject(cfgObj, "dailyTarget");
   if(dailyObj != "")
   {
      cfg.dailyTargetEnabled = ZSX_JsonGetBool(dailyObj, "enabled", cfg.dailyTargetEnabled);
      cfg.dailyTargetUSC     = ZSX_JsonGetDouble(dailyObj, "targetUSC", cfg.dailyTargetUSC);
   }

   // Equity Guard + Daily Loss Limit + Peak-Equity DD
   string guardObj = ZSX_JsonGetObject(cfgObj, "equityGuard");
   if(guardObj != "")
   {
      cfg.equityGuardEnabled  = ZSX_JsonGetBool(guardObj, "enabled", cfg.equityGuardEnabled);
      cfg.equityGuardMaxDDPct = ZSX_JsonGetDouble(guardObj, "maxDDPct", cfg.equityGuardMaxDDPct);
      string actionStr        = ZSX_JsonGetString(guardObj, "action", "");
      if(actionStr == "HARD_LOCK_ONLY")      cfg.equityGuardAction = GUARD_HARD_LOCK_ONLY;
      else if(actionStr == "CLOSE_AND_LOCK") cfg.equityGuardAction = GUARD_CLOSE_AND_LOCK;
      cfg.dailyLossEnabled    = ZSX_JsonGetBool(guardObj, "dailyLossEnabled", cfg.dailyLossEnabled);
      cfg.dailyLossPct        = ZSX_JsonGetDouble(guardObj, "dailyLossPct", cfg.dailyLossPct);
      cfg.usePeakEquityDD     = ZSX_JsonGetBool(guardObj, "usePeakEquityDD", cfg.usePeakEquityDD);
   }

   // Schedule
   string schedObj = ZSX_JsonGetObject(cfgObj, "schedule");
   if(schedObj != "")
   {
      cfg.schedule.enabled        = ZSX_JsonGetBool(schedObj, "enabled", cfg.schedule.enabled);
      cfg.schedule.utcOffsetHours = ZSX_JsonGetInt(schedObj, "utcOffsetHours", cfg.schedule.utcOffsetHours);
      string startStr             = ZSX_JsonGetString(schedObj, "startTime", "");
      string endStr               = ZSX_JsonGetString(schedObj, "endTime", "");
      if(startStr != "") ZSX_ParseHHMM(startStr, cfg.schedule.startHour, cfg.schedule.startMinute);
      if(endStr != "")   ZSX_ParseHHMM(endStr, cfg.schedule.endHour, cfg.schedule.endMinute);
   }

   // Module params (3 Modul Fokus: 01 EMA Scalper, 02 Grid Limit, 03 PSAR Trend Pro)
   string paramsObj = ZSX_JsonGetObject(cfgObj, "params");
   if(paramsObj != "")
   {
      string emaObj = ZSX_JsonGetObject(paramsObj, "MOD_EMA_SCALPER");
      if(emaObj != "")
      {
         cfg.ema.baseLot           = ZSX_JsonGetDouble(emaObj, "baseLot", cfg.ema.baseLot);
         cfg.ema.timeframeMinutes  = ZSX_JsonGetInt(emaObj, "timeframeMinutes", cfg.ema.timeframeMinutes);
         cfg.ema.emaPeriod         = ZSX_JsonGetInt(emaObj, "emaPeriod", cfg.ema.emaPeriod);
         cfg.ema.tpPips            = ZSX_JsonGetDouble(emaObj, "tpPips", cfg.ema.tpPips);
         cfg.ema.layer3TpPips      = ZSX_JsonGetDouble(emaObj, "layer3TpPips", cfg.ema.layer3TpPips);
         cfg.ema.layerStepPips     = ZSX_JsonGetDouble(emaObj, "layerStepPips", cfg.ema.layerStepPips);
         cfg.ema.maxOpenPerSide    = ZSX_JsonGetInt(emaObj, "maxOpenPerSide", cfg.ema.maxOpenPerSide);
         cfg.ema.maxSingleLoss     = ZSX_JsonGetDouble(emaObj, "maxSingleLoss", cfg.ema.maxSingleLoss);
         cfg.ema.maxFloatingProfit = ZSX_JsonGetDouble(emaObj, "maxFloatingProfit", cfg.ema.maxFloatingProfit);
         cfg.ema.maxFloatingLoss   = ZSX_JsonGetDouble(emaObj, "maxFloatingLoss", cfg.ema.maxFloatingLoss);
         cfg.ema.basketExitEnabled = ZSX_JsonGetBool(emaObj, "basketExitEnabled", cfg.ema.basketExitEnabled);
         cfg.ema.basketProfitUSC   = ZSX_JsonGetDouble(emaObj, "basketProfitUSC", cfg.ema.basketProfitUSC);
         cfg.ema.cooldownSec       = ZSX_JsonGetInt(emaObj, "cooldownSec", cfg.ema.cooldownSec);
      }

      string glObj = ZSX_JsonGetObject(paramsObj, "MOD_GRID_LIMIT");
      if(glObj != "")
      {
         cfg.gridLimit.baseLot           = ZSX_JsonGetDouble(glObj, "baseLot", cfg.gridLimit.baseLot);
         cfg.gridLimit.gridStepUSD       = ZSX_JsonGetDouble(glObj, "gridStepUSD", cfg.gridLimit.gridStepUSD);
         cfg.gridLimit.takeProfitUSD     = ZSX_JsonGetDouble(glObj, "takeProfitUSD", cfg.gridLimit.takeProfitUSD);
         cfg.gridLimit.stopLossUSD       = ZSX_JsonGetDouble(glObj, "stopLossUSD", cfg.gridLimit.stopLossUSD);
         cfg.gridLimit.pendingLevels     = ZSX_JsonGetInt(glObj, "pendingLevels", cfg.gridLimit.pendingLevels);
         cfg.gridLimit.maxOpenPerSide    = ZSX_JsonGetInt(glObj, "maxOpenPerSide", cfg.gridLimit.maxOpenPerSide);
         cfg.gridLimit.autoTrimEnabled   = ZSX_JsonGetBool(glObj, "autoTrimEnabled", cfg.gridLimit.autoTrimEnabled);
         cfg.gridLimit.autoTrimMinLayers = ZSX_JsonGetInt(glObj, "autoTrimMinLayers", cfg.gridLimit.autoTrimMinLayers);
         cfg.gridLimit.autoTrimBufferUSC = ZSX_JsonGetDouble(glObj, "autoTrimBufferUSC", cfg.gridLimit.autoTrimBufferUSC);
         cfg.gridLimit.sideCutLossUSC    = ZSX_JsonGetDouble(glObj, "sideCutLossUSC", cfg.gridLimit.sideCutLossUSC);
         cfg.gridLimit.sideBasketTpUSC   = ZSX_JsonGetDouble(glObj, "sideBasketTpUSC", cfg.gridLimit.sideBasketTpUSC);
         cfg.gridLimit.cutCooldownSec    = ZSX_JsonGetInt(glObj, "cutCooldownSec", cfg.gridLimit.cutCooldownSec);
      }

      string psObj = ZSX_JsonGetObject(paramsObj, "MOD_PSAR_TREND");
      if(psObj != "")
      {
         cfg.psarTrend.baseLot            = ZSX_JsonGetDouble(psObj, "baseLot", cfg.psarTrend.baseLot);
         cfg.psarTrend.timeframeMinutes   = ZSX_JsonGetInt(psObj, "timeframeMinutes", cfg.psarTrend.timeframeMinutes);
         cfg.psarTrend.psarStep           = ZSX_JsonGetDouble(psObj, "psarStep", cfg.psarTrend.psarStep);
         cfg.psarTrend.psarMax            = ZSX_JsonGetDouble(psObj, "psarMax", cfg.psarTrend.psarMax);
         cfg.psarTrend.freshFlipOnly      = ZSX_JsonGetBool(psObj, "freshFlipOnly", cfg.psarTrend.freshFlipOnly);
         cfg.psarTrend.useHtfPsar         = ZSX_JsonGetBool(psObj, "useHtfPsar", cfg.psarTrend.useHtfPsar);
         cfg.psarTrend.htfMinutes         = ZSX_JsonGetInt(psObj, "htfMinutes", cfg.psarTrend.htfMinutes);
         cfg.psarTrend.useEmaFilter       = ZSX_JsonGetBool(psObj, "useEmaFilter", cfg.psarTrend.useEmaFilter);
         cfg.psarTrend.emaPeriod          = ZSX_JsonGetInt(psObj, "emaPeriod", cfg.psarTrend.emaPeriod);
         cfg.psarTrend.useVolFilter       = ZSX_JsonGetBool(psObj, "useVolFilter", cfg.psarTrend.useVolFilter);
         cfg.psarTrend.volMultiplier      = ZSX_JsonGetDouble(psObj, "volMultiplier", cfg.psarTrend.volMultiplier);
         cfg.psarTrend.usePsarTrail       = ZSX_JsonGetBool(psObj, "usePsarTrail", cfg.psarTrend.usePsarTrail);
         cfg.psarTrend.psarBufferPips     = ZSX_JsonGetDouble(psObj, "psarBufferPips", cfg.psarTrend.psarBufferPips);
         cfg.psarTrend.tpPips             = ZSX_JsonGetDouble(psObj, "tpPips", cfg.psarTrend.tpPips);
         cfg.psarTrend.slPips             = ZSX_JsonGetDouble(psObj, "slPips", cfg.psarTrend.slPips);
         cfg.psarTrend.beTriggerPips      = ZSX_JsonGetDouble(psObj, "beTriggerPips", cfg.psarTrend.beTriggerPips);
         cfg.psarTrend.closeOnPsarFlip    = ZSX_JsonGetBool(psObj, "closeOnPsarFlip", cfg.psarTrend.closeOnPsarFlip);
         cfg.psarTrend.maxDistFromEmaPips = ZSX_JsonGetDouble(psObj, "maxDistFromEmaPips", cfg.psarTrend.maxDistFromEmaPips);
         cfg.psarTrend.maxOpenPerSide     = ZSX_JsonGetInt(psObj, "maxOpenPerSide", cfg.psarTrend.maxOpenPerSide);
         cfg.psarTrend.cooldownSec        = ZSX_JsonGetInt(psObj, "cooldownSec", cfg.psarTrend.cooldownSec);
      }

      string grObj = ZSX_JsonGetObject(paramsObj, "MOD_GILINGAN_RECOVERY");
      if(grObj != "")
      {
         cfg.gilingRec.baseLot             = ZSX_JsonGetDouble(grObj, "baseLot", cfg.gilingRec.baseLot);
         cfg.gilingRec.timeframeMinutes    = ZSX_JsonGetInt(grObj, "timeframeMinutes", cfg.gilingRec.timeframeMinutes);
         cfg.gilingRec.rsiPeriod           = ZSX_JsonGetInt(grObj, "rsiPeriod", cfg.gilingRec.rsiPeriod);
         cfg.gilingRec.rsiBuyLevel         = ZSX_JsonGetDouble(grObj, "rsiBuyLevel", cfg.gilingRec.rsiBuyLevel);
         cfg.gilingRec.rsiSellLevel        = ZSX_JsonGetDouble(grObj, "rsiSellLevel", cfg.gilingRec.rsiSellLevel);
         cfg.gilingRec.layerStepUSD        = ZSX_JsonGetDouble(grObj, "layerStepUSD", cfg.gilingRec.layerStepUSD);
         cfg.gilingRec.lotMultiplier       = ZSX_JsonGetDouble(grObj, "lotMultiplier", cfg.gilingRec.lotMultiplier);
         cfg.gilingRec.maxLayers           = ZSX_JsonGetInt(grObj, "maxLayers", cfg.gilingRec.maxLayers);
         cfg.gilingRec.maxLot              = ZSX_JsonGetDouble(grObj, "maxLot", cfg.gilingRec.maxLot);
         cfg.gilingRec.cutLossStepUSD      = ZSX_JsonGetDouble(grObj, "cutLossStepUSD", cfg.gilingRec.cutLossStepUSD);
         cfg.gilingRec.cutLossMoney        = ZSX_JsonGetDouble(grObj, "cutLossMoney", cfg.gilingRec.cutLossMoney);
         cfg.gilingRec.reopenSameTotalLot  = ZSX_JsonGetBool(grObj, "reopenSameTotalLot", cfg.gilingRec.reopenSameTotalLot);
         cfg.gilingRec.recoveryTriggerPips = ZSX_JsonGetDouble(grObj, "recoveryTriggerPips", cfg.gilingRec.recoveryTriggerPips);
         cfg.gilingRec.tpPips              = ZSX_JsonGetDouble(grObj, "tpPips", cfg.gilingRec.tpPips);
         cfg.gilingRec.slPlusLockPips       = ZSX_JsonGetDouble(grObj, "slPlusLockPips", cfg.gilingRec.slPlusLockPips);
         cfg.gilingRec.slPlusTrailPips      = ZSX_JsonGetDouble(grObj, "slPlusTrailPips", cfg.gilingRec.slPlusTrailPips);
         cfg.gilingRec.cooldownSec          = ZSX_JsonGetInt(grObj, "cooldownSec", cfg.gilingRec.cooldownSec);
         cfg.gilingRec.useRecoveryEmaFilter = ZSX_JsonGetBool(grObj, "useRecoveryEmaFilter", cfg.gilingRec.useRecoveryEmaFilter);
         cfg.gilingRec.recoveryEmaPeriod    = ZSX_JsonGetInt(grObj, "recoveryEmaPeriod", cfg.gilingRec.recoveryEmaPeriod);
         cfg.gilingRec.useRecoveryStep      = ZSX_JsonGetBool(grObj, "useRecoveryStep", cfg.gilingRec.useRecoveryStep);
         cfg.gilingRec.recoveryStepUSD      = ZSX_JsonGetDouble(grObj, "recoveryStepUSD", cfg.gilingRec.recoveryStepUSD);
         cfg.gilingRec.useRsiZoneCap        = ZSX_JsonGetBool(grObj, "useRsiZoneCap", cfg.gilingRec.useRsiZoneCap);
         cfg.gilingRec.rsiBuyMax            = ZSX_JsonGetDouble(grObj, "rsiBuyMax", cfg.gilingRec.rsiBuyMax);
         cfg.gilingRec.rsiSellMin           = ZSX_JsonGetDouble(grObj, "rsiSellMin", cfg.gilingRec.rsiSellMin);
         cfg.gilingRec.basketTpMoney        = ZSX_JsonGetDouble(grObj, "basketTpMoney", cfg.gilingRec.basketTpMoney);
         cfg.gilingRec.useMomentumRide      = ZSX_JsonGetBool(grObj, "useMomentumRide", cfg.gilingRec.useMomentumRide);
         cfg.gilingRec.velocityPips10s      = ZSX_JsonGetDouble(grObj, "velocityPips10s", cfg.gilingRec.velocityPips10s);
         cfg.gilingRec.reversalSnapPips     = ZSX_JsonGetDouble(grObj, "reversalSnapPips", cfg.gilingRec.reversalSnapPips);
         cfg.gilingRec.usePartialRecLock    = ZSX_JsonGetBool(grObj, "usePartialRecLock", cfg.gilingRec.usePartialRecLock);
         cfg.gilingRec.partialRecTriggerPct = ZSX_JsonGetDouble(grObj, "partialRecTriggerPct", cfg.gilingRec.partialRecTriggerPct);
         cfg.gilingRec.partialRecLockPct    = ZSX_JsonGetDouble(grObj, "partialRecLockPct", cfg.gilingRec.partialRecLockPct);
         cfg.gilingRec.useRecoveryLayerCap  = ZSX_JsonGetBool(grObj, "useRecoveryLayerCap", cfg.gilingRec.useRecoveryLayerCap);
         cfg.gilingRec.maxRecoveryLayers    = ZSX_JsonGetInt(grObj, "maxRecoveryLayers", cfg.gilingRec.maxRecoveryLayers);
         cfg.gilingRec.useAntiPingPong      = ZSX_JsonGetBool(grObj, "useAntiPingPong", cfg.gilingRec.useAntiPingPong);
         cfg.gilingRec.cutLossCooldownSec   = ZSX_JsonGetInt(grObj, "cutLossCooldownSec", cfg.gilingRec.cutLossCooldownSec);
         cfg.gilingRec.maxConsecCutLoss     = ZSX_JsonGetInt(grObj, "maxConsecCutLoss", cfg.gilingRec.maxConsecCutLoss);
         cfg.gilingRec.whipsawPauseMin      = ZSX_JsonGetInt(grObj, "whipsawPauseMin", cfg.gilingRec.whipsawPauseMin);
         cfg.gilingRec.usePipsPartialLock   = ZSX_JsonGetBool(grObj, "usePipsPartialLock", cfg.gilingRec.usePipsPartialLock);
         cfg.gilingRec.pipsPartialTrigger   = ZSX_JsonGetDouble(grObj, "pipsPartialTrigger", cfg.gilingRec.pipsPartialTrigger);
         cfg.gilingRec.useDebtResetGuard    = ZSX_JsonGetBool(grObj, "useDebtResetGuard", cfg.gilingRec.useDebtResetGuard);
         cfg.gilingRec.maxRecoveryCutCycles = ZSX_JsonGetInt(grObj, "maxRecoveryCutCycles", cfg.gilingRec.maxRecoveryCutCycles);
      }
   }

   // Pending emergency command
   string cmdObj = ZSX_JsonGetObject(responseJson, "pendingCommand");
   if(cmdObj != "")
   {
      cfg.pendingCommandId   = ZSX_JsonGetLong(cmdObj, "id", 0);
      cfg.pendingCommandType = ZSX_JsonGetString(cmdObj, "type", "");
   }
   else
   {
      cfg.pendingCommandId   = 0;
      cfg.pendingCommandType = "";
   }

   return true;
}

bool ZSX_SyncWithServer(const string baseUrl,
                        const string apiKey,
                        const int timeoutMs,
                        const ZSXTelemetry &telemetry,
                        ZSXRemoteConfig &cfg,
                        string &statusOut)
{
   if(MQLInfoInteger(MQL_TESTER))
   {
      statusOut = "STRATEGY TESTER (OFFLINE)";
      return false;
   }

   if(baseUrl == "")
   {
      statusOut = "LOCAL MODE (NO URL)";
      return false;
   }

   string url = baseUrl;
   if(StringGetCharacter(url, StringLen(url) - 1) == '/')
      url = StringSubstr(url, 0, StringLen(url) - 1);
   url += "/api/ea/sync";

   string payload = ZSX_BuildTelemetryJson(telemetry);
   char postData[];
   int bytes = StringToCharArray(payload, postData, 0, WHOLE_ARRAY, CP_UTF8);
   if(bytes > 0 && postData[bytes - 1] == 0)
      ArrayResize(postData, bytes - 1);

   string headers = "Content-Type: application/json\r\n"
                    "X-API-Key: " + apiKey + "\r\n";

   char   result[];
   string resultHeaders = "";

   ResetLastError();
   int httpCode = WebRequest("POST", url, headers, timeoutMs, postData, result, resultHeaders);

   if(httpCode == -1)
   {
      int err = GetLastError();
      if(err == 4014)
         statusOut = "ERR 4014: Tambahkan URL ke Allow WebRequest di MT5 Options!";
      else
         statusOut = "HTTP ERR #" + IntegerToString(err);
      return false;
   }

   if(httpCode != 200)
   {
      statusOut = "HTTP " + IntegerToString(httpCode);
      return false;
   }

   string responseText = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   if(ZSX_ApplyConfigJson(responseText, cfg))
   {
      statusOut = "SYNC OK";
      return true;
   }

   statusOut = "PARSE ERR";
   return false;
}

#endif
