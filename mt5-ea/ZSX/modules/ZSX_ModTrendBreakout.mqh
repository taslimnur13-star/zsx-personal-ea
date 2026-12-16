//+------------------------------------------------------------------+
//|                                       ZSX_ModTrendBreakout.mqh   |
//|   Modul 3: Donchian Breakout + EMA + ATR SL/TP + BE + Trailing   |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODTRENDBREAKOUT_MQH__
#define __ZSX_MODTRENDBREAKOUT_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModTrendBreakout
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   int             m_atrHandle;

   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedEmaPeriod;
   int             m_cachedAtrPeriod;
   datetime        m_lastSignalBar;

   void ReleaseHandles()
   {
      if(m_emaHandle != INVALID_HANDLE) { IndicatorRelease(m_emaHandle); m_emaHandle = INVALID_HANDLE; }
      if(m_atrHandle != INVALID_HANDLE) { IndicatorRelease(m_atrHandle); m_atrHandle = INVALID_HANDLE; }
   }

   bool EnsureHandles(const ZSXTrendParams &p)
   {
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      int emaP = MathMax(5, p.emaPeriod);
      int atrP = MathMax(2, p.atrPeriod);

      bool needRecreate = (m_emaHandle == INVALID_HANDLE ||
                           m_atrHandle == INVALID_HANDLE ||
                           tf   != m_cachedTF ||
                           emaP != m_cachedEmaPeriod ||
                           atrP != m_cachedAtrPeriod);

      if(needRecreate)
      {
         ReleaseHandles();
         m_emaHandle = iMA(m_symbol, tf, emaP, 0, MODE_EMA, PRICE_CLOSE);
         m_atrHandle = iATR(m_symbol, tf, atrP);

         m_cachedTF        = tf;
         m_cachedEmaPeriod = emaP;
         m_cachedAtrPeriod = atrP;
      }

      return (m_emaHandle != INVALID_HANDLE && m_atrHandle != INVALID_HANDLE);
   }

   // Kelola Auto-Breakeven dan Trailing Stop pada posisi yang sudah berjalan
   void ManageBreakevenAndTrailing(CTrade &trade, const ZSXTrendParams &p)
   {
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         double newSL  = currSL;

         if(ptype == POSITION_TYPE_BUY)
         {
            double gain = bid - openPx;

            // 1. Auto-Breakeven
            if(p.breakevenTriggerUSD > 0.0 && gain >= p.breakevenTriggerUSD)
            {
               double beSL = ZSX_NormalizePrice(m_symbol, openPx + MathMax(0.0, p.breakevenLockUSD));
               if((currSL == 0.0 || beSL > currSL + 2.0 * pt) && beSL <= bid - minDist)
                  newSL = beSL;
            }

            // 2. Trailing Stop
            if(p.trailingStartUSD > 0.0 && p.trailingDistUSD > 0.0 && gain >= p.trailingStartUSD)
            {
               double trailSL = ZSX_NormalizePrice(m_symbol, bid - p.trailingDistUSD);
               if((newSL == 0.0 || trailSL > newSL + 2.0 * pt) && trailSL <= bid - minDist)
                  newSL = trailSL;
            }

            if(newSL > 0.0 && MathAbs(newSL - currSL) > 2.0 * pt)
               trade.PositionModify(ticket, newSL, currTP);
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double gain = openPx - ask;

            // 1. Auto-Breakeven
            if(p.breakevenTriggerUSD > 0.0 && gain >= p.breakevenTriggerUSD)
            {
               double beSL = ZSX_NormalizePrice(m_symbol, openPx - MathMax(0.0, p.breakevenLockUSD));
               if((currSL == 0.0 || beSL < currSL - 2.0 * pt) && beSL >= ask + minDist)
                  newSL = beSL;
            }

            // 2. Trailing Stop
            if(p.trailingStartUSD > 0.0 && p.trailingDistUSD > 0.0 && gain >= p.trailingStartUSD)
            {
               double trailSL = ZSX_NormalizePrice(m_symbol, ask + p.trailingDistUSD);
               if((newSL == 0.0 || trailSL < newSL - 2.0 * pt) && trailSL >= ask + minDist)
                  newSL = trailSL;
            }

            if(newSL > 0.0 && MathAbs(newSL - currSL) > 2.0 * pt)
               trade.PositionModify(ticket, newSL, currTP);
         }
      }
   }

