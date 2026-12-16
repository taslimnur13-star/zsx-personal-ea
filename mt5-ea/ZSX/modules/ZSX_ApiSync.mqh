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

   // Equity Guard
   string guardObj = ZSX_JsonGetObject(cfgObj, "equityGuard");
   if(guardObj != "")
   {
      cfg.equityGuardEnabled  = ZSX_JsonGetBool(guardObj, "enabled", cfg.equityGuardEnabled);
      cfg.equityGuardMaxDDPct = ZSX_JsonGetDouble(guardObj, "maxDDPct", cfg.equityGuardMaxDDPct);
      string actionStr        = ZSX_JsonGetString(guardObj, "action", "");
      if(actionStr == "HARD_LOCK_ONLY")     cfg.equityGuardAction = GUARD_HARD_LOCK_ONLY;
      else if(actionStr == "CLOSE_AND_LOCK") cfg.equityGuardAction = GUARD_CLOSE_AND_LOCK;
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

   // Module params
   string paramsObj = ZSX_JsonGetObject(cfgObj, "params");
   if(paramsObj != "")
   {
      string gridObj = ZSX_JsonGetObject(paramsObj, "MOD_GRID_SCALPER");
      if(gridObj != "")
      {
         cfg.grid.baseLot           = ZSX_JsonGetDouble(gridObj, "baseLot", cfg.grid.baseLot);
         cfg.grid.gridStepUSD       = ZSX_JsonGetDouble(gridObj, "gridStepUSD", cfg.grid.gridStepUSD);
         cfg.grid.takeProfitUSD     = ZSX_JsonGetDouble(gridObj, "takeProfitUSD", cfg.grid.takeProfitUSD);
         cfg.grid.pendingLevels     = ZSX_JsonGetInt(gridObj, "pendingLevels", cfg.grid.pendingLevels);
         cfg.grid.maxOpenPerSide    = ZSX_JsonGetInt(gridObj, "maxOpenPerSide", cfg.grid.maxOpenPerSide);
         cfg.grid.autoTrimEnabled   = ZSX_JsonGetBool(gridObj, "autoTrimEnabled", cfg.grid.autoTrimEnabled);
         cfg.grid.autoTrimMinLayers = ZSX_JsonGetInt(gridObj, "autoTrimMinLayers", cfg.grid.autoTrimMinLayers);
         cfg.grid.autoTrimBufferUSC = ZSX_JsonGetDouble(gridObj, "autoTrimBufferUSC", cfg.grid.autoTrimBufferUSC);
      }

      string rsiObj = ZSX_JsonGetObject(paramsObj, "MOD_RSI_AVERAGING");
      if(rsiObj != "")
      {
         cfg.rsi.baseLot             = ZSX_JsonGetDouble(rsiObj, "baseLot", cfg.rsi.baseLot);
         cfg.rsi.timeframeMinutes    = ZSX_JsonGetInt(rsiObj, "timeframeMinutes", cfg.rsi.timeframeMinutes);
         cfg.rsi.rsiPeriod           = ZSX_JsonGetInt(rsiObj, "rsiPeriod", cfg.rsi.rsiPeriod);
         cfg.rsi.rsiOverbought       = ZSX_JsonGetDouble(rsiObj, "rsiOverbought", cfg.rsi.rsiOverbought);
         cfg.rsi.rsiOversold         = ZSX_JsonGetDouble(rsiObj, "rsiOversold", cfg.rsi.rsiOversold);
         cfg.rsi.useEmaFilter        = ZSX_JsonGetBool(rsiObj, "useEmaFilter", cfg.rsi.useEmaFilter);
         cfg.rsi.emaPeriod           = ZSX_JsonGetInt(rsiObj, "emaPeriod", cfg.rsi.emaPeriod);
         cfg.rsi.atrPeriod           = ZSX_JsonGetInt(rsiObj, "atrPeriod", cfg.rsi.atrPeriod);
         cfg.rsi.atrMultiplier       = ZSX_JsonGetDouble(rsiObj, "atrMultiplier", cfg.rsi.atrMultiplier);
         cfg.rsi.minStepUSD          = ZSX_JsonGetDouble(rsiObj, "minStepUSD", cfg.rsi.minStepUSD);
         cfg.rsi.lotMultiplier       = ZSX_JsonGetDouble(rsiObj, "lotMultiplier", cfg.rsi.lotMultiplier);
         cfg.rsi.maxLot              = ZSX_JsonGetDouble(rsiObj, "maxLot", cfg.rsi.maxLot);
         cfg.rsi.maxLayersPerSide    = ZSX_JsonGetInt(rsiObj, "maxLayersPerSide", cfg.rsi.maxLayersPerSide);
         cfg.rsi.basketTpUSD         = ZSX_JsonGetDouble(rsiObj, "basketTpUSD", cfg.rsi.basketTpUSD);
         cfg.rsi.basketTpUSC         = ZSX_JsonGetDouble(rsiObj, "basketTpUSC", cfg.rsi.basketTpUSC);
         cfg.rsi.allowRecoveryInSafe = ZSX_JsonGetBool(rsiObj, "allowRecoveryInSafe", cfg.rsi.allowRecoveryInSafe);
      }

      string trendObj = ZSX_JsonGetObject(paramsObj, "MOD_TREND_BREAKOUT");
      if(trendObj != "")
      {
         cfg.trend.baseLot             = ZSX_JsonGetDouble(trendObj, "baseLot", cfg.trend.baseLot);
         cfg.trend.timeframeMinutes    = ZSX_JsonGetInt(trendObj, "timeframeMinutes", cfg.trend.timeframeMinutes);
         cfg.trend.lookbackBars        = ZSX_JsonGetInt(trendObj, "lookbackBars", cfg.trend.lookbackBars);
         cfg.trend.useEmaFilter        = ZSX_JsonGetBool(trendObj, "useEmaFilter", cfg.trend.useEmaFilter);
         cfg.trend.emaPeriod           = ZSX_JsonGetInt(trendObj, "emaPeriod", cfg.trend.emaPeriod);
         cfg.trend.atrPeriod           = ZSX_JsonGetInt(trendObj, "atrPeriod", cfg.trend.atrPeriod);
         cfg.trend.slAtrMultiplier     = ZSX_JsonGetDouble(trendObj, "slAtrMultiplier", cfg.trend.slAtrMultiplier);
         cfg.trend.minSlUSD            = ZSX_JsonGetDouble(trendObj, "minSlUSD", cfg.trend.minSlUSD);
         cfg.trend.rrRatio             = ZSX_JsonGetDouble(trendObj, "rrRatio", cfg.trend.rrRatio);
         cfg.trend.breakevenTriggerUSD = ZSX_JsonGetDouble(trendObj, "breakevenTriggerUSD", cfg.trend.breakevenTriggerUSD);
         cfg.trend.breakevenLockUSD    = ZSX_JsonGetDouble(trendObj, "breakevenLockUSD", cfg.trend.breakevenLockUSD);
         cfg.trend.trailingStartUSD    = ZSX_JsonGetDouble(trendObj, "trailingStartUSD", cfg.trend.trailingStartUSD);
         cfg.trend.trailingDistUSD     = ZSX_JsonGetDouble(trendObj, "trailingDistUSD", cfg.trend.trailingDistUSD);
         cfg.trend.maxOpenPositions    = ZSX_JsonGetInt(trendObj, "maxOpenPositions", cfg.trend.maxOpenPositions);
      }

      string recObj = ZSX_JsonGetObject(paramsObj, "MOD_RECOVERY_HEDGE");
      if(recObj != "")
      {
         cfg.recovery.hedgeRatio        = ZSX_JsonGetDouble(recObj, "hedgeRatio", cfg.recovery.hedgeRatio);
         cfg.recovery.maxHedgeLot       = ZSX_JsonGetDouble(recObj, "maxHedgeLot", cfg.recovery.maxHedgeLot);
         cfg.recovery.maxHedgeOrders    = ZSX_JsonGetInt(recObj, "maxHedgeOrders", cfg.recovery.maxHedgeOrders);
         cfg.recovery.triggerLossAmount = ZSX_JsonGetDouble(recObj, "triggerLossAmount", cfg.recovery.triggerLossAmount);
         cfg.recovery.hedgeTpUSD        = ZSX_JsonGetDouble(recObj, "hedgeTpUSD", cfg.recovery.hedgeTpUSD);
         cfg.recovery.hedgeSlUSD        = ZSX_JsonGetDouble(recObj, "hedgeSlUSD", cfg.recovery.hedgeSlUSD);
         cfg.recovery.hedgeCooldownSec  = ZSX_JsonGetInt(recObj, "hedgeCooldownSec", cfg.recovery.hedgeCooldownSec);
         cfg.recovery.trimBufferAmount  = ZSX_JsonGetDouble(recObj, "trimBufferAmount", cfg.recovery.trimBufferAmount);
         cfg.recovery.basketExitProfit  = ZSX_JsonGetDouble(recObj, "basketExitProfit", cfg.recovery.basketExitProfit);
      }

      string fpObj = ZSX_JsonGetObject(paramsObj, "MOD_FOUR_PART_BOX");
      if(fpObj != "")
      {
         cfg.fourPart.baseLot             = ZSX_JsonGetDouble(fpObj, "baseLot", cfg.fourPart.baseLot);
         cfg.fourPart.lotMultiplier       = ZSX_JsonGetDouble(fpObj, "lotMultiplier", cfg.fourPart.lotMultiplier);
         cfg.fourPart.maxLot              = ZSX_JsonGetDouble(fpObj, "maxLot", cfg.fourPart.maxLot);
         cfg.fourPart.maxLayers           = ZSX_JsonGetInt(fpObj, "maxLayers", cfg.fourPart.maxLayers);
         cfg.fourPart.timeframeMinutes    = ZSX_JsonGetInt(fpObj, "timeframeMinutes", cfg.fourPart.timeframeMinutes);
         cfg.fourPart.utcOffsetHours      = ZSX_JsonGetInt(fpObj, "utcOffsetHours", cfg.fourPart.utcOffsetHours);
         string bStart                    = ZSX_JsonGetString(fpObj, "boxStartTime", "");
         string bEnd                      = ZSX_JsonGetString(fpObj, "boxEndTime", "");
         string eStart                    = ZSX_JsonGetString(fpObj, "entryStartTime", "");
         string eEnd                      = ZSX_JsonGetString(fpObj, "entryEndTime", "");
         if(bStart != "") ZSX_ParseHHMM(bStart, cfg.fourPart.boxStartHour, cfg.fourPart.boxStartMinute);
         if(bEnd   != "") ZSX_ParseHHMM(bEnd,   cfg.fourPart.boxEndHour,   cfg.fourPart.boxEndMinute);
         if(eStart != "") ZSX_ParseHHMM(eStart, cfg.fourPart.entryStartHour, cfg.fourPart.entryStartMinute);
         if(eEnd   != "") ZSX_ParseHHMM(eEnd,   cfg.fourPart.entryEndHour,   cfg.fourPart.entryEndMinute);
         cfg.fourPart.minDominancePct     = ZSX_JsonGetDouble(fpObj, "minDominancePct", cfg.fourPart.minDominancePct);
         cfg.fourPart.layer2LossUSC       = ZSX_JsonGetDouble(fpObj, "layer2LossUSC", cfg.fourPart.layer2LossUSC);
         cfg.fourPart.layer3LossUSC       = ZSX_JsonGetDouble(fpObj, "layer3LossUSC", cfg.fourPart.layer3LossUSC);
         cfg.fourPart.layer2TpPct         = ZSX_JsonGetDouble(fpObj, "layer2TpPct", cfg.fourPart.layer2TpPct);
         cfg.fourPart.layer3SellTpPct     = ZSX_JsonGetDouble(fpObj, "layer3SellTpPct", cfg.fourPart.layer3SellTpPct);
         cfg.fourPart.minTpRoomUSD        = ZSX_JsonGetDouble(fpObj, "minTpRoomUSD", cfg.fourPart.minTpRoomUSD);
         cfg.fourPart.cycleCooldownSec    = ZSX_JsonGetInt(fpObj, "cycleCooldownSec", cfg.fourPart.cycleCooldownSec);
         cfg.fourPart.useEmaFilter        = ZSX_JsonGetBool(fpObj, "useEmaFilter", cfg.fourPart.useEmaFilter);
         cfg.fourPart.emaPeriod           = ZSX_JsonGetInt(fpObj, "emaPeriod", cfg.fourPart.emaPeriod);
         cfg.fourPart.allowRecoveryInSafe = ZSX_JsonGetBool(fpObj, "allowRecoveryInSafe", cfg.fourPart.allowRecoveryInSafe);
         cfg.fourPart.ensureProfitTp      = ZSX_JsonGetBool(fpObj, "ensureProfitTp", cfg.fourPart.ensureProfitTp);
         cfg.fourPart.drawBoxOnChart      = ZSX_JsonGetBool(fpObj, "drawBoxOnChart", cfg.fourPart.drawBoxOnChart);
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
      ArrayResize(postData, bytes - 1); // Hapus null-terminator agar JSON valid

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
