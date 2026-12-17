//+------------------------------------------------------------------+
//|                                            ZSX_ModRsiMarti.mqh   |
//|  Modul 06: ZS-X RSI MARTI                                        |
//|  - Entry BUY saat RSI <= Oversold (30), SELL saat RSI >= OB (70) |
//|  - Averaging Martingale halus (Multiplier x1.4, Step 15 Pips)    |
//|  - Basket TP Uang serentak per sisi + Cut Loss Per Sisi          |
//|  - Aman terhadap ganti parameter live (recreate handle otomatis) |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODRSIMARTI_MQH__
#define __ZSX_MODRSIMARTI_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXRsiSideInfo
{
   int    count;
   double totalLots;
   double totalPL;
   double lowestOpen;
   double highestOpen;
};

class CModRsiMarti
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedPeriod;
   datetime        m_buyCooldownUntil;
   datetime        m_sellCooldownUntil;
   datetime        m_failCooldownUntil;
   double          m_lastRsi;

   void ReleaseHandle()
   {
      if(m_rsiHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_rsiHandle);
         m_rsiHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXRsiMartiParams &p)
   {
      ENUM_TIMEFRAMES tf  = MinutesToTimeframe(p.timeframeMinutes);
      int             per = MathMax(2, p.rsiPeriod);
      if(m_rsiHandle == INVALID_HANDLE || tf != m_cachedTF || per != m_cachedPeriod)
      {
         ReleaseHandle();
         m_rsiHandle    = iRSI(m_symbol, tf, per, PRICE_CLOSE);
         m_cachedTF     = tf;
         m_cachedPeriod = per;
      }
      return (m_rsiHandle != INVALID_HANDLE);
   }

   void ResetSide(ZSXRsiSideInfo &s)
   {
      s.count       = 0;
      s.totalLots   = 0.0;
      s.totalPL     = 0.0;
      s.lowestOpen  = 0.0;
      s.highestOpen = 0.0;
   }

   void ScanSides(ZSXRsiSideInfo &buyS, ZSXRsiSideInfo &sellS)
   {
      ResetSide(buyS);
      ResetSide(sellS);

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             vol    = PositionGetDouble(POSITION_VOLUME);
         double             pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(ptype == POSITION_TYPE_BUY)
         {
            if(buyS.count == 0)
            {
               buyS.lowestOpen  = openPx;
               buyS.highestOpen = openPx;
            }
            else
            {
               if(openPx < buyS.lowestOpen)  buyS.lowestOpen  = openPx;
               if(openPx > buyS.highestOpen) buyS.highestOpen = openPx;
            }
            buyS.count++;
            buyS.totalLots += vol;
            buyS.totalPL   += pl;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(sellS.count == 0)
            {
               sellS.lowestOpen  = openPx;
               sellS.highestOpen = openPx;
            }
            else
            {
               if(openPx < sellS.lowestOpen)  sellS.lowestOpen  = openPx;
               if(openPx > sellS.highestOpen) sellS.highestOpen = openPx;
            }
            sellS.count++;
            sellS.totalLots += vol;
            sellS.totalPL   += pl;
         }
      }
   }

   int CountSide(const ENUM_POSITION_TYPE side)
   {
      int cnt = 0;
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == side)
            cnt++;
      }
      return cnt;
   }

   int CloseSideGuaranteed(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         closed += ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         if(CountSide(side) == 0)
            break;
      }
      return closed;
   }

   double ComputeLayerLot(const ZSXRsiMartiParams &p, const int layerIndex)
   {
      double base = MathMax(0.01, p.baseLot);
      double mult = MathMax(1.0, MathMin(3.0, p.lotMultiplier));
      double raw  = base * MathPow(mult, (double)layerIndex);
      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;
      return ZSX_NormalizeLotsNearest(m_symbol, raw);
   }

