//+------------------------------------------------------------------+
//|                                               ZSX_ModRsiZone.mqh |
//|   ZS-X RSI ZONE 15/85 ENGINE v6.90 (BUY/FULL BUY -> TP RSI 50)   |
//|  - BUY  : RSI <= 15 cicil (maxNormalLayers)                      |
//|           RSI <= 10 FULL BUY (sampai maxTotalLayers)             |
//|  - SELL : Cermin persis (RSI >= 85 / >= 90)                      |
//|  - TP   : RSI kembali ke 50 (tpLevel) & net profit >= minProfit  |
//|  - Live RSI (shift 0), jarak minimal layerStepUSD + cooldown     |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_RSI_ZONE_MQH__
#define __ZSX_MOD_RSI_ZONE_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModRsiZone
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cRsiPer;
   datetime        m_lastCloseTime;
   datetime        m_lastEntryTime;
   double          m_hudRsi;
   string          m_hudPhase;

   void ReleaseHandle()
   {
      if(m_rsiH != INVALID_HANDLE)
      {
         IndicatorRelease(m_rsiH);
         m_rsiH = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXRsiZoneParams &p)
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

   void ScanSide(const ENUM_POSITION_TYPE side,
                 int &posCount,
                 double &totalLots,
                 double &totalPL,
                 double &lowestOpen,
                 double &highestOpen) const
   {
      posCount    = 0;
      totalLots   = 0.0;
      totalPL     = 0.0;
      lowestOpen  = 0.0;
      highestOpen = 0.0;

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
         totalLots += vol;
         totalPL   += pl;
      }
   }

   int CloseSide(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;
         if(trade.PositionClose(tk))
            closed++;
      }
      return closed;
   }

