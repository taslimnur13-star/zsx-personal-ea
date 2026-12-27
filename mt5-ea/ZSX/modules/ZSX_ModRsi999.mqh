//+------------------------------------------------------------------+
//|                                               ZSX_ModRsi999.mqh  |
//|    ZS-X RSI 99-9 ENGINE v6.50 (Hook + Progressive + Cooldown)    |
//|  - BUY  : RSI <= 5 tunggu pantul (+hook) -> reset >= 50 ->       |
//|           RSI <= 1 tunggu pantul (+hook) + step melebar + jeda   |
//|  - SELL : Cermin persis (95 -> 50 -> 99)                         |
//|  - EXIT : Saat SEMUA posisi profit & >= trailStartPips dari BEP, |
//|           TP & SL+ aktif mengikuti profit (jarak trailDistance)  |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_RSI_999_MQH__
#define __ZSX_MOD_RSI_999_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModRsi999
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cRsiPer;
   datetime        m_lastCloseTime;
   datetime        m_lastEntryTime;
   bool            m_buyArmed;
   bool            m_sellArmed;
   bool            m_buyDipSeen;
   double          m_minRsiBuy;
   bool            m_sellPeakSeen;
   double          m_maxRsiSell;
   bool            m_trailingActive;
   double          m_hudRsi;
   string          m_hudPhase;

   void ReleaseHandle()
   {
      if(m_rsiH != INVALID_HANDLE) { IndicatorRelease(m_rsiH); m_rsiH = INVALID_HANDLE; }
   }

   bool EnsureHandle(const ZSXRsi999Params &p)
   {
      ENUM_TIMEFRAMES tf     = MinutesToTimeframe(p.timeframeMinutes);
      int             rsiPer = MathMax(2, p.rsiPeriod);

      if(m_rsiH == INVALID_HANDLE || tf != m_cTF || rsiPer != m_cRsiPer)
      {
         ReleaseHandle();
         m_rsiH    = iRSI(m_symbol, tf, rsiPer, PRICE_CLOSE);
         m_cTF     = tf;
         m_cRsiPer = rsiPer;
      }
      return (m_rsiH != INVALID_HANDLE);
   }

   void ResetSignals()
   {
      m_buyDipSeen   = false;
      m_minRsiBuy    = 100.0;
      m_sellPeakSeen = false;
      m_maxRsiSell   = 0.0;
   }

   double CalcProgressiveStep(const int existingCount, const double baseStep, const double stepMult) const
   {
      double step = MathMax(0.05, baseStep);
      double mult = MathMax(1.0, MathMin(3.0, stepMult));
      int    exp  = MathMax(0, existingCount - 1);
      return step * MathPow(mult, exp);
   }

   void ScanSide(const ENUM_POSITION_TYPE side,
                 int &posCount,
                 double &totalLots,
                 double &avgPrice,
                 double &totalPL,
                 double &lowestOpen,
                 double &highestOpen)
   {
      posCount    = 0;
      totalLots   = 0.0;
      avgPrice    = 0.0;
      totalPL     = 0.0;
      lowestOpen  = 0.0;
      highestOpen = 0.0;
      double weightedSum = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double vol = PositionGetDouble(POSITION_VOLUME);
         double px  = PositionGetDouble(POSITION_PRICE_OPEN);
         double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(posCount == 0)
         {
            lowestOpen  = px;
            highestOpen = px;
         }
         else
         {
            if(px < lowestOpen)  lowestOpen  = px;
            if(px > highestOpen) highestOpen = px;
         }

         posCount++;
         totalLots   += vol;
         totalPL     += pl;
         weightedSum += px * vol;
      }

      if(totalLots > 0.0)
         avgPrice = weightedSum / totalLots;
   }

   void ClearSideStops(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         if(sl != 0.0 || tp != 0.0)
            trade.PositionModify(tk, 0.0, 0.0);
      }
      m_trailingActive = false;
   }

   void ApplyTrailingStops(CTrade &trade,
                           const ENUM_POSITION_TYPE side,
                           const double bid,
                           const double ask,
                           const double pt,
                           const double minDist,
                           const double candSL,
                           const double targetTP)
   {
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         double newSL  = currSL;
         double newTP  = currTP;

         if(side == POSITION_TYPE_BUY)
         {
            if(candSL > 0.0 && candSL <= bid - minDist && (currSL == 0.0 || candSL > currSL + 2.0 * pt))
               newSL = candSL;
            if(targetTP > 0.0 && targetTP >= bid + minDist && (currTP == 0.0 || targetTP > currTP + 2.0 * pt))
               newTP = targetTP;
         }
         else
         {
            if(candSL > 0.0 && candSL >= ask + minDist && (currSL == 0.0 || candSL < currSL - 2.0 * pt))
               newSL = candSL;
            if(targetTP > 0.0 && targetTP <= ask - minDist && (currTP == 0.0 || targetTP < currTP - 2.0 * pt))
               newTP = targetTP;
         }

         if(newSL != currSL || newTP != currTP)
            trade.PositionModify(tk, newSL, newTP);
      }
   }

   void ManageBasketTrailingTP(CTrade &trade,
                               const ZSXRsi999Params &p,
                               const ENUM_POSITION_TYPE side,
                               const int posCount,
                               const double avgPrice,
                               const double totalPL)
   {
      if(posCount == 0 || avgPrice <= 0.0)
         return;

      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double startDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.trailStartPips));
      double trailDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.trailDistancePips));
      if(trailDist < minDist) trailDist = minDist;

      double gainDist = (side == POSITION_TYPE_BUY) ? (bid - avgPrice) : (avgPrice - ask);

      if(!m_trailingActive && (totalPL <= 0.0 || gainDist < startDist))
         return;

      m_trailingActive = true;
      double candSL   = 0.0;
      double targetTP = 0.0;

      if(side == POSITION_TYPE_BUY)
      {
         double floorSL = avgPrice + MathMax(2.0 * pt, minDist * 0.2);
         candSL = bid - trailDist;
         if(candSL < floorSL) candSL = floorSL;
         if(candSL > bid - minDist) candSL = bid - minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         targetTP = bid + trailDist;
         if(targetTP < bid + minDist) targetTP = bid + minDist;
         targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         m_hudPhase = StringFormat("TRAIL PROFIT BUY (%dL | +%.2f)", posCount, totalPL);
      }
      else
      {
         double floorSL = avgPrice - MathMax(2.0 * pt, minDist * 0.2);
         candSL = ask + trailDist;
         if(candSL > floorSL) candSL = floorSL;
         if(candSL < ask + minDist) candSL = ask + minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         targetTP = ask - trailDist;
         if(targetTP > ask - minDist) targetTP = ask - minDist;
         targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         m_hudPhase = StringFormat("TRAIL PROFIT SELL (%dL | +%.2f)", posCount, totalPL);
      }

      ApplyTrailingStops(trade, side, bid, ask, pt, minDist, candSL, targetTP);
   }

   bool CheckBuyHook(const double rsiVal, const double triggerLevel, const double hookDelta)
   {
      if(hookDelta <= 0.0)
         return (rsiVal <= triggerLevel);

      if(rsiVal <= triggerLevel)
      {
         m_buyDipSeen = true;
         if(rsiVal < m_minRsiBuy) m_minRsiBuy = rsiVal;
         return false;
      }
      if(m_buyDipSeen)
      {
         if(rsiVal < m_minRsiBuy) m_minRsiBuy = rsiVal;
         if(rsiVal >= m_minRsiBuy + hookDelta)
            return true;
      }
      return false;
   }

   bool CheckSellHook(const double rsiVal, const double triggerLevel, const double hookDelta)
   {
      if(hookDelta <= 0.0)
         return (rsiVal >= triggerLevel);

      if(rsiVal >= triggerLevel)
      {
         m_sellPeakSeen = true;
         if(rsiVal > m_maxRsiSell) m_maxRsiSell = rsiVal;
         return false;
      }
      if(m_sellPeakSeen)
      {
         if(rsiVal > m_maxRsiSell) m_maxRsiSell = rsiVal;
         if(rsiVal <= m_maxRsiSell - hookDelta)
            return true;
      }
      return false;
   }

