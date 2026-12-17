//+------------------------------------------------------------------+
//|                                            ZSX_ModGilingan.mqh   |
//|  Modul 08: ZS-X GILINGAN (Dual-Side Grinder Agresif)             |
//|  - Buka BUY & SELL market serentak, masing-masing dengan TP cepat|
//|  - Begitu kena TP langsung buka ulang (menggiling profit terus)  |
//|  - Jika berlawanan, tambah layer tiap Step Pips (Mult halus)     |
//|  - Basket TP Per Sisi (>=2 layer net profit) + Cut Loss Per Sisi |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODGILINGAN_MQH__
#define __ZSX_MODGILINGAN_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXGilingSide
{
   int    count;
   double totalPL;
   double lowestOpen;
   double highestOpen;
};

class CModGilingan
{
private:
   string   m_symbol;
   long     m_magic;
   int      m_emaHandle;
   datetime m_buyCooldownUntil;
   datetime m_sellCooldownUntil;
   datetime m_failCooldownUntil;

   void ReleaseHandle()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureEmaHandle()
   {
      if(m_emaHandle == INVALID_HANDLE)
         m_emaHandle = iMA(m_symbol, PERIOD_M1, 20, 0, MODE_EMA, PRICE_CLOSE);
      return (m_emaHandle != INVALID_HANDLE);
   }

   void ResetSide(ZSXGilingSide &s)
   {
      s.count       = 0;
      s.totalPL     = 0.0;
      s.lowestOpen  = 0.0;
      s.highestOpen = 0.0;
   }

   void ScanSides(ZSXGilingSide &buyS, ZSXGilingSide &sellS)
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
         double             pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(ptype == POSITION_TYPE_BUY)
         {
            if(buyS.count == 0) { buyS.lowestOpen = openPx; buyS.highestOpen = openPx; }
            else
            {
               if(openPx < buyS.lowestOpen)  buyS.lowestOpen  = openPx;
               if(openPx > buyS.highestOpen) buyS.highestOpen = openPx;
            }
            buyS.count++;
            buyS.totalPL += pl;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(sellS.count == 0) { sellS.lowestOpen = openPx; sellS.highestOpen = openPx; }
            else
            {
               if(openPx < sellS.lowestOpen)  sellS.lowestOpen  = openPx;
               if(openPx > sellS.highestOpen) sellS.highestOpen = openPx;
            }
            sellS.count++;
            sellS.totalPL += pl;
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

   void EnsureSingleTp(CTrade &trade, const double tpDist)
   {
      if(tpDist <= 0.0) return;
      double minDist = ZSX_MinStopDistance(m_symbol);
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         double currTP = PositionGetDouble(POSITION_TP);
         if(currTP > 0.0) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             currSL = PositionGetDouble(POSITION_SL);

         if(ptype == POSITION_TYPE_BUY)
         {
            double tp = ZSX_NormalizePrice(m_symbol, openPx + tpDist);
            if(tp >= ask + minDist)
               trade.PositionModify(ticket, currSL, tp);
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double tp = ZSX_NormalizePrice(m_symbol, openPx - tpDist);
            if(tp > 0.0 && tp <= bid - minDist)
               trade.PositionModify(ticket, currSL, tp);
         }
      }
   }

   double ComputeLayerLot(const ZSXGilinganParams &p, const int layerIdx)
   {
      double base = MathMax(0.01, p.baseLot);
      double mult = MathMax(1.0, MathMin(3.0, p.lotMultiplier));
      double raw  = base * MathPow(mult, (double)layerIdx);
      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;
      return ZSX_NormalizeLotsNearest(m_symbol, raw);
   }

public:
   CModGilingan()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_buyCooldownUntil(0), m_sellCooldownUntil(0), m_failCooldownUntil(0) {}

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

