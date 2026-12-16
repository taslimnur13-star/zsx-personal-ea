//+------------------------------------------------------------------+
//|                                          ZSX_ModFourPartBox.mqh  |
//|   Modul 5: 4-Part Session Box + Dominasi Body + 3-Layer Dynamic  |
//|   L1 TP 100%/0% -> L2 (-50) TP 50% -> L3 (-100) TP 30%/70%       |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODFOURPARTBOX_MQH__
#define __ZSX_MODFOURPARTBOX_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

#define ZSX_4P_PREFIX "ZSX_4P_"

struct ZSXBoxSnapshot
{
   bool     valid;
   datetime boxStartServer;
   datetime boxEndServer;
   double   high100;
   double   lvl75;
   double   lvl50;
   double   lvl25;
   double   low0;
   double   bullBody;
   double   bearBody;
   double   dominancePct;
   int      dominantDir;   // 1 = BULL (Hijau), -1 = BEAR (Merah), 0 = Netral
   int      zoneIndex;     // 1..4 (Bagian 1: 0-25%, ..., Bagian 4: 75-100%)
   double   emaValue;
   bool     emaBull;
};

class CModFourPartBox
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedEmaPeriod;
   datetime        m_lastOrderTime;
   datetime        m_lastCycleCloseTime;
   datetime        m_lastBoxCalcTime;
   datetime        m_lastBoxBarTime;
   int             m_prevOpenCount;
   ZSXBoxSnapshot  m_box;

   void ReleaseHandles()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandles(const ZSXFourPartParams &p)
   {
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      int emaP = MathMax(5, p.emaPeriod);
      if(m_emaHandle == INVALID_HANDLE || tf != m_cachedTF || emaP != m_cachedEmaPeriod)
      {
         ReleaseHandles();
         m_emaHandle       = iMA(m_symbol, tf, emaP, 0, MODE_EMA, PRICE_CLOSE);
         m_cachedTF        = tf;
         m_cachedEmaPeriod = emaP;
         m_lastBoxCalcTime = 0;
      }
      return (m_emaHandle != INVALID_HANDLE);
   }

   void DeleteChartObjects()
   {
      int total = ObjectsTotal(0, 0, -1);
      for(int i = total - 1; i >= 0; i--)
      {
         string name = ObjectName(0, i, 0, -1);
         if(StringFind(name, ZSX_4P_PREFIX) == 0)
            ObjectDelete(0, name);
      }
   }

   void DrawLevelLine(const string name, datetime t1, datetime t2, double price, color clr, ENUM_LINE_STYLE style, int width, const string labelText)
   {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_TREND, 0, t1, price, t2, price);
      else
      {
         ObjectMove(0, name, 0, t1, price);
         ObjectMove(0, name, 1, t2, price);
      }
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_STYLE, style);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
      ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_BACK, true);

      string lbl = name + "_LBL";
      if(ObjectFind(0, lbl) < 0)
         ObjectCreate(0, lbl, OBJ_TEXT, 0, t2, price);
      else
         ObjectMove(0, lbl, 0, t2, price);
      ObjectSetString(0, lbl, OBJPROP_TEXT, " " + labelText);
      ObjectSetInteger(0, lbl, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, lbl, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, lbl, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, lbl, OBJPROP_SELECTABLE, false);
   }

   void RenderBoxOnChart(const ZSXFourPartParams &p)
   {
      bool fastHeadlessTester = (MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE));
      if(!p.drawBoxOnChart || !m_box.valid || fastHeadlessTester)
      {
         if(!p.drawBoxOnChart && !fastHeadlessTester) DeleteChartObjects();
         return;
      }

      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      datetime t1 = m_box.boxStartServer;
      datetime t2 = MathMax(TimeCurrent(), m_box.boxEndServer);

      string rectName = ZSX_4P_PREFIX + "BOX";
      if(ObjectFind(0, rectName) < 0)
         ObjectCreate(0, rectName, OBJ_RECTANGLE, 0, t1, m_box.high100, t2, m_box.low0);
      else
      {
         ObjectMove(0, rectName, 0, t1, m_box.high100);
         ObjectMove(0, rectName, 1, t2, m_box.low0);
      }
      ObjectSetInteger(0, rectName, OBJPROP_COLOR, C'34,140,165');
      ObjectSetInteger(0, rectName, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, rectName, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, rectName, OBJPROP_FILL, false);
      ObjectSetInteger(0, rectName, OBJPROP_BACK, true);
      ObjectSetInteger(0, rectName, OBJPROP_SELECTABLE, false);

      DrawLevelLine(ZSX_4P_PREFIX + "L100", t1, t2, m_box.high100, clrDeepSkyBlue, STYLE_SOLID, 1,
                    "100% " + DoubleToString(m_box.high100, digits));
      DrawLevelLine(ZSX_4P_PREFIX + "L75",  t1, t2, m_box.lvl75,   clrGold,        STYLE_DOT,   1,
                    "75% "  + DoubleToString(m_box.lvl75, digits));
      DrawLevelLine(ZSX_4P_PREFIX + "L50",  t1, t2, m_box.lvl50,   clrGold,        STYLE_SOLID, 2,
                    "50% "  + DoubleToString(m_box.lvl50, digits));
      DrawLevelLine(ZSX_4P_PREFIX + "L25",  t1, t2, m_box.lvl25,   clrGold,        STYLE_DOT,   1,
                    "25% "  + DoubleToString(m_box.lvl25, digits));
      DrawLevelLine(ZSX_4P_PREFIX + "L0",   t1, t2, m_box.low0,    clrDeepSkyBlue, STYLE_SOLID, 1,
                    "0% "   + DoubleToString(m_box.low0, digits));
   }

   bool IsWithinLocalWindow(int utcOffsetHours, int startH, int startM, int endH, int endM)
   {
      datetime localNow = TimeGMT() + utcOffsetHours * 3600;
      MqlDateTime dt;
      TimeToStruct(localNow, dt);
      int nowMin   = dt.hour * 60 + dt.min;
      int startMin = startH * 60 + startM;
      int endMin   = endH * 60 + endM;
      if(startMin == endMin) return true;
      if(startMin < endMin)
         return (nowMin >= startMin && nowMin < endMin);
      return (nowMin >= startMin || nowMin < endMin);
   }

   // Hitung 4-Part Session Box & Dominasi Body pada timeframe terpilih
   bool ComputeSessionBox(const ZSXFourPartParams &p)
   {
      m_box.valid = false;

      datetime nowServer = TimeCurrent();
      datetime nowGMT    = TimeGMT();
      long     serverMinusGMT = (long)nowServer - (long)nowGMT;

      datetime localNow = nowGMT + p.utcOffsetHours * 3600;
      MqlDateTime dt;
      TimeToStruct(localNow, dt);

      int nowMin      = dt.hour * 60 + dt.min;
      int boxStartMin = p.boxStartHour * 60 + p.boxStartMinute;
      int boxEndMin   = p.boxEndHour * 60 + p.boxEndMinute;

      // Tentukan hari sesi box yang aktif
      MqlDateTime startDt = dt;
      startDt.hour = p.boxStartHour;
      startDt.min  = p.boxStartMinute;
      startDt.sec  = 0;

      datetime localBoxStart = StructToTime(startDt);
      if(nowMin < boxStartMin)
         localBoxStart -= 86400; // Sebelum jam buka box hari ini -> pakai box sesi sebelumnya

      int durationMin = (boxEndMin > boxStartMin) ? (boxEndMin - boxStartMin)
                                                  : ((1440 - boxStartMin) + boxEndMin);
      datetime localBoxEnd = localBoxStart + durationMin * 60;

      datetime serverBoxStart = (datetime)((long)(localBoxStart - p.utcOffsetHours * 3600) + serverMinusGMT);
      datetime serverBoxEnd   = (datetime)((long)(localBoxEnd   - p.utcOffsetHours * 3600) + serverMinusGMT);
      datetime queryEnd       = MathMin(nowServer, serverBoxEnd);

      MqlRates rates[];
      int copied = CopyRates(m_symbol, m_cachedTF, serverBoxStart, queryEnd, rates);
      if(copied < 1) return false;

      double hi = rates[0].high;
      double lo = rates[0].low;
      double bullSum = 0.0;
      double bearSum = 0.0;

      for(int i = 0; i < copied; i++)
      {
         if(rates[i].high > hi) hi = rates[i].high;
         if(rates[i].low  < lo) lo = rates[i].low;

         double body = rates[i].close - rates[i].open;
         if(body > 0.0)      bullSum += body;
         else if(body < 0.0) bearSum += MathAbs(body);
      }

      double range = hi - lo;
      if(range <= 0.0) return false;

      double totalBody = bullSum + bearSum;
      double bullPct   = (totalBody > 0.0) ? (bullSum / totalBody * 100.0) : 50.0;
      double bearPct   = 100.0 - bullPct;

      int    domDir = 0;
      double domPct = 50.0;
      if(bullPct >= bearPct) { domDir = 1;  domPct = bullPct; }
      else                   { domDir = -1; domPct = bearPct; }

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double pctInBox = (bid - lo) / range * 100.0;
      int zone = 1;
      if(pctInBox >= 75.0)      zone = 4;
      else if(pctInBox >= 50.0) zone = 3;
      else if(pctInBox >= 25.0) zone = 2;
      else                      zone = 1;

      double emaBuf[1];
      double emaVal = 0.0;
      if(CopyBuffer(m_emaHandle, 0, 1, 1, emaBuf) >= 1)
         emaVal = emaBuf[0];

      m_box.valid          = true;
      m_box.boxStartServer = serverBoxStart;
      m_box.boxEndServer   = serverBoxEnd;
      m_box.high100        = ZSX_NormalizePrice(m_symbol, hi);
      m_box.low0           = ZSX_NormalizePrice(m_symbol, lo);
      m_box.lvl75          = ZSX_NormalizePrice(m_symbol, lo + range * 0.75);
      m_box.lvl50          = ZSX_NormalizePrice(m_symbol, lo + range * 0.50);
      m_box.lvl25          = ZSX_NormalizePrice(m_symbol, lo + range * 0.25);
      m_box.bullBody       = bullSum;
      m_box.bearBody       = bearSum;
      m_box.dominancePct   = domPct;
      m_box.dominantDir    = domDir;
      m_box.zoneIndex      = zone;
      m_box.emaValue       = emaVal;
      m_box.emaBull        = (emaVal > 0.0 && bid >= emaVal);

      return true;
   }

   void InspectOpenCycle(int &buyCount,
                         int &sellCount,
                         double &totalLots,
                         double &weightedAvg,
                         double &totalPL)
   {
      buyCount    = 0;
      sellCount   = 0;
      totalLots   = 0.0;
      weightedAvg = 0.0;
      totalPL     = 0.0;
      double sumPxVol = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double vol = PositionGetDouble(POSITION_VOLUME);
         double px  = PositionGetDouble(POSITION_PRICE_OPEN);
         double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(ptype == POSITION_TYPE_BUY)       buyCount++;
         else if(ptype == POSITION_TYPE_SELL) sellCount++;

         totalLots += vol;
         sumPxVol  += px * vol;
         totalPL   += pl;
      }

      if(totalLots > 0.0)
         weightedAvg = sumPxVol / totalLots;
   }

   double ComputeTargetTpPrice(ENUM_POSITION_TYPE side, int layerCount, double weightedAvg, const ZSXFourPartParams &p)
   {
      double range = m_box.high100 - m_box.low0;
      double tpPrice = 0.0;

      if(layerCount <= 1)
      {
         // Layer 1: BUY -> 100%, SELL -> 0%
         tpPrice = (side == POSITION_TYPE_BUY) ? m_box.high100 : m_box.low0;
      }
      else if(layerCount == 2)
      {
         // Layer 2: geser TP ke 50% (atau sesuai setting layer2TpPct)
         double pct = MathMax(10.0, MathMin(90.0, p.layer2TpPct)) / 100.0;
         tpPrice = m_box.low0 + range * pct;
      }
      else
      {
         // Layer 3+: SELL -> 70% (layer3SellTpPct), BUY -> 30% (simetris 100% - 70%)
         double sellPct = MathMax(50.0, MathMin(95.0, p.layer3SellTpPct));
         double pct = (side == POSITION_TYPE_SELL) ? (sellPct / 100.0) : ((100.0 - sellPct) / 100.0);
         tpPrice = m_box.low0 + range * pct;
      }

      // Opsional pengaman Ensure Profit TP (cegah TP di sisi rugi dari harga rata-rata basket)
      if(p.ensureProfitTp && weightedAvg > 0.0)
      {
         double minProf = MathMax(0.30, p.minTpRoomUSD * 0.5);
         if(side == POSITION_TYPE_BUY && tpPrice < weightedAvg + minProf)
            tpPrice = weightedAvg + minProf;
         else if(side == POSITION_TYPE_SELL && tpPrice > weightedAvg - minProf)
            tpPrice = weightedAvg - minProf;
      }

      return ZSX_NormalizePrice(m_symbol, tpPrice);
   }

   void SyncAllSideTP(CTrade &trade, ENUM_POSITION_TYPE side, double targetTP, double totalPL)
   {
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      // Jika harga sudah melewati garis TP dan dalam kondisi profit -> tutup langsung
      if(side == POSITION_TYPE_BUY && bid >= targetTP && totalPL >= 0.0)
      {
         ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_BUY);
         return;
      }
      if(side == POSITION_TYPE_SELL && ask <= targetTP && totalPL >= 0.0)
      {
         ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_SELL);
         return;
      }

      // Cek validitas jarak minimum broker sebelum modifikasi TP
      if(side == POSITION_TYPE_BUY && targetTP < ask + minDist) return;
      if(side == POSITION_TYPE_SELL && targetTP > bid - minDist) return;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currTP = PositionGetDouble(POSITION_TP);
         double currSL = PositionGetDouble(POSITION_SL);
         if(MathAbs(currTP - targetTP) > 3.0 * pt)
            trade.PositionModify(ticket, currSL, targetTP);
      }
   }

   double ComputeLayerLot(const ZSXFourPartParams &p, int existingLayers)
   {
      double mult = MathMax(1.0, p.lotMultiplier);
      double raw  = p.baseLot * MathPow(mult, existingLayers);
      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;
      return ZSX_NormalizeLots(m_symbol, raw);
   }

