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
      if(actionStr == "HARD_LOCK_ONLY")      cfg.equityGuardAction = GUARD_HARD_LOCK_ONLY;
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

   // Module params (Grid Stop Scalper, Trend Breakout & Candle Momentum)
   string paramsObj = ZSX_JsonGetObject(cfgObj, "params");
   if(paramsObj != "")
   {
      string gridObj = ZSX_JsonGetObject(paramsObj, "MOD_GRID_SCALPER");
      if(gridObj != "")
      {
         cfg.grid.baseLot         = ZSX_JsonGetDouble(gridObj, "baseLot", cfg.grid.baseLot);
         cfg.grid.lotMultiplier   = ZSX_JsonGetDouble(gridObj, "lotMultiplier", cfg.grid.lotMultiplier);
         cfg.grid.layersPerSide   = ZSX_JsonGetInt(gridObj, "layersPerSide", cfg.grid.layersPerSide);
         cfg.grid.stepPips        = ZSX_JsonGetDouble(gridObj, "stepPips", cfg.grid.stepPips);
         cfg.grid.tpAfterLastPips = ZSX_JsonGetDouble(gridObj, "tpAfterLastPips", cfg.grid.tpAfterLastPips);
         cfg.grid.slPips          = ZSX_JsonGetDouble(gridObj, "slPips", cfg.grid.slPips);
         cfg.grid.cooldownSec     = ZSX_JsonGetInt(gridObj, "cooldownSec", cfg.grid.cooldownSec);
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

      string momObj = ZSX_JsonGetObject(paramsObj, "MOD_CANDLE_MOMENTUM");
      if(momObj != "")
      {
         cfg.momentum.baseLot               = ZSX_JsonGetDouble(momObj, "baseLot", cfg.momentum.baseLot);
         cfg.momentum.timeframeMinutes      = ZSX_JsonGetInt(momObj, "timeframeMinutes", cfg.momentum.timeframeMinutes);
         cfg.momentum.minBodyPips           = ZSX_JsonGetDouble(momObj, "minBodyPips", cfg.momentum.minBodyPips);
         cfg.momentum.minBodyRatioPct       = ZSX_JsonGetDouble(momObj, "minBodyRatioPct", cfg.momentum.minBodyRatioPct);
         cfg.momentum.avgBodyBars           = ZSX_JsonGetInt(momObj, "avgBodyBars", cfg.momentum.avgBodyBars);
         cfg.momentum.bodyMultiplier        = ZSX_JsonGetDouble(momObj, "bodyMultiplier", cfg.momentum.bodyMultiplier);
         cfg.momentum.useEmaFilter          = ZSX_JsonGetBool(momObj, "useEmaFilter", cfg.momentum.useEmaFilter);
         cfg.momentum.emaPeriod             = ZSX_JsonGetInt(momObj, "emaPeriod", cfg.momentum.emaPeriod);
         cfg.momentum.tpPips                = ZSX_JsonGetDouble(momObj, "tpPips", cfg.momentum.tpPips);
         cfg.momentum.slPips                = ZSX_JsonGetDouble(momObj, "slPips", cfg.momentum.slPips);
         cfg.momentum.trailingEnabled       = ZSX_JsonGetBool(momObj, "trailingEnabled", cfg.momentum.trailingEnabled);
         cfg.momentum.trailingStartPips     = ZSX_JsonGetDouble(momObj, "trailingStartPips", cfg.momentum.trailingStartPips);
         cfg.momentum.trailingDistPips      = ZSX_JsonGetDouble(momObj, "trailingDistPips", cfg.momentum.trailingDistPips);
         cfg.momentum.closeOnOppositeCandle = ZSX_JsonGetBool(momObj, "closeOnOppositeCandle", cfg.momentum.closeOnOppositeCandle);
         cfg.momentum.maxOpenPositions      = ZSX_JsonGetInt(momObj, "maxOpenPositions", cfg.momentum.maxOpenPositions);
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
