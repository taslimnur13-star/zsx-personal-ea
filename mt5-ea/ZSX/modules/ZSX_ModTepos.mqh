//+------------------------------------------------------------------+
//|                                               ZSX_ModTepos.mqh   |
//|  Modul 07: ZS-X TEPOS (Scalper Tipis Lot Flat / Sideways BB)     |
//|  - Tanpa Martingale (Lot Flat agar drawdown tetap tipis/tepos)   |
//|  - Entry pantulan Bollinger Bands (Lower BB -> BUY, Upper -> SELL)|
//|  - Hard TP tipis & Hard SL ketat di broker + Auto Breakeven      |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODTEPOS_MQH__
#define __ZSX_MODTEPOS_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModTepos
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_bbHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedPeriod;
   double          m_cachedDev;
   datetime        m_lastEvalBar;
   datetime        m_lastEntryTime;
   double          m_lastUpper;
   double          m_lastLower;

   void ReleaseHandle()
   {
      if(m_bbHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_bbHandle);
         m_bbHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXTeposParams &p)
   {
      ENUM_TIMEFRAMES tf  = MinutesToTimeframe(p.timeframeMinutes);
      int             per = MathMax(5, p.bbPeriod);
      double          dev = MathMax(0.5, MathMin(5.0, p.bbDeviation));

      if(m_bbHandle == INVALID_HANDLE || tf != m_cachedTF ||
         per != m_cachedPeriod || MathAbs(dev - m_cachedDev) > 1e-6)
      {
         ReleaseHandle();
         m_bbHandle     = iBands(m_symbol, tf, per, 0, dev, PRICE_CLOSE);
         m_cachedTF     = tf;
         m_cachedPeriod = per;
         m_cachedDev    = dev;
         m_lastEvalBar  = 0;
      }
      return (m_bbHandle != INVALID_HANDLE);
   }

   void ScanSide(const ENUM_POSITION_TYPE side, int &cnt, double &nearestDist, const double refPx)
   {
      cnt         = 0;
      nearestDist = 1e12;
      int total   = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         cnt++;
         double d = MathAbs(PositionGetDouble(POSITION_PRICE_OPEN) - refPx);
         if(d < nearestDist)
            nearestDist = d;
      }
   }

   // Geser SL ke Breakeven (+sedikit kunci profit) ketika profit >= trailTriggerPips
   void ManageBreakeven(CTrade &trade, const ZSXTeposParams &p)
   {
      if(p.trailTriggerPips <= 0.0) return;

      double trigDist = ZSX_PipsToPrice(m_symbol, p.trailTriggerPips);
      double lockOff  = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.trailTriggerPips * 0.2));
      double minDist  = ZSX_MinStopDistance(m_symbol);
      double pt       = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double bid      = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask      = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             currSL = PositionGetDouble(POSITION_SL);
         double             currTP = PositionGetDouble(POSITION_TP);

         if(ptype == POSITION_TYPE_BUY && (bid - openPx) >= trigDist)
         {
            double beSL = ZSX_NormalizePrice(m_symbol, openPx + lockOff);
            if(beSL <= bid - minDist && (currSL == 0.0 || beSL > currSL + 2.0 * pt))
               trade.PositionModify(ticket, beSL, currTP);
         }
         else if(ptype == POSITION_TYPE_SELL && (openPx - ask) >= trigDist)
         {
            double beSL = ZSX_NormalizePrice(m_symbol, openPx - lockOff);
            if(beSL >= ask + minDist && (currSL == 0.0 || beSL < currSL - 2.0 * pt))
               trade.PositionModify(ticket, beSL, currTP);
         }
      }
   }

