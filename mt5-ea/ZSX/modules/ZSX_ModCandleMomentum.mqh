//+------------------------------------------------------------------+
//|                                       ZSX_ModCandleMomentum.mqh  |
//|   Modul 03: Candle Momentum Strategy (Body + EMA + TP/SL Trail)  |
//|   - Deteksi candle momentum kuat (body min pips, solid %, mult)  |
//|   - Entry otomatis searah momentum dengan TP & SL dalam pips     |
//|   - Trailing SL otomatis mengikuti momentum (bisa diatur/OFF)    |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODCANDLEMOMENTUM_MQH__
#define __ZSX_MODCANDLEMOMENTUM_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModCandleMomentum
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   ENUM_TIMEFRAMES m_cachedHandleTF;
   int             m_cachedEmaPeriod;
   datetime        m_lastEvalBar;

   void ReleaseHandles()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandles(const ZSXMomentumParams &p)
   {
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      if(tf != m_cachedTF)
      {
         m_cachedTF    = tf;
         m_lastEvalBar = 0;
      }

      if(!p.useEmaFilter)
      {
         ReleaseHandles();
         m_cachedEmaPeriod = 0;
         m_cachedHandleTF  = PERIOD_CURRENT;
         return true;
      }

      int emaP = MathMax(5, p.emaPeriod);
      if(m_emaHandle == INVALID_HANDLE || emaP != m_cachedEmaPeriod || m_cachedHandleTF != m_cachedTF)
      {
         ReleaseHandles();
         m_emaHandle       = iMA(m_symbol, m_cachedTF, emaP, 0, MODE_EMA, PRICE_CLOSE);
         m_cachedEmaPeriod = emaP;
         m_cachedHandleTF  = m_cachedTF;
      }

      return (m_emaHandle != INVALID_HANDLE);
   }

   void ManageTrailing(CTrade &trade, const ZSXMomentumParams &p)
   {
      if(!p.trailingEnabled || p.trailingDistPips <= 0.0)
         return;

      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double startDist = ZSX_PipsToPrice(m_symbol, MathMax(0.0, p.trailingStartPips));
      double trailDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.trailingDistPips));
      if(trailDist < minDist) trailDist = minDist;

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

         if(ptype == POSITION_TYPE_BUY)
         {
            double gain = bid - openPx;
            if(gain >= startDist)
            {
               double newSL = ZSX_NormalizePrice(m_symbol, bid - trailDist);
               if((currSL == 0.0 || newSL > currSL + 2.0 * pt) && newSL <= bid - minDist)
                  trade.PositionModify(ticket, newSL, currTP);
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double gain = openPx - ask;
            if(gain >= startDist)
            {
               double newSL = ZSX_NormalizePrice(m_symbol, ask + trailDist);
               if((currSL == 0.0 || newSL < currSL - 2.0 * pt) && newSL >= ask + minDist)
                  trade.PositionModify(ticket, newSL, currTP);
            }
         }
      }
   }