public:
   CModTrendBreakout()
      : m_symbol(""), m_magic(0),
        m_emaHandle(INVALID_HANDLE), m_atrHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M15), m_cachedEmaPeriod(0), m_cachedAtrPeriod(0),
        m_lastSignalBar(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastSignalBar = 0;
   }

   void Deinit()
   {
      ReleaseHandles();
   }

   void OnTick(CTrade &trade,
               const ZSXTrendParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandles(p)) return;

      // 1. Selalu kawal Breakeven & Trailing Stop (baik Normal maupun Mode Aman)
      ManageBreakevenAndTrailing(trade, p);

      if(manageOnly || !spreadOk)
         return;

      int openCount = ZSX_CountTotalPositions(m_symbol, m_magic);
      if(openCount >= MathMax(1, p.maxOpenPositions))
         return;

      datetime barTime = iTime(m_symbol, m_cachedTF, 0);
      if(barTime == 0 || barTime == m_lastSignalBar)
         return;

      int lookback = MathMax(5, MathMin(200, p.lookbackBars));
      double emaBuf[1], atrBuf[1];
      if(CopyBuffer(m_emaHandle, 0, 1, 1, emaBuf) < 1) return;
      if(CopyBuffer(m_atrHandle, 0, 1, 1, atrBuf) < 1) return;

      double ema1   = emaBuf[0];
      double atr1   = atrBuf[0];
      double close1 = iClose(m_symbol, m_cachedTF, 1);

      // Hitung Donchian High & Low dari candle [2 .. lookback+1]
      int highestIdx = iHighest(m_symbol, m_cachedTF, MODE_HIGH, lookback, 2);
      int lowestIdx  = iLowest(m_symbol,  m_cachedTF, MODE_LOW,  lookback, 2);
      if(highestIdx < 0 || lowestIdx < 0) return;

      double donchianHigh = iHigh(m_symbol, m_cachedTF, highestIdx);
      double donchianLow  = iLow(m_symbol,  m_cachedTF, lowestIdx);

      bool emaAllowsBuy  = (!p.useEmaFilter || close1 > ema1);
      bool emaAllowsSell = (!p.useEmaFilter || close1 < ema1);

      double minDist = ZSX_MinStopDistance(m_symbol);
      double slDist  = MathMax(MathMax(p.minSlUSD, minDist * 1.5), atr1 * MathMax(0.5, p.slAtrMultiplier));
      double tpDist  = slDist * MathMax(1.0, p.rrRatio);
      double lot     = ZSX_NormalizeLots(m_symbol, p.baseLot);

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

      // Breakout ke atas (BUY)
      if(close1 > donchianHigh && emaAllowsBuy)
      {
         double sl = ZSX_NormalizePrice(m_symbol, ask - slDist);
         double tp = ZSX_NormalizePrice(m_symbol, ask + tpDist);
         if(sl <= bid - minDist && tp >= ask + minDist)
         {
            if(trade.Buy(lot, m_symbol, 0.0, sl, tp, "ZSX-TREND-B"))
               m_lastSignalBar = barTime;
         }
      }
      // Breakout ke bawah (SELL)
      else if(close1 < donchianLow && emaAllowsSell)
      {
         double sl = ZSX_NormalizePrice(m_symbol, bid + slDist);
         double tp = ZSX_NormalizePrice(m_symbol, bid - tpDist);
         if(sl >= ask + minDist && tp <= bid - minDist)
         {
            if(trade.Sell(lot, m_symbol, 0.0, sl, tp, "ZSX-TREND-S"))
               m_lastSignalBar = barTime;
         }
      }
   }
};

#endif
