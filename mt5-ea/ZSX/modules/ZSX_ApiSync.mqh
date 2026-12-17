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

   // Module params (9 Modul: 01 Grid Stop .. 09 Bingung)
   string paramsObj = ZSX_JsonGetObject(cfgObj, "params");
   if(paramsObj != "")
   {
      string gridObj = ZSX_JsonGetObject(paramsObj, "MOD_GRID_SCALPER");
      if(gridObj != "")
      {
         cfg.grid.baseLot         = ZSX_JsonGetDouble(gridObj, "baseLot", cfg.grid.baseLot);
         cfg.grid.lotStep         = ZSX_JsonGetDouble(gridObj, "lotStep", cfg.grid.lotStep);
         cfg.grid.layersPerSide   = ZSX_JsonGetInt(gridObj, "layersPerSide", cfg.grid.layersPerSide);
         cfg.grid.stepPips        = ZSX_JsonGetDouble(gridObj, "stepPips", cfg.grid.stepPips);
         cfg.grid.tpAfterLastPips = ZSX_JsonGetDouble(gridObj, "tpAfterLastPips", cfg.grid.tpAfterLastPips);
         cfg.grid.slPips          = ZSX_JsonGetDouble(gridObj, "slPips", cfg.grid.slPips);
         cfg.grid.cooldownSec     = ZSX_JsonGetInt(gridObj, "cooldownSec", cfg.grid.cooldownSec);
      }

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

      string sgObj = ZSX_JsonGetObject(paramsObj, "MOD_SMART_GRID");
      if(sgObj != "")
      {
         cfg.smartGrid.baseLot             = ZSX_JsonGetDouble(sgObj, "baseLot", cfg.smartGrid.baseLot);
         cfg.smartGrid.lotMultiplier       = ZSX_JsonGetDouble(sgObj, "lotMultiplier", cfg.smartGrid.lotMultiplier);
         cfg.smartGrid.gridStepPips        = ZSX_JsonGetDouble(sgObj, "gridStepPips", cfg.smartGrid.gridStepPips);
         cfg.smartGrid.maxLayersPerSide    = ZSX_JsonGetInt(sgObj, "maxLayersPerSide", cfg.smartGrid.maxLayersPerSide);
         cfg.smartGrid.maxLot              = ZSX_JsonGetDouble(sgObj, "maxLot", cfg.smartGrid.maxLot);
         cfg.smartGrid.basketTargetUSC     = ZSX_JsonGetDouble(sgObj, "basketTargetUSC", cfg.smartGrid.basketTargetUSC);
         cfg.smartGrid.basketCutLossUSC    = ZSX_JsonGetDouble(sgObj, "basketCutLossUSC", cfg.smartGrid.basketCutLossUSC);
         cfg.smartGrid.autoCompoundEnabled = ZSX_JsonGetBool(sgObj, "autoCompoundEnabled", cfg.smartGrid.autoCompoundEnabled);
         cfg.smartGrid.balancePerStepUSC   = ZSX_JsonGetDouble(sgObj, "balancePerStepUSC", cfg.smartGrid.balancePerStepUSC);
         cfg.smartGrid.maxStartLot         = ZSX_JsonGetDouble(sgObj, "maxStartLot", cfg.smartGrid.maxStartLot);
         cfg.smartGrid.maxSpreadPoints     = ZSX_JsonGetDouble(sgObj, "maxSpreadPoints", cfg.smartGrid.maxSpreadPoints);
         cfg.smartGrid.dualSideEnabled     = ZSX_JsonGetBool(sgObj, "dualSideEnabled", cfg.smartGrid.dualSideEnabled);
         cfg.smartGrid.cooldownSec         = ZSX_JsonGetInt(sgObj, "cooldownSec", cfg.smartGrid.cooldownSec);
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

      string vwObj = ZSX_JsonGetObject(paramsObj, "MOD_VWAP_SCALP");
      if(vwObj != "")
      {
         cfg.vwapScalp.useRiskPercent   = ZSX_JsonGetBool(vwObj, "useRiskPercent", cfg.vwapScalp.useRiskPercent);
         cfg.vwapScalp.riskPct          = ZSX_JsonGetDouble(vwObj, "riskPct", cfg.vwapScalp.riskPct);
         cfg.vwapScalp.baseLot          = ZSX_JsonGetDouble(vwObj, "baseLot", cfg.vwapScalp.baseLot);
         cfg.vwapScalp.maxLot           = ZSX_JsonGetDouble(vwObj, "maxLot", cfg.vwapScalp.maxLot);
         cfg.vwapScalp.execTimeframeMin = ZSX_JsonGetInt(vwObj, "execTimeframeMin", cfg.vwapScalp.execTimeframeMin);
         cfg.vwapScalp.htfMinutes       = ZSX_JsonGetInt(vwObj, "htfMinutes", cfg.vwapScalp.htfMinutes);
         cfg.vwapScalp.htfEmaFast       = ZSX_JsonGetInt(vwObj, "htfEmaFast", cfg.vwapScalp.htfEmaFast);
         cfg.vwapScalp.htfEmaSlow       = ZSX_JsonGetInt(vwObj, "htfEmaSlow", cfg.vwapScalp.htfEmaSlow);
         cfg.vwapScalp.useHtfBias       = ZSX_JsonGetBool(vwObj, "useHtfBias", cfg.vwapScalp.useHtfBias);
         cfg.vwapScalp.useVwapZone      = ZSX_JsonGetBool(vwObj, "useVwapZone", cfg.vwapScalp.useVwapZone);
         cfg.vwapScalp.vwapStartHourGMT = ZSX_JsonGetInt(vwObj, "vwapStartHourGMT", cfg.vwapScalp.vwapStartHourGMT);
         cfg.vwapScalp.vwapEndHourGMT   = ZSX_JsonGetInt(vwObj, "vwapEndHourGMT", cfg.vwapScalp.vwapEndHourGMT);
         cfg.vwapScalp.rsiLength        = ZSX_JsonGetInt(vwObj, "rsiLength", cfg.vwapScalp.rsiLength);
         cfg.vwapScalp.rsiBuyLevel      = ZSX_JsonGetDouble(vwObj, "rsiBuyLevel", cfg.vwapScalp.rsiBuyLevel);
         cfg.vwapScalp.rsiSellLevel     = ZSX_JsonGetDouble(vwObj, "rsiSellLevel", cfg.vwapScalp.rsiSellLevel);
         cfg.vwapScalp.emaFast          = ZSX_JsonGetInt(vwObj, "emaFast", cfg.vwapScalp.emaFast);
         cfg.vwapScalp.emaSlow          = ZSX_JsonGetInt(vwObj, "emaSlow", cfg.vwapScalp.emaSlow);
         cfg.vwapScalp.useEmaFilter     = ZSX_JsonGetBool(vwObj, "useEmaFilter", cfg.vwapScalp.useEmaFilter);
         cfg.vwapScalp.useFvgFilter     = ZSX_JsonGetBool(vwObj, "useFvgFilter", cfg.vwapScalp.useFvgFilter);
         cfg.vwapScalp.atrLength        = ZSX_JsonGetInt(vwObj, "atrLength", cfg.vwapScalp.atrLength);
         cfg.vwapScalp.slAtrMult        = ZSX_JsonGetDouble(vwObj, "slAtrMult", cfg.vwapScalp.slAtrMult);
         cfg.vwapScalp.tp1R             = ZSX_JsonGetDouble(vwObj, "tp1R", cfg.vwapScalp.tp1R);
         cfg.vwapScalp.tp2R             = ZSX_JsonGetDouble(vwObj, "tp2R", cfg.vwapScalp.tp2R);
         cfg.vwapScalp.useTrailing      = ZSX_JsonGetBool(vwObj, "useTrailing", cfg.vwapScalp.useTrailing);
         cfg.vwapScalp.useSessionFilter = ZSX_JsonGetBool(vwObj, "useSessionFilter", cfg.vwapScalp.useSessionFilter);
         cfg.vwapScalp.sessStartHourGMT = ZSX_JsonGetInt(vwObj, "sessStartHourGMT", cfg.vwapScalp.sessStartHourGMT);
         cfg.vwapScalp.sessEndHourGMT   = ZSX_JsonGetInt(vwObj, "sessEndHourGMT", cfg.vwapScalp.sessEndHourGMT);
      }

      string rmObj = ZSX_JsonGetObject(paramsObj, "MOD_RSI_MARTI");
      if(rmObj != "")
      {
         cfg.rsiMarti.baseLot          = ZSX_JsonGetDouble(rmObj, "baseLot", cfg.rsiMarti.baseLot);
         cfg.rsiMarti.lotMultiplier    = ZSX_JsonGetDouble(rmObj, "lotMultiplier", cfg.rsiMarti.lotMultiplier);
         cfg.rsiMarti.maxLot           = ZSX_JsonGetDouble(rmObj, "maxLot", cfg.rsiMarti.maxLot);
         cfg.rsiMarti.timeframeMinutes = ZSX_JsonGetInt(rmObj, "timeframeMinutes", cfg.rsiMarti.timeframeMinutes);
         cfg.rsiMarti.rsiPeriod        = ZSX_JsonGetInt(rmObj, "rsiPeriod", cfg.rsiMarti.rsiPeriod);
         cfg.rsiMarti.rsiOversold      = ZSX_JsonGetDouble(rmObj, "rsiOversold", cfg.rsiMarti.rsiOversold);
         cfg.rsiMarti.rsiOverbought    = ZSX_JsonGetDouble(rmObj, "rsiOverbought", cfg.rsiMarti.rsiOverbought);
         cfg.rsiMarti.stepPips         = ZSX_JsonGetDouble(rmObj, "stepPips", cfg.rsiMarti.stepPips);
         cfg.rsiMarti.maxLayersPerSide = ZSX_JsonGetInt(rmObj, "maxLayersPerSide", cfg.rsiMarti.maxLayersPerSide);
         cfg.rsiMarti.basketTpMoney    = ZSX_JsonGetDouble(rmObj, "basketTpMoney", cfg.rsiMarti.basketTpMoney);
         cfg.rsiMarti.sideCutLossMoney = ZSX_JsonGetDouble(rmObj, "sideCutLossMoney", cfg.rsiMarti.sideCutLossMoney);
         cfg.rsiMarti.cooldownSec      = ZSX_JsonGetInt(rmObj, "cooldownSec", cfg.rsiMarti.cooldownSec);
      }

      string tpObj = ZSX_JsonGetObject(paramsObj, "MOD_TEPOS");
      if(tpObj != "")
      {
         cfg.tepos.baseLot          = ZSX_JsonGetDouble(tpObj, "baseLot", cfg.tepos.baseLot);
         cfg.tepos.timeframeMinutes = ZSX_JsonGetInt(tpObj, "timeframeMinutes", cfg.tepos.timeframeMinutes);
         cfg.tepos.bbPeriod         = ZSX_JsonGetInt(tpObj, "bbPeriod", cfg.tepos.bbPeriod);
         cfg.tepos.bbDeviation      = ZSX_JsonGetDouble(tpObj, "bbDeviation", cfg.tepos.bbDeviation);
         cfg.tepos.tpPips           = ZSX_JsonGetDouble(tpObj, "tpPips", cfg.tepos.tpPips);
         cfg.tepos.slPips           = ZSX_JsonGetDouble(tpObj, "slPips", cfg.tepos.slPips);
         cfg.tepos.trailTriggerPips = ZSX_JsonGetDouble(tpObj, "trailTriggerPips", cfg.tepos.trailTriggerPips);
         cfg.tepos.maxOpenPerSide   = ZSX_JsonGetInt(tpObj, "maxOpenPerSide", cfg.tepos.maxOpenPerSide);
         cfg.tepos.minStepPips      = ZSX_JsonGetDouble(tpObj, "minStepPips", cfg.tepos.minStepPips);
         cfg.tepos.cooldownSec      = ZSX_JsonGetInt(tpObj, "cooldownSec", cfg.tepos.cooldownSec);
      }

      string glnObj = ZSX_JsonGetObject(paramsObj, "MOD_GILINGAN");
      if(glnObj != "")
      {
         cfg.gilingan.baseLot          = ZSX_JsonGetDouble(glnObj, "baseLot", cfg.gilingan.baseLot);
         cfg.gilingan.lotMultiplier    = ZSX_JsonGetDouble(glnObj, "lotMultiplier", cfg.gilingan.lotMultiplier);
         cfg.gilingan.maxLot           = ZSX_JsonGetDouble(glnObj, "maxLot", cfg.gilingan.maxLot);
         cfg.gilingan.stepPips         = ZSX_JsonGetDouble(glnObj, "stepPips", cfg.gilingan.stepPips);
         cfg.gilingan.tpPips           = ZSX_JsonGetDouble(glnObj, "tpPips", cfg.gilingan.tpPips);
         cfg.gilingan.maxLayersPerSide = ZSX_JsonGetInt(glnObj, "maxLayersPerSide", cfg.gilingan.maxLayersPerSide);
         cfg.gilingan.basketTpMoney    = ZSX_JsonGetDouble(glnObj, "basketTpMoney", cfg.gilingan.basketTpMoney);
         cfg.gilingan.sideCutLossMoney = ZSX_JsonGetDouble(glnObj, "sideCutLossMoney", cfg.gilingan.sideCutLossMoney);
         cfg.gilingan.dualSide         = ZSX_JsonGetBool(glnObj, "dualSide", cfg.gilingan.dualSide);
         cfg.gilingan.cooldownSec      = ZSX_JsonGetInt(glnObj, "cooldownSec", cfg.gilingan.cooldownSec);
      }

      string bngObj = ZSX_JsonGetObject(paramsObj, "MOD_BINGUNG");
      if(bngObj != "")
      {
         cfg.bingung.baseLot           = ZSX_JsonGetDouble(bngObj, "baseLot", cfg.bingung.baseLot);
         cfg.bingung.recoveryMult      = ZSX_JsonGetDouble(bngObj, "recoveryMult", cfg.bingung.recoveryMult);
         cfg.bingung.maxLot            = ZSX_JsonGetDouble(bngObj, "maxLot", cfg.bingung.maxLot);
         cfg.bingung.zonePips          = ZSX_JsonGetDouble(bngObj, "zonePips", cfg.bingung.zonePips);
         cfg.bingung.tpPips            = ZSX_JsonGetDouble(bngObj, "tpPips", cfg.bingung.tpPips);
         cfg.bingung.targetMoney       = ZSX_JsonGetDouble(bngObj, "targetMoney", cfg.bingung.targetMoney);
         cfg.bingung.maxRecoverySteps  = ZSX_JsonGetInt(bngObj, "maxRecoverySteps", cfg.bingung.maxRecoverySteps);
         cfg.bingung.maxCycleLossMoney = ZSX_JsonGetDouble(bngObj, "maxCycleLossMoney", cfg.bingung.maxCycleLossMoney);
         cfg.bingung.emaPeriod         = ZSX_JsonGetInt(bngObj, "emaPeriod", cfg.bingung.emaPeriod);
         cfg.bingung.cooldownSec       = ZSX_JsonGetInt(bngObj, "cooldownSec", cfg.bingung.cooldownSec);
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