public:
   CModCandleMomentum()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M5), m_cachedHandleTF(PERIOD_CURRENT),
        m_cachedEmaPeriod(0), m_lastEvalBar(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol      = sym;
      m_magic       = magic;
      m_lastEvalBar = 0;
   }

   void Deinit()
   {
      ReleaseHandles();
   }

   void OnTick(CTrade &trade,
               const ZSXMomentumParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      // 1. Selalu kawal Trailing SL (tetap berjalan baik Normal maupun Mode Aman)
      ManageTrailing(trade, p);

      if(manageOnly || !spreadOk)
         return;

      if(!EnsureHandles(p))
         return;

      datetime barTime = iTime(m_symbol, m_cachedTF, 0);
      if(barTime == 0 || barTime == m_lastEvalBar)
         return;

      double open1  = iOpen(m_symbol,  m_cachedTF, 1);
      double close1 = iClose(m_symbol, m_cachedTF, 1);
      double high1  = iHigh(m_symbol,  m_cachedTF, 1);
      double low1   = iLow(m_symbol,   m_cachedTF, 1);
      if(open1 <= 0.0 || close1 <= 0.0 || high1 <= low1)
         return;

      double ema1 = 0.0;
      if(p.useEmaFilter)
      {
         double emaBuf[1];
         if(CopyBuffer(m_emaHandle, 0, 1, 1, emaBuf) < 1)
            return;
         ema1 = emaBuf[0];
      }

      // Tandai candle baru sudah dievaluasi agar tidak double-entry di bar yang sama
      m_lastEvalBar = barTime;

      double body1        = MathAbs(close1 - open1);
      double range1       = high1 - low1;
      double bodyRatioPct = (range1 > 0.0) ? (body1 / range1 * 100.0) : 0.0;

      // Hitung rata-rata body candle pembanding [2 .. avgBars+1]
      int    avgBars  = MathMax(3, MathMin(100, p.avgBodyBars));
      double sumBody  = 0.0;
      int    validCnt = 0;
      for(int k = 2; k <= avgBars + 1; k++)
      {
         double o = iOpen(m_symbol,  m_cachedTF, k);
         double c = iClose(m_symbol, m_cachedTF, k);
         if(o > 0.0 && c > 0.0)
         {
            sumBody += MathAbs(c - o);
            validCnt++;
         }
      }
      double avgBody = (validCnt > 0) ? (sumBody / validCnt) : 0.0;

      double minBodyPrice = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.minBodyPips));
      bool   sizeOk       = (body1 >= minBodyPrice);
      bool   ratioOk      = (bodyRatioPct >= MathMax(20.0, MathMin(100.0, p.minBodyRatioPct)));
      bool   relOk        = (p.bodyMultiplier <= 1.0 || avgBody <= 0.0 || body1 >= avgBody * p.bodyMultiplier);

      bool isBullMom = (sizeOk && ratioOk && relOk && close1 > open1);
      bool isBearMom = (sizeOk && ratioOk && relOk && close1 < open1);
      if(!isBullMom && !isBearMom)
         return;

      // Opsional: tutup posisi yang berlawanan arah jika muncul candle momentum balik
      if(p.closeOnOppositeCandle)
      {
         if(isBullMom) ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_SELL);
         if(isBearMom) ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_BUY);
      }

      int openCount = ZSX_CountTotalPositions(m_symbol, m_magic);
      if(openCount >= MathMax(1, p.maxOpenPositions))
         return;

      bool emaAllowsBuy  = (!p.useEmaFilter || close1 > ema1);
      bool emaAllowsSell = (!p.useEmaFilter || close1 < ema1);

      double minDist = ZSX_MinStopDistance(m_symbol);
      double tpDist  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.tpPips));
      double slDist  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.slPips));
      if(tpDist < minDist) tpDist = minDist;
      if(slDist < minDist) slDist = minDist;

      double lot = ZSX_NormalizeLots(m_symbol, p.baseLot);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0) return;

      double pipSz = ZSX_PipSize(m_symbol);
      double bodyPips = (pipSz > 0.0) ? (body1 / pipSz) : 0.0;

      if(isBullMom && emaAllowsBuy)
      {
         double sl = ZSX_NormalizePrice(m_symbol, ask - slDist);
         double tp = ZSX_NormalizePrice(m_symbol, ask + tpDist);
         if(sl > bid - minDist) sl = ZSX_NormalizePrice(m_symbol, bid - minDist);
         if(tp < ask + minDist) tp = ZSX_NormalizePrice(m_symbol, ask + minDist);

         if(trade.Buy(lot, m_symbol, 0.0, sl, tp, "ZSX-MOM-B"))
         {
            PrintFormat("[ZS-X Momentum] BUY dibuka | Body=%.1f pips (%.0f%% solid) | Lot=%.2f | TP=%.1f pips | SL=%.1f pips",
                        bodyPips, bodyRatioPct, lot, p.tpPips, p.slPips);
         }
      }
      else if(isBearMom && emaAllowsSell)
      {
         double sl = ZSX_NormalizePrice(m_symbol, bid + slDist);
         double tp = ZSX_NormalizePrice(m_symbol, bid - tpDist);
         if(sl < ask + minDist) sl = ZSX_NormalizePrice(m_symbol, ask + minDist);
         if(tp > bid - minDist) tp = ZSX_NormalizePrice(m_symbol, bid - minDist);

         if(trade.Sell(lot, m_symbol, 0.0, sl, tp, "ZSX-MOM-S"))
         {
            PrintFormat("[ZS-X Momentum] SELL dibuka | Body=%.1f pips (%.0f%% solid) | Lot=%.2f | TP=%.1f pips | SL=%.1f pips",
                        bodyPips, bodyRatioPct, lot, p.tpPips, p.slPips);
         }
      }
   }
};

#endif