   void OnTick(CTrade &trade,
               const ZSXGilinganParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      ZSXGilingSide buyS, sellS;
      ScanSides(buyS, sellS);

      datetime now   = TimeCurrent();
      int      cdSec = MathMax(0, p.cooldownSec);

      // 1. CUT LOSS PER SISI (tutup sisi minus saja, sisi lawan tetap menggiling!)
      if(p.sideCutLossMoney > 0.0)
      {
         if(buyS.count > 0 && buyS.totalPL <= -p.sideCutLossMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + MathMax(10, cdSec);
            PrintFormat("[ZS-X GILINGAN] CUT SISI BUY! %d layer ditutup (%.2f <= -%.2f). SELL tetap jalan.",
                        cls, buyS.totalPL, p.sideCutLossMoney);
            ScanSides(buyS, sellS);
         }
         if(sellS.count > 0 && sellS.totalPL <= -p.sideCutLossMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + MathMax(10, cdSec);
            PrintFormat("[ZS-X GILINGAN] CUT SISI SELL! %d layer ditutup (%.2f <= -%.2f). BUY tetap jalan.",
                        cls, sellS.totalPL, p.sideCutLossMoney);
            ScanSides(buyS, sellS);
         }
      }

      // 2. BASKET TP PER SISI (saat >= 2 layer & net profit tercapai -> tutup serentak)
      if(p.basketTpMoney > 0.0)
      {
         if(buyS.count >= 2 && buyS.totalPL >= p.basketTpMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + cdSec;
            PrintFormat("[ZS-X GILINGAN] BASKET BUY TP! %d layer ditutup (+%.2f >= +%.2f).",
                        cls, buyS.totalPL, p.basketTpMoney);
            ScanSides(buyS, sellS);
         }
         if(sellS.count >= 2 && sellS.totalPL >= p.basketTpMoney)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + cdSec;
            PrintFormat("[ZS-X GILINGAN] BASKET SELL TP! %d layer ditutup (+%.2f >= +%.2f).",
                        cls, sellS.totalPL, p.basketTpMoney);
            ScanSides(buyS, sellS);
         }
      }

      double minDist = ZSX_MinStopDistance(m_symbol);
      double tpDist  = MathMax(minDist, ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.tpPips)));
      EnsureSingleTp(trade, tpDist);

      if(manageOnly || !spreadOk || now < m_failCooldownUntil)
         return;

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      bool allowBuyL1  = true;
      bool allowSellL1 = true;
      if(!p.dualSide)
      {
         if(!EnsureEmaHandle()) return;
         double emaBuf[1];
         if(CopyBuffer(m_emaHandle, 0, 0, 1, emaBuf) < 1) return;
         double mid = (bid + ask) * 0.5;
         allowBuyL1  = (mid > emaBuf[0] && sellS.count == 0);
         allowSellL1 = (mid < emaBuf[0] && buyS.count == 0);
      }

      double stepDist  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.stepPips));
      int    maxLayers = MathMax(1, MathMin(30, p.maxLayersPerSide));

      // 3. GILING BUY (Entry instan / Averaging turun tiap stepPips)
      if(now >= m_buyCooldownUntil)
      {
         if(buyS.count == 0 && allowBuyL1)
         {
            double lot = ComputeLayerLot(p, 0);
            double tp  = ZSX_NormalizePrice(m_symbol, ask + tpDist);
            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, tp, "ZSX-GIL-B1"))
               m_failCooldownUntil = now + 5;
         }
         else if(buyS.count > 0 && buyS.count < maxLayers && ask <= buyS.lowestOpen - stepDist)
         {
            double lot = ComputeLayerLot(p, buyS.count);
            double tp  = ZSX_NormalizePrice(m_symbol, ask + tpDist);
            string cmt = StringFormat("ZSX-GIL-B%d", buyS.count + 1);
            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, tp, cmt))
               m_failCooldownUntil = now + 5;
         }
      }

      // 4. GILING SELL (Entry instan / Averaging naik tiap stepPips)
      if(now >= m_sellCooldownUntil)
      {
         if(sellS.count == 0 && allowSellL1)
         {
            double lot = ComputeLayerLot(p, 0);
            double tp  = ZSX_NormalizePrice(m_symbol, bid - tpDist);
            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, tp, "ZSX-GIL-S1"))
               m_failCooldownUntil = now + 5;
         }
         else if(sellS.count > 0 && sellS.count < maxLayers && bid >= sellS.highestOpen + stepDist)
         {
            double lot = ComputeLayerLot(p, sellS.count);
            double tp  = ZSX_NormalizePrice(m_symbol, bid - tpDist);
            string cmt = StringFormat("ZSX-GIL-S%d", sellS.count + 1);
            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, tp, cmt))
               m_failCooldownUntil = now + 5;
         }
      }
   }
};

#endif