public:
   CModTepos()
      : m_symbol(""), m_magic(0), m_bbHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M5), m_cachedPeriod(0), m_cachedDev(0.0),
        m_lastEvalBar(0), m_lastEntryTime(0),
        m_lastUpper(0.0), m_lastLower(0.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastEvalBar   = 0;
      m_lastEntryTime = 0;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   string GetHudLine() const
   {
      if(m_lastUpper <= 0.0) return "BB: Menunggu data...";
      return StringFormat("BB Low: %.2f | BB High: %.2f", m_lastLower, m_lastUpper);
   }

   void OnTick(CTrade &trade,
               const ZSXTeposParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      // 1. Selalu kawal Breakeven (termasuk saat Mode Aman)
      ManageBreakeven(trade, p);

      if(!EnsureHandle(p))
         return;

      // Buffer 1 = Upper Band, Buffer 2 = Lower Band pada iBands MQL5
      double upBuf[1], loBuf[1];
      if(CopyBuffer(m_bbHandle, 1, 1, 1, upBuf) < 1) return;
      if(CopyBuffer(m_bbHandle, 2, 1, 1, loBuf) < 1) return;

      m_lastUpper = upBuf[0];
      m_lastLower = loBuf[0];

      if(manageOnly || !spreadOk)
         return;

      datetime now = TimeCurrent();
      if(now < m_lastEntryTime + MathMax(0, p.cooldownSec))
         return;

      // Evaluasi sinyal pantulan Bollinger Bands pada close candle
      datetime barTime = iTime(m_symbol, m_cachedTF, 0);
      if(barTime == 0 || barTime == m_lastEvalBar)
         return;

      double open1  = iOpen(m_symbol,  m_cachedTF, 1);
      double high1  = iHigh(m_symbol,  m_cachedTF, 1);
      double low1   = iLow(m_symbol,   m_cachedTF, 1);
      double close1 = iClose(m_symbol, m_cachedTF, 1);
      if(close1 <= 0.0) return;

      m_lastEvalBar = barTime;

      // Sinyal Pantulan Sideways: menyentuh / menembus band lalu tertahan atau ekstrim
      bool buySig  = (close1 <= m_lastLower) || (low1 <= m_lastLower && close1 > open1);
      bool sellSig = (close1 >= m_lastUpper) || (high1 >= m_lastUpper && close1 < open1);
      if(!buySig && !sellSig)
         return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      if(bid <= 0.0 || ask <= 0.0) return;

      double lot      = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      double tpDist   = MathMax(minDist, ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.tpPips)));
      double slDist   = (p.slPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.slPips)) : 0.0;
      double stepDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.minStepPips));
      int    maxSide  = MathMax(1, MathMin(10, p.maxOpenPerSide));

      if(buySig)
      {
         int buyCnt = 0; double nearDist = 0.0;
         ScanSide(POSITION_TYPE_BUY, buyCnt, nearDist, ask);
         if(buyCnt < maxSide && (buyCnt == 0 || nearDist >= stepDist))
         {
            double tp = ZSX_NormalizePrice(m_symbol, ask + tpDist);
            double sl = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, ask - slDist) : 0.0;
            if(sl > 0.0 && sl > bid - minDist) sl = ZSX_NormalizePrice(m_symbol, bid - minDist);

            if(trade.Buy(lot, m_symbol, 0.0, sl, tp, "ZSX-TEPOS-B"))
            {
               m_lastEntryTime = now;
               PrintFormat("[ZS-X TEPOS] BUY Flat (%.2f lot) | TP=%.2f | SL=%.2f | BB Low=%.2f",
                           lot, tp, sl, m_lastLower);
            }
         }
      }
      else if(sellSig)
      {
         int sellCnt = 0; double nearDist = 0.0;
         ScanSide(POSITION_TYPE_SELL, sellCnt, nearDist, bid);
         if(sellCnt < maxSide && (sellCnt == 0 || nearDist >= stepDist))
         {
            double tp = ZSX_NormalizePrice(m_symbol, bid - tpDist);
            double sl = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, bid + slDist) : 0.0;
            if(sl > 0.0 && sl < ask + minDist) sl = ZSX_NormalizePrice(m_symbol, ask + minDist);

            if(trade.Sell(lot, m_symbol, 0.0, sl, tp, "ZSX-TEPOS-S"))
            {
               m_lastEntryTime = now;
               PrintFormat("[ZS-X TEPOS] SELL Flat (%.2f lot) | TP=%.2f | SL=%.2f | BB High=%.2f",
                           lot, tp, sl, m_lastUpper);
            }
         }
      }
   }
};

#endif
