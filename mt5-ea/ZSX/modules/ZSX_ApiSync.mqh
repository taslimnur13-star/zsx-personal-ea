//+------------------------------------------------------------------+
//|                                                  ZSX_ApiSync.mqh |
//|           HTTP WebRequest Sync Client for ZS-X Web Dashboard     |
//|       v6.00: Order Engine (Buy/Sell Stop) + Gilingan Recovery    |
//+------------------------------------------------------------------+
#ifndef __ZSX_APISYNC_MQH__
#define __ZSX_APISYNC_MQH__

#include "ZSX_Types.mqh"
#include "ZSX_Json.mqh"

string ZSX_BuildTelemetryJson(const ZSXTelemetry &t)
{
   int digits = (int)SymbolInfoInteger(t.symbol, SYMBOL_DIGITS);
   string posJson = (t.activePositionsJson != "") ? t.activePositionsJson : "[]";

   string j = "{";
   j += "\"accountNumber\":" + IntegerToString(t.accountNumber) + ",";
   j += "\"accountCurrency\":\"" + ZSX_JsonEscape(t.accountCurrency) + "\",";
   j += "\"symbol\":\"" + ZSX_JsonEscape(t.symbol) + "\",";
   j += "\"bid\":" + DoubleToString(t.bid, digits) + ",";
   j += "\"ask\":" + DoubleToString(t.ask, digits) + ",";
   j += "\"spreadPoints\":" + DoubleToString(t.spreadPoints, 1) + ",";
   j += "\"balance\":" + DoubleToString(t.balance, 2) + ",";
   j += "\"equity\":" + DoubleToString(t.equity, 2) + ",";
   j += "\"freeMargin\":" + DoubleToString(t.freeMargin, 2) + ",";
   j += "\"floatingPL\":" + DoubleToString(t.floatingPL, 2) + ",";
   j += "\"drawdownPct\":" + DoubleToString(t.drawdownPct, 2) + ",";
   j += "\"todayProfit\":" + DoubleToString(t.todayProfit, 2) + ",";
   j += "\"todayTrades\":" + IntegerToString(t.todayTrades) + ",";
   j += "\"todayWins\":" + IntegerToString(t.todayWins) + ",";
   j += "\"allTimeProfit\":" + DoubleToString(t.allTimeProfit, 2) + ",";
   j += "\"allTimeTrades\":" + IntegerToString(t.allTimeTrades) + ",";
   j += "\"allTimeWins\":" + IntegerToString(t.allTimeWins) + ",";
   j += "\"startBalance\":" + DoubleToString(t.startBalance, 2) + ",";
   j += "\"startDate\":\"" + ZSX_JsonEscape(t.startDate) + "\",";
   j += "\"buyStopPrice\":" + DoubleToString(t.buyStopPrice, digits) + ",";
   j += "\"sellStopPrice\":" + DoubleToString(t.sellStopPrice, digits) + ",";
   j += "\"buyLimitPrice\":" + DoubleToString(t.buyLimitPrice, digits) + ",";
   j += "\"sellLimitPrice\":" + DoubleToString(t.sellLimitPrice, digits) + ",";
   j += "\"cooldownLeftSec\":" + IntegerToString(t.cooldownLeftSec) + ",";
   j += "\"activePositions\":" + posJson + ",";
   j += "\"openBuyCount\":" + IntegerToString(t.openBuyCount) + ",";
   j += "\"openSellCount\":" + IntegerToString(t.openSellCount) + ",";
   j += "\"pendingCount\":" + IntegerToString(t.pendingCount) + ",";
   j += "\"openBuyLots\":" + DoubleToString(t.openBuyLots, 2) + ",";
   j += "\"openSellLots\":" + DoubleToString(t.openSellLots, 2) + ",";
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

   string modStr    = ZSX_JsonGetString(cfgObj, "targetModule", "");
   if(modStr != "") cfg.targetModule = IdToModule(modStr, cfg.targetModule);
   cfg.maxSpreadPoints = ZSX_JsonGetDouble(cfgObj, "maxSpreadPoints", cfg.maxSpreadPoints);

   // Daily target
   string dailyObj = ZSX_JsonGetObject(cfgObj, "dailyTarget");
   if(dailyObj != "")
   {
      cfg.dailyTargetEnabled  = ZSX_JsonGetBool(dailyObj, "enabled", cfg.dailyTargetEnabled);
      cfg.dailyTargetUSC      = ZSX_JsonGetDouble(dailyObj, "targetUSC", cfg.dailyTargetUSC);
      cfg.layerCloseMinLayers = ZSX_JsonGetInt(dailyObj, "layerCloseMinLayers", cfg.layerCloseMinLayers);
      cfg.layerClosePct       = ZSX_JsonGetDouble(dailyObj, "layerClosePct", cfg.layerClosePct);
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

   // Parameter Modul (MOD_STOP_BREAKOUT & MOD_GILINGAN_RECOVERY)
   string paramsObj = ZSX_JsonGetObject(cfgObj, "params");
   if(paramsObj != "")
   {
      string sbObj = ZSX_JsonGetObject(paramsObj, "MOD_STOP_BREAKOUT");
      if(sbObj != "")
      {
         cfg.stopBreakout.lotSize          = ZSX_JsonGetDouble(sbObj, "lotSize", cfg.stopBreakout.lotSize);
         cfg.stopBreakout.layersPerSide    = ZSX_JsonGetInt(sbObj, "layersPerSide", cfg.stopBreakout.layersPerSide);
         cfg.stopBreakout.entryOffsetPips  = ZSX_JsonGetDouble(sbObj, "entryOffsetPips", cfg.stopBreakout.entryOffsetPips);
         cfg.stopBreakout.gridStepPips     = ZSX_JsonGetDouble(sbObj, "gridStepPips", cfg.stopBreakout.gridStepPips);
         cfg.stopBreakout.stopLossPips     = ZSX_JsonGetDouble(sbObj, "stopLossPips", cfg.stopBreakout.stopLossPips);
         cfg.stopBreakout.takeProfitPips   = ZSX_JsonGetDouble(sbObj, "takeProfitPips", cfg.stopBreakout.takeProfitPips);
         cfg.stopBreakout.basketTpMoney    = ZSX_JsonGetDouble(sbObj, "basketTpMoney", cfg.stopBreakout.basketTpMoney);
         cfg.stopBreakout.basketSlMoney    = ZSX_JsonGetDouble(sbObj, "basketSlMoney", cfg.stopBreakout.basketSlMoney);
         cfg.stopBreakout.ocoEnabled       = ZSX_JsonGetBool(sbObj, "ocoEnabled", cfg.stopBreakout.ocoEnabled);
         cfg.stopBreakout.trailStartPips   = ZSX_JsonGetDouble(sbObj, "trailStartPips", cfg.stopBreakout.trailStartPips);
         cfg.stopBreakout.beLockPips       = ZSX_JsonGetDouble(sbObj, "beLockPips", cfg.stopBreakout.beLockPips);
         cfg.stopBreakout.trailStepPips    = ZSX_JsonGetDouble(sbObj, "trailStepPips", cfg.stopBreakout.trailStepPips);
         cfg.stopBreakout.cooldownSec      = ZSX_JsonGetInt(sbObj, "cooldownSec", cfg.stopBreakout.cooldownSec);
         cfg.stopBreakout.maxPendingAgeSec = ZSX_JsonGetInt(sbObj, "maxPendingAgeSec", cfg.stopBreakout.maxPendingAgeSec);
         cfg.stopBreakout.h1CycleEnabled   = ZSX_JsonGetBool(sbObj, "h1CycleEnabled", cfg.stopBreakout.h1CycleEnabled);
         cfg.stopBreakout.h1CloseMinute    = ZSX_JsonGetInt(sbObj, "h1CloseMinute", cfg.stopBreakout.h1CloseMinute);
         cfg.stopBreakout.h1OpenMinute     = ZSX_JsonGetInt(sbObj, "h1OpenMinute", cfg.stopBreakout.h1OpenMinute);
      }

      string lbObj = ZSX_JsonGetObject(paramsObj, "MOD_LIMIT_BOUNCE");
      if(lbObj != "")
      {
         cfg.limitBounce.lotSize          = ZSX_JsonGetDouble(lbObj, "lotSize", cfg.limitBounce.lotSize);
         cfg.limitBounce.entryOffsetPips  = ZSX_JsonGetDouble(lbObj, "entryOffsetPips", cfg.limitBounce.entryOffsetPips);
         cfg.limitBounce.stopLossPips     = ZSX_JsonGetDouble(lbObj, "stopLossPips", cfg.limitBounce.stopLossPips);
         cfg.limitBounce.takeProfitPips   = ZSX_JsonGetDouble(lbObj, "takeProfitPips", cfg.limitBounce.takeProfitPips);
         cfg.limitBounce.ocoEnabled       = ZSX_JsonGetBool(lbObj, "ocoEnabled", cfg.limitBounce.ocoEnabled);
         cfg.limitBounce.followPrice      = ZSX_JsonGetBool(lbObj, "followPrice", cfg.limitBounce.followPrice);
         cfg.limitBounce.trailStartPips   = ZSX_JsonGetDouble(lbObj, "trailStartPips", cfg.limitBounce.trailStartPips);
         cfg.limitBounce.beLockPips       = ZSX_JsonGetDouble(lbObj, "beLockPips", cfg.limitBounce.beLockPips);
         cfg.limitBounce.trailStepPips    = ZSX_JsonGetDouble(lbObj, "trailStepPips", cfg.limitBounce.trailStepPips);
         cfg.limitBounce.cooldownSec      = ZSX_JsonGetInt(lbObj, "cooldownSec", cfg.limitBounce.cooldownSec);
         cfg.limitBounce.maxTradesPerDay  = ZSX_JsonGetInt(lbObj, "maxTradesPerDay", cfg.limitBounce.maxTradesPerDay);
         cfg.limitBounce.maxPendingAgeSec = ZSX_JsonGetInt(lbObj, "maxPendingAgeSec", cfg.limitBounce.maxPendingAgeSec);
      }

      string r9Obj = ZSX_JsonGetObject(paramsObj, "MOD_RSI_99_9");
      if(r9Obj != "")
      {
         cfg.rsi999.baseLot             = ZSX_JsonGetDouble(r9Obj, "baseLot", cfg.rsi999.baseLot);
         cfg.rsi999.timeframeMinutes    = ZSX_JsonGetInt(r9Obj, "timeframeMinutes", cfg.rsi999.timeframeMinutes);
         cfg.rsi999.rsiPeriod           = ZSX_JsonGetInt(r9Obj, "rsiPeriod", cfg.rsi999.rsiPeriod);
         cfg.rsi999.rsiBuyLevel         = ZSX_JsonGetDouble(r9Obj, "rsiBuyLevel", cfg.rsi999.rsiBuyLevel);
         cfg.rsi999.rsiBuyReentryLevel  = ZSX_JsonGetDouble(r9Obj, "rsiBuyReentryLevel", cfg.rsi999.rsiBuyReentryLevel);
         cfg.rsi999.rsiResetLevel       = ZSX_JsonGetDouble(r9Obj, "rsiResetLevel", cfg.rsi999.rsiResetLevel);
         cfg.rsi999.rsiSellLevel        = ZSX_JsonGetDouble(r9Obj, "rsiSellLevel", cfg.rsi999.rsiSellLevel);
         cfg.rsi999.rsiSellReentryLevel = ZSX_JsonGetDouble(r9Obj, "rsiSellReentryLevel", cfg.rsi999.rsiSellReentryLevel);
         cfg.rsi999.rsiHookDelta        = ZSX_JsonGetDouble(r9Obj, "rsiHookDelta", cfg.rsi999.rsiHookDelta);
         cfg.rsi999.maxLayers           = ZSX_JsonGetInt(r9Obj, "maxLayers", cfg.rsi999.maxLayers);
         cfg.rsi999.layerStepUSD        = ZSX_JsonGetDouble(r9Obj, "layerStepUSD", cfg.rsi999.layerStepUSD);
         cfg.rsi999.stepMultiplier      = ZSX_JsonGetDouble(r9Obj, "stepMultiplier", cfg.rsi999.stepMultiplier);
         cfg.rsi999.deepStepUSD         = ZSX_JsonGetDouble(r9Obj, "deepStepUSD", cfg.rsi999.deepStepUSD);
         cfg.rsi999.layerCooldownSec    = ZSX_JsonGetInt(r9Obj, "layerCooldownSec", cfg.rsi999.layerCooldownSec);
         cfg.rsi999.trailStartPips      = ZSX_JsonGetDouble(r9Obj, "trailStartPips", cfg.rsi999.trailStartPips);
         cfg.rsi999.trailDistancePips   = ZSX_JsonGetDouble(r9Obj, "trailDistancePips", cfg.rsi999.trailDistancePips);
         cfg.rsi999.cooldownSec         = ZSX_JsonGetInt(r9Obj, "cooldownSec", cfg.rsi999.cooldownSec);
      }

      string grObj = ZSX_JsonGetObject(paramsObj, "MOD_GILINGAN_RECOVERY");
      if(grObj != "")
      {
         cfg.gilingRec.baseLot              = ZSX_JsonGetDouble(grObj, "baseLot", cfg.gilingRec.baseLot);
         cfg.gilingRec.timeframeMinutes     = ZSX_JsonGetInt(grObj, "timeframeMinutes", cfg.gilingRec.timeframeMinutes);
         cfg.gilingRec.rsiPeriod            = ZSX_JsonGetInt(grObj, "rsiPeriod", cfg.gilingRec.rsiPeriod);
         cfg.gilingRec.rsiBuyLevel          = ZSX_JsonGetDouble(grObj, "rsiBuyLevel", cfg.gilingRec.rsiBuyLevel);
         cfg.gilingRec.rsiSellLevel         = ZSX_JsonGetDouble(grObj, "rsiSellLevel", cfg.gilingRec.rsiSellLevel);
         cfg.gilingRec.pendingOffsetPips    = ZSX_JsonGetDouble(grObj, "pendingOffsetPips", cfg.gilingRec.pendingOffsetPips);
         cfg.gilingRec.layerStepUSD         = ZSX_JsonGetDouble(grObj, "layerStepUSD", cfg.gilingRec.layerStepUSD);
         cfg.gilingRec.recoveryLayerStepUSD = ZSX_JsonGetDouble(grObj, "recoveryLayerStepUSD", cfg.gilingRec.recoveryLayerStepUSD);
         cfg.gilingRec.maxLayers            = ZSX_JsonGetInt(grObj, "maxLayers", cfg.gilingRec.maxLayers);
         cfg.gilingRec.maxLot               = ZSX_JsonGetDouble(grObj, "maxLot", cfg.gilingRec.maxLot);
         cfg.gilingRec.cutLossStepUSD       = ZSX_JsonGetDouble(grObj, "cutLossStepUSD", cfg.gilingRec.cutLossStepUSD);
         cfg.gilingRec.recoveryTriggerPips  = ZSX_JsonGetDouble(grObj, "recoveryTriggerPips", cfg.gilingRec.recoveryTriggerPips);
         cfg.gilingRec.tpPips               = ZSX_JsonGetDouble(grObj, "tpPips", cfg.gilingRec.tpPips);
         cfg.gilingRec.slPlusLockPips       = ZSX_JsonGetDouble(grObj, "slPlusLockPips", cfg.gilingRec.slPlusLockPips);
         cfg.gilingRec.slPlusTrailPips      = ZSX_JsonGetDouble(grObj, "slPlusTrailPips", cfg.gilingRec.slPlusTrailPips);
         cfg.gilingRec.cooldownSec          = ZSX_JsonGetInt(grObj, "cooldownSec", cfg.gilingRec.cooldownSec);
      }

      string obObj = ZSX_JsonGetObject(paramsObj, "MOD_OB_STAR");
      if(obObj != "")
      {
         cfg.obStar.timeframeMinutes = ZSX_JsonGetInt(obObj, "timeframeMinutes", cfg.obStar.timeframeMinutes);
         cfg.obStar.swingLen         = ZSX_JsonGetInt(obObj, "swingLen", cfg.obStar.swingLen);
         cfg.obStar.lookbackBars     = ZSX_JsonGetInt(obObj, "lookbackBars", cfg.obStar.lookbackBars);
         cfg.obStar.minStars         = ZSX_JsonGetInt(obObj, "minStars", cfg.obStar.minStars);
         cfg.obStar.riskPct          = ZSX_JsonGetDouble(obObj, "riskPct", cfg.obStar.riskPct);
         cfg.obStar.fixedLot         = ZSX_JsonGetDouble(obObj, "fixedLot", cfg.obStar.fixedLot);
         cfg.obStar.minRR            = ZSX_JsonGetDouble(obObj, "minRR", cfg.obStar.minRR);
         cfg.obStar.slBufferATR      = ZSX_JsonGetDouble(obObj, "slBufferATR", cfg.obStar.slBufferATR);
         cfg.obStar.expiryBars       = ZSX_JsonGetInt(obObj, "expiryBars", cfg.obStar.expiryBars);
         cfg.obStar.beAtRR           = ZSX_JsonGetDouble(obObj, "beAtRR", cfg.obStar.beAtRR);
         cfg.obStar.rrFallback       = ZSX_JsonGetBool(obObj, "rrFallback", cfg.obStar.rrFallback);
      }

      string znObj = ZSX_JsonGetObject(paramsObj, "MOD_RSI_ZONE");
      if(znObj != "")
      {
         cfg.rsiZone.baseLot          = ZSX_JsonGetDouble(znObj, "baseLot", cfg.rsiZone.baseLot);
         cfg.rsiZone.timeframeMinutes = ZSX_JsonGetInt(znObj, "timeframeMinutes", cfg.rsiZone.timeframeMinutes);
         cfg.rsiZone.rsiPeriod        = ZSX_JsonGetInt(znObj, "rsiPeriod", cfg.rsiZone.rsiPeriod);
         cfg.rsiZone.buyLevel         = ZSX_JsonGetDouble(znObj, "buyLevel", cfg.rsiZone.buyLevel);
         cfg.rsiZone.fullBuyLevel     = ZSX_JsonGetDouble(znObj, "fullBuyLevel", cfg.rsiZone.fullBuyLevel);
         cfg.rsiZone.sellLevel        = ZSX_JsonGetDouble(znObj, "sellLevel", cfg.rsiZone.sellLevel);
         cfg.rsiZone.fullSellLevel    = ZSX_JsonGetDouble(znObj, "fullSellLevel", cfg.rsiZone.fullSellLevel);
         cfg.rsiZone.tpLevel          = ZSX_JsonGetDouble(znObj, "tpLevel", cfg.rsiZone.tpLevel);
         cfg.rsiZone.maxNormalLayers  = ZSX_JsonGetInt(znObj, "maxNormalLayers", cfg.rsiZone.maxNormalLayers);
         cfg.rsiZone.maxTotalLayers   = ZSX_JsonGetInt(znObj, "maxTotalLayers", cfg.rsiZone.maxTotalLayers);
         cfg.rsiZone.layerStepUSD     = ZSX_JsonGetDouble(znObj, "layerStepUSD", cfg.rsiZone.layerStepUSD);
         cfg.rsiZone.layerCooldownSec = ZSX_JsonGetInt(znObj, "layerCooldownSec", cfg.rsiZone.layerCooldownSec);
         cfg.rsiZone.minProfitMoney   = ZSX_JsonGetDouble(znObj, "minProfitMoney", cfg.rsiZone.minProfitMoney);
         cfg.rsiZone.cooldownSec      = ZSX_JsonGetInt(znObj, "cooldownSec", cfg.rsiZone.cooldownSec);
      }

      string mcObj = ZSX_JsonGetObject(paramsObj, "MOD_MACD_ZONE");
      if(mcObj != "")
      {
         cfg.macdZone.baseLot          = ZSX_JsonGetDouble(mcObj, "baseLot", cfg.macdZone.baseLot);
         cfg.macdZone.timeframeMinutes = ZSX_JsonGetInt(mcObj, "timeframeMinutes", cfg.macdZone.timeframeMinutes);
         cfg.macdZone.fastEMA          = ZSX_JsonGetInt(mcObj, "fastEMA", cfg.macdZone.fastEMA);
         cfg.macdZone.slowEMA          = ZSX_JsonGetInt(mcObj, "slowEMA", cfg.macdZone.slowEMA);
         cfg.macdZone.signalSMA        = ZSX_JsonGetInt(mcObj, "signalSMA", cfg.macdZone.signalSMA);
         cfg.macdZone.normBars         = ZSX_JsonGetInt(mcObj, "normBars", cfg.macdZone.normBars);
         cfg.macdZone.buyLevel         = ZSX_JsonGetDouble(mcObj, "buyLevel", cfg.macdZone.buyLevel);
         cfg.macdZone.deepBuyLevel     = ZSX_JsonGetDouble(mcObj, "deepBuyLevel", cfg.macdZone.deepBuyLevel);
         cfg.macdZone.sellLevel        = ZSX_JsonGetDouble(mcObj, "sellLevel", cfg.macdZone.sellLevel);
         cfg.macdZone.deepSellLevel    = ZSX_JsonGetDouble(mcObj, "deepSellLevel", cfg.macdZone.deepSellLevel);
         cfg.macdZone.tpLevel          = ZSX_JsonGetDouble(mcObj, "tpLevel", cfg.macdZone.tpLevel);
         cfg.macdZone.limitLayers      = ZSX_JsonGetInt(mcObj, "limitLayers", cfg.macdZone.limitLayers);
         cfg.macdZone.limitStepUSD     = ZSX_JsonGetDouble(mcObj, "limitStepUSD", cfg.macdZone.limitStepUSD);
         cfg.macdZone.maxTotalLayers   = ZSX_JsonGetInt(mcObj, "maxTotalLayers", cfg.macdZone.maxTotalLayers);
         cfg.macdZone.minProfitMoney   = ZSX_JsonGetDouble(mcObj, "minProfitMoney", cfg.macdZone.minProfitMoney);
         cfg.macdZone.cooldownSec      = ZSX_JsonGetInt(mcObj, "cooldownSec", cfg.macdZone.cooldownSec);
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
   int httpCode = WebRequest("POST", url, headers, MathMax(1000, timeoutMs), postData, result, resultHeaders);
   if(httpCode == -1)
   {
      int err = GetLastError();
      if(err == 4014)
         statusOut = "ERR 4014: Tambahkan URL ke Options->Expert Advisors!";
      else
         statusOut = "OFFLINE (WebRequest err " + IntegerToString(err) + ")";
      return false;
   }

   string respText = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
   if(httpCode != 200)
   {
      statusOut = "HTTP " + IntegerToString(httpCode) + " (cek API Key / server)";
      return false;
   }

   if(!ZSX_ApplyConfigJson(respText, cfg))
   {
      statusOut = "SYNC PARSE ERROR";
      return false;
   }

   statusOut = "SYNC OK";
   return true;
}

#endif