public:
   CModFourPartBox()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M15), m_cachedEmaPeriod(0),
        m_lastOrderTime(0), m_lastCycleCloseTime(0),
        m_lastBoxCalcTime(0), m_lastBoxBarTime(0), m_prevOpenCount(0)
   {
      m_box.valid = false;
   }

   void Init(const string sym, const long magic)
   {
      m_symbol             = sym;
      m_magic              = magic;
      m_lastOrderTime      = 0;
      m_lastCycleCloseTime = 0;
      m_lastBoxCalcTime    = 0;
      m_lastBoxBarTime     = 0;
      m_prevOpenCount      = 0;
      m_box.valid          = false;
   }

   void Deinit()
   {
      ReleaseHandles();
      DeleteChartObjects();
   }

   void ClearVisuals()
   {
      DeleteChartObjects();
   }

   string BuildSummaryText() const
   {
      if(!m_box.valid) return "Menunggu data 4-Part Box...";
      string dirLabel = (m_box.dominantDir > 0) ? "H" : "M";
      return StringFormat("Box %.2f/%.2f | Dom %s:%.0f%% (H:%.1f vs M:%.1f) | Bag.%d",
                          m_box.high100, m_box.low0, dirLabel, m_box.dominancePct,
                          m_box.bullBody, m_box.bearBody, m_box.zoneIndex);
   }

   void OnTick(CTrade &trade,
               const ZSXFourPartParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandles(p)) return;

      datetime now = TimeCurrent();
      datetime curBar = iTime(m_symbol, m_cachedTF, 0);
      double   curBid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      bool     needRecalc = (!m_box.valid ||
                             curBar != m_lastBoxBarTime ||
                             (now - m_lastBoxCalcTime) >= 15 ||
                             curBid > m_box.high100 ||
                             curBid < m_box.low0);
      if(needRecalc)
      {
         if(!ComputeSessionBox(p)) return;
         m_lastBoxCalcTime = now;
         m_lastBoxBarTime  = curBar;
         RenderBoxOnChart(p);
      }

      if(!m_box.valid) return;

      int    buyCount = 0, sellCount = 0;
      double totalLots = 0.0, weightedAvg = 0.0, totalPL = 0.0;
      InspectOpenCycle(buyCount, sellCount, totalLots, weightedAvg, totalPL);

      int totalOpen = buyCount + sellCount;

      // Catat waktu penutupan siklus untuk jeda cooldown sebelum buka siklus baru
      if(m_prevOpenCount > 0 && totalOpen == 0)
         m_lastCycleCloseTime = now;
      m_prevOpenCount = totalOpen;

      // 1. Jika ada posisi terbuka: selalu kelola TP dinamis (L1: 100%/0%, L2: 50%, L3: 30%/70%)
      if(totalOpen > 0)
      {
         ENUM_POSITION_TYPE side = (buyCount >= sellCount) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
         int layerCount = (side == POSITION_TYPE_BUY) ? buyCount : sellCount;

         double targetTP = ComputeTargetTpPrice(side, layerCount, weightedAvg, p);
         SyncAllSideTP(trade, side, targetTP, totalPL);

         // Cek apakah perlu buka Layer 2 (-50 USC) atau Layer 3 (-100 USC)
         bool allowAvg = (!manageOnly || p.allowRecoveryInSafe);
         int  maxLyr   = MathMax(1, MathMin(5, p.maxLayers));

         if(allowAvg && spreadOk && layerCount < maxLyr && (now - m_lastOrderTime) >= 10)
         {
            bool triggerNext = false;
            if(layerCount == 1 && totalPL <= -MathAbs(p.layer2LossUSC))
               triggerNext = true;
            else if(layerCount == 2 && totalPL <= -MathAbs(p.layer3LossUSC))
               triggerNext = true;
            else if(layerCount >= 3 && totalPL <= -(MathAbs(p.layer3LossUSC) + (layerCount - 2) * MathAbs(p.layer2LossUSC)))
               triggerNext = true;

            if(triggerNext)
            {
               double lot = ComputeLayerLot(p, layerCount);
               double nextTP = ComputeTargetTpPrice(side, layerCount + 1, weightedAvg, p);
               double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
               double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
               double minDist = ZSX_MinStopDistance(m_symbol);

               if(side == POSITION_TYPE_BUY)
               {
                  double ordTP = (nextTP >= ask + minDist) ? nextTP : 0.0;
                  if(trade.Buy(lot, m_symbol, 0.0, 0.0, ordTP, "ZSX-4P-B" + IntegerToString(layerCount + 1)))
                  {
                     m_lastOrderTime = now;
                     PrintFormat("[ZS-X 4-Part] Layer %d BUY %.2f lot (Floating=%.2f) -> Geser TP ke %.2f",
                                 layerCount + 1, lot, totalPL, nextTP);
                  }
               }
               else
               {
                  double ordTP = (nextTP <= bid - minDist) ? nextTP : 0.0;
                  if(trade.Sell(lot, m_symbol, 0.0, 0.0, ordTP, "ZSX-4P-S" + IntegerToString(layerCount + 1)))
                  {
                     m_lastOrderTime = now;
                     PrintFormat("[ZS-X 4-Part] Layer %d SELL %.2f lot (Floating=%.2f) -> Geser TP ke %.2f",
                                 layerCount + 1, lot, totalPL, nextTP);
                  }
               }
            }
         }
         return;
      }

      // 2. Tidak ada posisi terbuka -> cek syarat buka Siklus Baru (Layer 1)
      if(manageOnly || !spreadOk)
         return;

      // Wajib berada di jam entry (default 10:00 - 17:00 UTC+8)
      if(!IsWithinLocalWindow(p.utcOffsetHours, p.entryStartHour, p.entryStartMinute, p.entryEndHour, p.entryEndMinute))
         return;

      // Jeda cooldown setelah siklus sebelumnya close
      if(m_lastCycleCloseTime > 0 && (now - m_lastCycleCloseTime) < MathMax(5, p.cycleCooldownSec))
         return;

      // Cek kekuatan Dominasi Box
      if(m_box.dominancePct < p.minDominancePct)
         return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double minRoom = MathMax(minDist, p.minTpRoomUSD);
      double lot     = ComputeLayerLot(p, 0);

      // Dominasi Hijau (BULL) -> BUY, TP 100% (Box High)
      if(m_box.dominantDir > 0)
      {
         if(p.useEmaFilter && !m_box.emaBull) return;
         if(m_box.high100 < ask + minRoom) return; // Sudah terlalu dekat 100%

         if(trade.Buy(lot, m_symbol, 0.0, 0.0, m_box.high100, "ZSX-4P-B1"))
         {
            m_lastOrderTime = now;
            PrintFormat("[ZS-X 4-Part] Layer 1 BUY %.2f lot | Dom H:%.1f%% | TP 100%% = %.2f",
                        lot, m_box.dominancePct, m_box.high100);
         }
      }
      // Dominasi Merah (BEAR) -> SELL, TP 0% (Box Low)
      else if(m_box.dominantDir < 0)
      {
         if(p.useEmaFilter && m_box.emaBull) return;
         if(m_box.low0 > bid - minRoom) return; // Sudah terlalu dekat 0%

         if(trade.Sell(lot, m_symbol, 0.0, 0.0, m_box.low0, "ZSX-4P-S1"))
         {
            m_lastOrderTime = now;
            PrintFormat("[ZS-X 4-Part] Layer 1 SELL %.2f lot | Dom M:%.1f%% | TP 0%% = %.2f",
                        lot, m_box.dominancePct, m_box.low0);
         }
      }
   }
};

#endif