public:
   CModRsiMarti()
      : m_symbol(""), m_magic(0), m_rsiHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M5), m_cachedPeriod(0),
        m_buyCooldownUntil(0), m_sellCooldownUntil(0), m_failCooldownUntil(0),
        m_lastRsi(50.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_buyCooldownUntil  = 0;
      m_sellCooldownUntil = 0;
      m_failCooldownUntil = 0;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   string GetHudLine() const
   {
      return StringFormat("RSI Live: %.1f", m_lastRsi);
   }

   void OnTick(CTrade &trade,
               const ZSXRsiMartiParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      ZSXRsiSideInfo buyS, sellS;
      ScanSides(buyS, sellS);

      datetime now   = TimeCurrent();
      int      cdSec = MathMax(0, p.cooldownSec);

      // 1. BASKET TP PER SISI (tetap aktif saat Mode Aman / spread melebar)
      double targetMoney = MathMax(0.10, p.basketTpMoney);

      if(buyS.count > 0 && buyS.totalPL >= targetMoney)
      {
         int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
         m_buyCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X RSI Marti] BASKET BUY TP! %d layer ditutup | Net +%.2f >= +%.2f",
                     cls, buyS.totalPL, targetMoney);
         ScanSides(buyS, sellS);
      }

      if(sellS.count > 0 && sellS.totalPL >= targetMoney)
      {
         int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
         m_sellCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X RSI Marti] BASKET SELL TP! %d layer ditutup | Net +%.2f >= +%.2f",
                     cls, sellS.totalPL, targetMoney);
         ScanSides(buyS, sellS);
      }

      // 2. CUT LOSS PER SISI (tutup sisi minus saja, sisi lawan tetap jalan)
      if(p.sideCutLossMoney > 0.0)
      {
         if(buyS.count > 0 && buyS.totalPL <= -p.sideCutLossMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + MathMax(10, cdSec);
            PrintFormat("[ZS-X RSI Marti] CUT LOSS BUY! %d layer ditutup | Floating %.2f <= -%.2f",
                        cls, buyS.totalPL, p.sideCutLossMoney);
            ScanSides(buyS, sellS);
         }
         if(sellS.count > 0 && sellS.totalPL <= -p.sideCutLossMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + MathMax(10, cdSec);
            PrintFormat("[ZS-X RSI Marti] CUT LOSS SELL! %d layer ditutup | Floating %.2f <= -%.2f",
                        cls, sellS.totalPL, p.sideCutLossMoney);
            ScanSides(buyS, sellS);
         }
      }

      if(!EnsureHandle(p))
         return;

      double rsiBuf[1];
      if(CopyBuffer(m_rsiHandle, 0, 0, 1, rsiBuf) >= 1)
         m_lastRsi = rsiBuf[0];
      else
         return;

      if(manageOnly || !spreadOk || now < m_failCooldownUntil)
         return;

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      double stepDist  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.stepPips));
      int    maxLayers = MathMax(1, MathMin(25, p.maxLayersPerSide));

      // 3. SISI BUY: Layer 1 saat RSI <= Oversold | Averaging tiap turun stepPips
      if(now >= m_buyCooldownUntil)
      {
         if(buyS.count == 0 && m_lastRsi <= p.rsiOversold)
         {
            double lot = ComputeLayerLot(p, 0);
            if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-RSIM-B1"))
               PrintFormat("[ZS-X RSI Marti] BUY L1 (%.2f lot) | RSI=%.1f <= %.1f", lot, m_lastRsi, p.rsiOversold);
            else
               m_failCooldownUntil = now + 5;
         }
         else if(buyS.count > 0 && buyS.count < maxLayers && ask <= buyS.lowestOpen - stepDist)
         {
            double lot = ComputeLayerLot(p, buyS.count);
            string cmt = StringFormat("ZSX-RSIM-B%d", buyS.count + 1);
            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, cmt))
               m_failCooldownUntil = now + 5;
         }
      }

      // 4. SISI SELL: Layer 1 saat RSI >= Overbought | Averaging tiap naik stepPips
      if(now >= m_sellCooldownUntil)
      {
         if(sellS.count == 0 && m_lastRsi >= p.rsiOverbought)
         {
            double lot = ComputeLayerLot(p, 0);
            if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-RSIM-S1"))
               PrintFormat("[ZS-X RSI Marti] SELL L1 (%.2f lot) | RSI=%.1f >= %.1f", lot, m_lastRsi, p.rsiOverbought);
            else
               m_failCooldownUntil = now + 5;
         }
         else if(sellS.count > 0 && sellS.count < maxLayers && bid >= sellS.highestOpen + stepDist)
         {
            double lot = ComputeLayerLot(p, sellS.count);
            string cmt = StringFormat("ZSX-RSIM-S%d", sellS.count + 1);
            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, cmt))
               m_failCooldownUntil = now + 5;
         }
      }
   }
};

#endif