public:
   CModRsiZone()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_cTF(PERIOD_M1), m_cRsiPer(0),
        m_lastCloseTime(0), m_lastEntryTime(0), m_hudRsi(50.0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastCloseTime = 0;
      m_lastEntryTime = 0;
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
      m_lastEntryTime = 0;
      m_hudPhase      = "RESET";
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   string GetHudLine() const
   {
      int rsiShow = (m_cRsiPer > 0) ? m_cRsiPer : 14;
      return StringFormat("RSI ZONE | RSI(%d): %.1f | %s", rsiShow, m_hudRsi, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXRsiZoneParams &p,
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
      double buyLots = 0.0, sellLots = 0.0, buyPL = 0.0, sellPL = 0.0;
      double buyLow = 0.0, buyHigh = 0.0, sellLow = 0.0, sellHigh = 0.0;
      ScanSide(POSITION_TYPE_BUY,  buyCnt,  buyLots,  buyPL,  buyLow,  buyHigh);
      ScanSide(POSITION_TYPE_SELL, sellCnt, sellLots, sellPL, sellLow, sellHigh);

      datetime now = TimeCurrent();
      double bid   = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask   = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      // 1. TP BASKET DI GARIS TENGAH (RSI 50) — selalu aktif termasuk Mode Aman!
      double minProf = MathMax(0.0, p.minProfitMoney);
      if(buyCnt > 0 && rsiVal >= p.tpLevel && buyPL > minProf)
      {
         int cls = CloseSide(trade, POSITION_TYPE_BUY);
         m_lastCloseTime = now;
         m_hudPhase = StringFormat("TP BUY %dL (+%.2f)", cls, buyPL);
         PrintFormat("[ZS-X RSI ZONE] TP BUY! RSI=%.1f >= %.1f | %d layer ditutup | Profit +%.2f",
                     rsiVal, p.tpLevel, cls, buyPL);
         return;
      }

      if(sellCnt > 0 && rsiVal <= p.tpLevel && sellPL > minProf)
      {
         int cls = CloseSide(trade, POSITION_TYPE_SELL);
         m_lastCloseTime = now;
         m_hudPhase = StringFormat("TP SELL %dL (+%.2f)", cls, sellPL);
         PrintFormat("[ZS-X RSI ZONE] TP SELL! RSI=%.1f <= %.1f | %d layer ditutup | Profit +%.2f",
                     rsiVal, p.tpLevel, cls, sellPL);
         return;
      }

      if(manageOnly)
      {
         m_hudPhase = (buyCnt + sellCnt > 0)
                      ? StringFormat("MODE AMAN (%dL -> TP %.0f)", buyCnt + sellCnt, p.tpLevel)
                      : "MODE AMAN";
         return;
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      double lot       = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      int    maxNorm   = MathMax(1, MathMin(30, p.maxNormalLayers));
      int    maxTotal  = MathMax(maxNorm, MathMin(30, p.maxTotalLayers));
      double stepUSD   = MathMax(0.05, p.layerStepUSD);
      int    layCD     = MathMax(0, p.layerCooldownSec);
      bool   timeOk    = (now >= m_lastEntryTime + layCD);

      // 2. ZONA BUY (RSI <= 15 cicil | RSI <= 10 FULL BUY)
      if(sellCnt == 0 && (rsiVal <= p.buyLevel || buyCnt > 0))
      {
         bool isFullBuy = (rsiVal <= p.fullBuyLevel);
         int  allowed   = isFullBuy ? maxTotal : maxNorm;

         if(buyCnt == 0)
         {
            if(now < m_lastCloseTime + MathMax(0, p.cooldownSec))
            {
               m_hudPhase = "COOLDOWN";
               return;
            }
            if(rsiVal <= p.buyLevel)
            {
               string cm = isFullBuy ? "ZSX-ZN-FB1" : "ZSX-ZN-B1";
               if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, cm))
               {
                  m_lastEntryTime = now;
                  m_hudPhase = StringFormat("%s #1 (RSI %.1f)", isFullBuy ? "FULL BUY" : "BUY", rsiVal);
                  PrintFormat("[ZS-X RSI ZONE] %s #1 | RSI=%.1f | Lot %.2f", isFullBuy ? "FULL BUY" : "BUY", rsiVal, lot);
               }
               return;
            }
         }
         else
         {
            if(buyCnt < allowed && timeOk && rsiVal <= p.buyLevel && ask <= buyLow - stepUSD)
            {
               string cm = isFullBuy ? StringFormat("ZSX-ZN-FB%d", buyCnt + 1) : StringFormat("ZSX-ZN-B%d", buyCnt + 1);
               if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, cm))
               {
                  m_lastEntryTime = now;
                  m_hudPhase = StringFormat("%s #%d/%d", isFullBuy ? "FULL BUY" : "BUY", buyCnt + 1, allowed);
                  PrintFormat("[ZS-X RSI ZONE] %s #%d/%d | RSI=%.1f | Step %.2f USD",
                              isFullBuy ? "FULL BUY" : "BUY", buyCnt + 1, allowed, rsiVal, stepUSD);
               }
               return;
            }
            m_hudPhase = StringFormat("BUY %d/%dL (PL %.2f -> TP %.0f)", buyCnt, maxTotal, buyPL, p.tpLevel);
            return;
         }
      }

      // 3. ZONA SELL (RSI >= 85 cicil | RSI >= 90 FULL SELL)
      if(buyCnt == 0 && (rsiVal >= p.sellLevel || sellCnt > 0))
      {
         bool isFullSell = (rsiVal >= p.fullSellLevel);
         int  allowed    = isFullSell ? maxTotal : maxNorm;

         if(sellCnt == 0)
         {
            if(now < m_lastCloseTime + MathMax(0, p.cooldownSec))
            {
               m_hudPhase = "COOLDOWN";
               return;
            }
            if(rsiVal >= p.sellLevel)
            {
               string cm = isFullSell ? "ZSX-ZN-FS1" : "ZSX-ZN-S1";
               if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, cm))
               {
                  m_lastEntryTime = now;
                  m_hudPhase = StringFormat("%s #1 (RSI %.1f)", isFullSell ? "FULL SELL" : "SELL", rsiVal);
                  PrintFormat("[ZS-X RSI ZONE] %s #1 | RSI=%.1f | Lot %.2f", isFullSell ? "FULL SELL" : "SELL", rsiVal, lot);
               }
               return;
            }
         }
         else
         {
            if(sellCnt < allowed && timeOk && rsiVal >= p.sellLevel && bid >= sellHigh + stepUSD)
            {
               string cm = isFullSell ? StringFormat("ZSX-ZN-FS%d", sellCnt + 1) : StringFormat("ZSX-ZN-S%d", sellCnt + 1);
               if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, cm))
               {
                  m_lastEntryTime = now;
                  m_hudPhase = StringFormat("%s #%d/%d", isFullSell ? "FULL SELL" : "SELL", sellCnt + 1, allowed);
                  PrintFormat("[ZS-X RSI ZONE] %s #%d/%d | RSI=%.1f | Step %.2f USD",
                              isFullSell ? "FULL SELL" : "SELL", sellCnt + 1, allowed, rsiVal, stepUSD);
               }
               return;
            }
            m_hudPhase = StringFormat("SELL %d/%dL (PL %.2f -> TP %.0f)", sellCnt, maxTotal, sellPL, p.tpLevel);
            return;
         }
      }

      m_hudPhase = StringFormat("TUNGGU (<=%.0f BUY | >=%.0f SELL)", p.buyLevel, p.sellLevel);
   }
};

#endif