public:
   CModRsi999()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_cTF(PERIOD_M1), m_cRsiPer(0),
        m_lastCloseTime(0), m_lastEntryTime(0),
        m_buyArmed(false), m_sellArmed(false),
        m_buyDipSeen(false), m_minRsiBuy(100.0),
        m_sellPeakSeen(false), m_maxRsiSell(0.0),
        m_trailingActive(false), m_hudRsi(50.0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol         = sym;
      m_magic          = magic;
      m_lastCloseTime  = 0;
      m_lastEntryTime  = 0;
      m_buyArmed       = false;
      m_sellArmed      = false;
      m_trailingActive = false;
      ResetSignals();
      m_hudRsi         = 50.0;
      m_hudPhase       = "READY";
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   void ResetState()
   {
      m_lastCloseTime  = 0;
      m_lastEntryTime  = 0;
      m_buyArmed       = false;
      m_sellArmed      = false;
      m_trailingActive = false;
      ResetSignals();
      m_hudPhase       = "RESET";
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   string GetHudLine() const
   {
      int rsiShow = (m_cRsiPer > 0) ? m_cRsiPer : 3;
      return StringFormat("RSI 99-9 | RSI(%d): %.1f | %s", rsiShow, m_hudRsi, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXRsi999Params &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandle(p))
         return;

      double rsiBuf[1];
      if(CopyBuffer(m_rsiH, 0, 0, 1, rsiBuf) < 1)
         return;
      double rsiVal = rsiBuf[0];
      if(!MathIsValidNumber(rsiVal) || rsiVal < 0.0 || rsiVal > 100.0)
         return;
      m_hudRsi = rsiVal;

      int    buyCnt = 0, sellCnt = 0;
      double buyLots = 0.0, sellLots = 0.0, buyAvg = 0.0, sellAvg = 0.0, buyPL = 0.0, sellPL = 0.0;
      double buyLow = 0.0, buyHigh = 0.0, sellLow = 0.0, sellHigh = 0.0;
      ScanSide(POSITION_TYPE_BUY,  buyCnt,  buyLots,  buyAvg,  buyPL,  buyLow,  buyHigh);
      ScanSide(POSITION_TYPE_SELL, sellCnt, sellLots, sellAvg, sellPL, sellLow, sellHigh);

      datetime now = TimeCurrent();
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      if(buyCnt == 0 && sellCnt == 0)
      {
         m_buyArmed       = false;
         m_sellArmed      = false;
         m_trailingActive = false;
      }

      // 1. KAWAL TRAILING TP & SL+ (selalu aktif termasuk saat Mode Aman!)
      if(buyCnt > 0)
         ManageBasketTrailingTP(trade, p, POSITION_TYPE_BUY, buyCnt, buyAvg, buyPL);
      if(sellCnt > 0)
         ManageBasketTrailingTP(trade, p, POSITION_TYPE_SELL, sellCnt, sellAvg, sellPL);

      if(manageOnly)
      {
         if(buyCnt == 0 && sellCnt == 0)
            m_hudPhase = "MODE AMAN";
         return;
      }

      int    maxLay    = MathMax(1, MathMin(30, p.maxLayers));
      double lot       = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      double hookDelta = MathMax(0.0, p.rsiHookDelta);
      int    layCD     = MathMax(0, p.layerCooldownSec);

      // 2. SIKLUS RE-ENTRY BUY:
      //    Jalur 1 (RSI)  : Reset >= 50 -> Hook RSI <= BUY #2 -> Step Melebar + Jeda Waktu
      //    Jalur 2 (DEEP) : Harga turun >= deepStepUSD (melebar) + Jeda Waktu (tanpa tunggu RSI reset 50)
      if(buyCnt > 0)
      {
         if(rsiVal >= p.rsiResetLevel)
         {
            m_buyArmed   = true;
            m_buyDipSeen = false;
            m_minRsiBuy  = 100.0;
         }

         if(!m_trailingActive && buyCnt < maxLay && spreadOk)
         {
            bool timeOk = (now >= m_lastEntryTime + layCD);

            // Jalur 2: Deep Averaging pengaman saat harga jatuh terus
            if(p.deepStepUSD > 0.0 && timeOk)
            {
               double deepStep = CalcProgressiveStep(buyCnt, p.deepStepUSD, p.stepMultiplier);
               if(ask <= buyLow - deepStep)
               {
                  if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-BD%d", buyCnt + 1)))
                  {
                     m_buyArmed      = false;
                     m_lastEntryTime = now;
                     ResetSignals();
                     ClearSideStops(trade, POSITION_TYPE_BUY);
                     PrintFormat("[ZS-X RSI 99-9] DEEP BUY #%d/%d! Jarak %.2f USD (tanpa tunggu reset) | RSI=%.1f",
                                 buyCnt + 1, maxLay, deepStep, rsiVal);
                  }
                  return;
               }
            }

            // Jalur 1: Re-entry RSI normal setelah reset
            if(m_buyArmed)
            {
               double reqStep = CalcProgressiveStep(buyCnt, p.layerStepUSD, p.stepMultiplier);
               bool   distOk  = (ask <= buyLow - reqStep);

               if(distOk && timeOk && CheckBuyHook(rsiVal, p.rsiBuyReentryLevel, hookDelta))
               {
                  if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-B%d", buyCnt + 1)))
                  {
                     m_buyArmed      = false;
                     m_lastEntryTime = now;
                     ResetSignals();
                     ClearSideStops(trade, POSITION_TYPE_BUY);
                     PrintFormat("[ZS-X RSI 99-9] RE-ENTRY BUY #%d/%d! RSI=%.1f (min=%.1f+%.1f) | Step %.2f USD",
                                 buyCnt + 1, maxLay, rsiVal, m_minRsiBuy, hookDelta, reqStep);
                  }
                  return;
               }
               if(!m_trailingActive)
                  m_hudPhase = m_buyDipSeen
                               ? StringFormat("BUY %dL TUNGGU PANTUL (+%.1f)", buyCnt, hookDelta)
                               : StringFormat("BUY %dL ARMED (Step %.2f)", buyCnt, reqStep);
               return;
            }
         }

         if(!m_trailingActive)
            m_hudPhase = (p.deepStepUSD > 0.0 && buyCnt < maxLay)
                         ? StringFormat("BUY %dL -> RST>=%.0f / DEEP %.2f", buyCnt, p.rsiResetLevel, CalcProgressiveStep(buyCnt, p.deepStepUSD, p.stepMultiplier))
                         : StringFormat("BUY %dL -> RESET >=%.0f", buyCnt, p.rsiResetLevel);
         return;
      }

      // 3. SIKLUS RE-ENTRY SELL:
      //    Jalur 1 (RSI)  : Reset <= 50 -> Hook RSI >= SELL #2 -> Step Melebar + Jeda Waktu
      //    Jalur 2 (DEEP) : Harga naik >= deepStepUSD (melebar) + Jeda Waktu (tanpa tunggu RSI reset 50)
      if(sellCnt > 0)
      {
         if(rsiVal <= p.rsiResetLevel)
         {
            m_sellArmed    = true;
            m_sellPeakSeen = false;
            m_maxRsiSell   = 0.0;
         }

         if(!m_trailingActive && sellCnt < maxLay && spreadOk)
         {
            bool timeOk = (now >= m_lastEntryTime + layCD);

            // Jalur 2: Deep Averaging pengaman saat harga naik terus
            if(p.deepStepUSD > 0.0 && timeOk)
            {
               double deepStep = CalcProgressiveStep(sellCnt, p.deepStepUSD, p.stepMultiplier);
               if(bid >= sellHigh + deepStep)
               {
                  if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-SD%d", sellCnt + 1)))
                  {
                     m_sellArmed     = false;
                     m_lastEntryTime = now;
                     ResetSignals();
                     ClearSideStops(trade, POSITION_TYPE_SELL);
                     PrintFormat("[ZS-X RSI 99-9] DEEP SELL #%d/%d! Jarak %.2f USD (tanpa tunggu reset) | RSI=%.1f",
                                 sellCnt + 1, maxLay, deepStep, rsiVal);
                  }
                  return;
               }
            }

            // Jalur 1: Re-entry RSI normal setelah reset
            if(m_sellArmed)
            {
               double reqStep = CalcProgressiveStep(sellCnt, p.layerStepUSD, p.stepMultiplier);
               bool   distOk  = (bid >= sellHigh + reqStep);

               if(distOk && timeOk && CheckSellHook(rsiVal, p.rsiSellReentryLevel, hookDelta))
               {
                  if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-S%d", sellCnt + 1)))
                  {
                     m_sellArmed     = false;
                     m_lastEntryTime = now;
                     ResetSignals();
                     ClearSideStops(trade, POSITION_TYPE_SELL);
                     PrintFormat("[ZS-X RSI 99-9] RE-ENTRY SELL #%d/%d! RSI=%.1f (max=%.1f-%.1f) | Step %.2f USD",
                                 sellCnt + 1, maxLay, rsiVal, m_maxRsiSell, hookDelta, reqStep);
                  }
                  return;
               }
               if(!m_trailingActive)
                  m_hudPhase = m_sellPeakSeen
                               ? StringFormat("SELL %dL TUNGGU TURUN (-%.1f)", sellCnt, hookDelta)
                               : StringFormat("SELL %dL ARMED (Step %.2f)", sellCnt, reqStep);
               return;
            }
         }

         if(!m_trailingActive)
            m_hudPhase = (p.deepStepUSD > 0.0 && sellCnt < maxLay)
                         ? StringFormat("SELL %dL -> RST<=%.0f / DEEP %.2f", sellCnt, p.rsiResetLevel, CalcProgressiveStep(sellCnt, p.deepStepUSD, p.stepMultiplier))
                         : StringFormat("SELL %dL -> RESET <=%.0f", sellCnt, p.rsiResetLevel);
         return;
      }

      // 4. ENTRY PERTAMA (0 posisi terbuka — Konfirmasi Hook RSI berbalik!)
      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      if(now < m_lastCloseTime + MathMax(0, p.cooldownSec))
      {
         m_hudPhase = "COOLDOWN";
         return;
      }

      if(CheckBuyHook(rsiVal, p.rsiBuyLevel, hookDelta))
      {
         if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-B1"))
         {
            m_buyArmed       = false;
            m_sellArmed      = false;
            m_trailingActive = false;
            m_lastEntryTime  = now;
            ResetSignals();
            m_hudPhase       = "BUY #1 AKTIF";
            PrintFormat("[ZS-X RSI 99-9] ENTRY BUY #1 (HOOK)! RSI(%d)=%.1f | Lot %.2f",
                        p.rsiPeriod, rsiVal, lot);
         }
         return;
      }

      if(CheckSellHook(rsiVal, p.rsiSellLevel, hookDelta))
      {
         if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-S1"))
         {
            m_buyArmed       = false;
            m_sellArmed      = false;
            m_trailingActive = false;
            m_lastEntryTime  = now;
            ResetSignals();
            m_hudPhase       = "SELL #1 AKTIF";
            PrintFormat("[ZS-X RSI 99-9] ENTRY SELL #1 (HOOK)! RSI(%d)=%.1f | Lot %.2f",
                        p.rsiPeriod, rsiVal, lot);
         }
         return;
      }

      if(m_buyDipSeen)
         m_hudPhase = StringFormat("DIP %.1f -> TUNGGU PANTUL +%.1f", m_minRsiBuy, hookDelta);
      else if(m_sellPeakSeen)
         m_hudPhase = StringFormat("PEAK %.1f -> TUNGGU TURUN -%.1f", m_maxRsiSell, hookDelta);
      else
         m_hudPhase = StringFormat("TUNGGU RSI (<=%.0f BUY | >=%.0f SELL)", p.rsiBuyLevel, p.rsiSellLevel);
   }
};

#endif
