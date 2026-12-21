//+------------------------------------------------------------------+
//|                                               ZSX_ModRsi999.mqh  |
//|         ZS-X RSI 99-9 ENGINE v6.30 (Market + 5 Limit Layers)     |
//|  - RSI <= 9  (bisa diatur): Entry BUY + pasang N BUY LIMIT       |
//|  - RSI >= 99 (bisa diatur): Close semua BUY + hapus pending      |
//|  - RSI >= 99 (bisa diatur): Entry SELL + pasang N SELL LIMIT     |
//|  - RSI <= 9  (bisa diatur): Close semua SELL + hapus pending     |
//|  - Minimal & bersih: hanya 8 parameter inti                      |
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

   void CountSide(const ENUM_POSITION_TYPE side, int &posCount, double &totalPL)
   {
      posCount = 0;
      totalPL  = 0.0;
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;
         posCount++;
         totalPL += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      }
   }

   int CloseAllSide(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         closed += ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         int rem = 0; double pl = 0.0;
         CountSide(side, rem, pl);
         if(rem == 0) break;
      }
      return closed;
   }

   void PlaceLimitGrid(CTrade &trade,
                       const ENUM_POSITION_TYPE side,
                       const double lot,
                       const double anchorPx,
                       const int layers,
                       const double stepUSD)
   {
      double minDist = ZSX_MinStopDistance(m_symbol);
      double step    = MathMax(minDist, stepUSD);
      int    count   = MathMax(0, MathMin(30, layers));

      for(int i = 1; i <= count; i++)
      {
         if(side == POSITION_TYPE_BUY)
         {
            double px = ZSX_NormalizePrice(m_symbol, anchorPx - step * i);
            double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
            if(px <= ask - minDist)
               trade.BuyLimit(lot, px, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, StringFormat("ZSX-999-BL%d", i));
         }
         else
         {
            double px = ZSX_NormalizePrice(m_symbol, anchorPx + step * i);
            double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
            if(px >= bid + minDist)
               trade.SellLimit(lot, px, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, StringFormat("ZSX-999-SL%d", i));
         }
      }
   }

public:
   CModRsi999()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_cTF(PERIOD_M1), m_cRsiPer(0),
        m_lastCloseTime(0), m_hudRsi(50.0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastCloseTime = 0;
      m_hudRsi        = 50.0;
      m_hudPhase      = "READY";
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   void ResetState()
   {
      m_lastCloseTime = 0;
      m_hudPhase      = "RESET";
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
      m_hudRsi = rsiVal;

      int    buyCnt = 0, sellCnt = 0;
      double buyPL  = 0.0, sellPL  = 0.0;
      CountSide(POSITION_TYPE_BUY,  buyCnt,  buyPL);
      CountSide(POSITION_TYPE_SELL, sellCnt, sellPL);

      datetime now = TimeCurrent();

      // 1. TP BERDASARKAN RSI (selalu dikawal termasuk saat Mode Aman)
      //    BUY  -> tutup semua & hapus pending saat RSI >= rsiSellLevel (default 99)
      if(buyCnt > 0 && rsiVal >= p.rsiSellLevel)
      {
         int del = ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         int cls = CloseAllSide(trade, POSITION_TYPE_BUY);
         m_lastCloseTime = now;
         m_hudPhase      = "TP BUY @ RSI HIGH";
         PrintFormat("[ZS-X RSI 99-9] TP BUY! RSI(%d)=%.1f >= %.1f | Tutup %d pos, Hapus %d limit | PL %.2f",
                     p.rsiPeriod, rsiVal, p.rsiSellLevel, cls, del, buyPL);
         return;
      }

      //    SELL -> tutup semua & hapus pending saat RSI <= rsiBuyLevel (default 9)
      if(sellCnt > 0 && rsiVal <= p.rsiBuyLevel)
      {
         int del = ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         int cls = CloseAllSide(trade, POSITION_TYPE_SELL);
         m_lastCloseTime = now;
         m_hudPhase      = "TP SELL @ RSI LOW";
         PrintFormat("[ZS-X RSI 99-9] TP SELL! RSI(%d)=%.1f <= %.1f | Tutup %d pos, Hapus %d limit | PL %.2f",
                     p.rsiPeriod, rsiVal, p.rsiBuyLevel, cls, del, sellPL);
         return;
      }

      if(buyCnt > 0)
      {
         m_hudPhase = StringFormat("HOLD BUY (%dL) -> TP RSI>=%.0f", buyCnt, p.rsiSellLevel);
         return;
      }
      if(sellCnt > 0)
      {
         m_hudPhase = StringFormat("HOLD SELL (%dL) -> TP RSI<=%.0f", sellCnt, p.rsiBuyLevel);
         return;
      }

      if(manageOnly)
      {
         m_hudPhase = "MODE AMAN";
         return;
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      // 2. Jeda cooldown setelah TP sebelum entry baru
      if(now < m_lastCloseTime + MathMax(0, p.cooldownSec))
      {
         m_hudPhase = "COOLDOWN";
         return;
      }

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
         return;

      double lot     = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      int    nLimits = MathMax(0, MathMin(30, p.limitLayers));
      double stepUSD = MathMax(0.05, p.layerStepUSD);

      // 3. ENTRY BARU + PASANG LIMIT GRID
      if(rsiVal <= p.rsiBuyLevel)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-B1"))
         {
            PlaceLimitGrid(trade, POSITION_TYPE_BUY, lot, bid, nLimits, stepUSD);
            m_hudPhase = StringFormat("BUY + %d LIMIT", nLimits);
            PrintFormat("[ZS-X RSI 99-9] ENTRY BUY! RSI(%d)=%.1f <= %.1f | Lot %.2f + %d BUY LIMIT (Step %.2f USD)",
                        p.rsiPeriod, rsiVal, p.rsiBuyLevel, lot, nLimits, stepUSD);
         }
         return;
      }

      if(rsiVal >= p.rsiSellLevel)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-S1"))
         {
            PlaceLimitGrid(trade, POSITION_TYPE_SELL, lot, ask, nLimits, stepUSD);
            m_hudPhase = StringFormat("SELL + %d LIMIT", nLimits);
            PrintFormat("[ZS-X RSI 99-9] ENTRY SELL! RSI(%d)=%.1f >= %.1f | Lot %.2f + %d SELL LIMIT (Step %.2f USD)",
                        p.rsiPeriod, rsiVal, p.rsiSellLevel, lot, nLimits, stepUSD);
         }
         return;
      }

      m_hudPhase = StringFormat("TUNGGU RSI (<=%.0f BUY | >=%.0f SELL)", p.rsiBuyLevel, p.rsiSellLevel);
   }
};

#endif
