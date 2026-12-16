//+------------------------------------------------------------------+
//|                                           ZSX_ModEmaScalper.mqh  |
//|  Modul 02: EMA Scalper (1 EMA + TP 2 Pips + Re-Entry + Cut Loss) |
//|  - Sinyal 1 EMA: Harga > EMA -> BUY, Harga < EMA -> SELL         |
//|  - Setiap posisi langsung pasang TP 2 pips (bisa diatur)         |
//|  - Begitu kena TP langsung buka posisi baru searah EMA           |
//|  - Jika nyangkut, tambah layer tiap jarak X pips / balik EMA     |
//|  - Jika total floating loss mencapai -1000 -> CLOSE ALL otomatis |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODEMASCALPER_MQH__
#define __ZSX_MODEMASCALPER_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModEmaScalper
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedEmaPeriod;
   datetime        m_cooldownUntil;
   datetime        m_failCooldownUntil;

   void ReleaseHandle()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXEmaScalpParams &p)
   {
      ENUM_TIMEFRAMES tf   = MinutesToTimeframe(p.timeframeMinutes);
      int             emaP = MathMax(2, p.emaPeriod);

      if(m_emaHandle == INVALID_HANDLE || tf != m_cachedTF || emaP != m_cachedEmaPeriod)
      {
         ReleaseHandle();
         m_emaHandle       = iMA(m_symbol, tf, emaP, 0, MODE_EMA, PRICE_CLOSE);
         m_cachedTF        = tf;
         m_cachedEmaPeriod = emaP;
      }

      return (m_emaHandle != INVALID_HANDLE);
   }

   // Pastikan setiap posisi punya TP (hard broker TP + virtual TP fallback bila stops level lebar)
   void ManageTakeProfits(CTrade &trade, const ZSXEmaScalpParams &p)
   {
      double tpDist = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.tpPips));
      if(tpDist <= 0.0) return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      int total = PositionsTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             currSL = PositionGetDouble(POSITION_SL);
         double             currTP = PositionGetDouble(POSITION_TP);

         if(ptype == POSITION_TYPE_BUY)
         {
            // Fallback virtual TP bila broker tidak mengizinkan TP dekat (currTP == 0)
            if(currTP == 0.0 && (bid - openPx) >= tpDist)
            {
               trade.PositionClose(ticket);
               continue;
            }
            if(currTP == 0.0)
            {
               double newTP = ZSX_NormalizePrice(m_symbol, openPx + tpDist);
               if(newTP >= ask + minDist)
                  trade.PositionModify(ticket, currSL, newTP);
            }
            else if((bid - openPx) >= tpDist + 5.0 * pt)
            {
               // Pengaman tambahan bila TP broker sempat terlewat slippage
               trade.PositionClose(ticket);
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(currTP == 0.0 && (openPx - ask) >= tpDist)
            {
               trade.PositionClose(ticket);
               continue;
            }
            if(currTP == 0.0)
            {
               double newTP = ZSX_NormalizePrice(m_symbol, openPx - tpDist);
               if(newTP <= bid - minDist)
                  trade.PositionModify(ticket, currSL, newTP);
            }
            else if((openPx - ask) >= tpDist + 5.0 * pt)
            {
               trade.PositionClose(ticket);
            }
         }
      }
   }

   void ScanSideExtremes(int &buyCount, double &lowestBuyOpen,
                         int &sellCount, double &highestSellOpen)
   {
      buyCount        = 0;
      sellCount       = 0;
      lowestBuyOpen   = 0.0;
      highestSellOpen = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);

         if(ptype == POSITION_TYPE_BUY)
         {
            if(buyCount == 0 || openPx < lowestBuyOpen)
               lowestBuyOpen = openPx;
            buyCount++;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(sellCount == 0 || openPx > highestSellOpen)
               highestSellOpen = openPx;
            sellCount++;
         }
      }
   }

public:
   CModEmaScalper()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M1), m_cachedEmaPeriod(0),
        m_cooldownUntil(0), m_failCooldownUntil(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_cooldownUntil     = 0;
      m_failCooldownUntil = 0;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   void OnTick(CTrade &trade,
               const ZSXEmaScalpParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      int    bCnt = 0, sCnt = 0, pCnt = 0;
      double bLots = 0.0, sLots = 0.0, fltPL = 0.0;
      ZSX_CountExposure(m_symbol, m_magic, bCnt, sCnt, bLots, sLots, fltPL, pCnt);
      int openPos = bCnt + sCnt;

      // 1. PRIORITAS UTAMA: Cut Loss jika total floating loss menyentuh batas (default -1000)
      if(p.maxFloatingLoss > 0.0 && openPos > 0 && fltPL <= -p.maxFloatingLoss)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         int closed = ZSX_CloseAllPositions(trade, m_symbol, m_magic);
         m_cooldownUntil = TimeCurrent() + MathMax(1, p.cooldownSec);
         PrintFormat("[ZS-X EMA Scalper] CUT LOSS! Floating %.2f <= -%.2f -> %d posisi ditutup otomatis. Cooldown %ds.",
                     fltPL, p.maxFloatingLoss, closed, MathMax(1, p.cooldownSec));
         return;
      }

      // 2. Kawal TP 2 pips pada semua posisi terbuka (tetap aktif saat Mode Aman & Graceful Switch)
      ManageTakeProfits(trade, p);

      if(manageOnly || !spreadOk)
         return;

      datetime now = TimeCurrent();
      if(now < m_cooldownUntil || now < m_failCooldownUntil)
         return;

      if(!EnsureHandle(p))
         return;

      double emaBuf[1];
      if(CopyBuffer(m_emaHandle, 0, 0, 1, emaBuf) < 1)
         return;

      double ema0 = emaBuf[0];
      double bid  = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask  = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0 || ema0 <= 0.0)
         return;

      double mid        = (bid + ask) * 0.5;
      bool   buySignal  = (mid > ema0);
      bool   sellSignal = (mid < ema0);
      if(!buySignal && !sellSignal)
         return;

      int    buyCount = 0, sellCount = 0;
      double lowestBuyOpen = 0.0, highestSellOpen = 0.0;
      ScanSideExtremes(buyCount, lowestBuyOpen, sellCount, highestSellOpen);

      double minDist   = ZSX_MinStopDistance(m_symbol);
      double tpDist    = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.tpPips));
      double layerStep = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.layerStepPips));
      double lot       = ZSX_NormalizeLots(m_symbol, p.baseLot);
      int    maxPerSide = MathMax(1, MathMin(50, p.maxOpenPerSide));

      // 3. Entry BUY bila harga di atas EMA:
      //    - buyCount == 0 -> langsung entry (termasuk seketika setelah kena TP 2 pips)
      //    - buyCount > 0  -> tambah layer bila harga turun sejauh layerStepPips dari layer terbawah
      if(buySignal)
      {
         bool canOpenBuy = (buyCount == 0) ||
                           (buyCount < maxPerSide && ask <= lowestBuyOpen - layerStep);
         if(canOpenBuy)
         {
            double tp = ZSX_NormalizePrice(m_symbol, ask + tpDist);
            if(tp < ask + minDist) tp = 0.0; // Fallback ke virtual TP di ManageTakeProfits

            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, tp, "ZSX-EMA-B"))
               m_failCooldownUntil = now + 5;
         }
      }
      // 4. Entry SELL bila harga di bawah EMA:
      //    - sellCount == 0 -> langsung entry (termasuk seketika setelah kena TP 2 pips)
      //    - sellCount > 0  -> tambah layer bila harga naik sejauh layerStepPips dari layer tertinggi
      else if(sellSignal)
      {
         bool canOpenSell = (sellCount == 0) ||
                            (sellCount < maxPerSide && bid >= highestSellOpen + layerStep);
         if(canOpenSell)
         {
            double tp = ZSX_NormalizePrice(m_symbol, bid - tpDist);
            if(tp > bid - minDist) tp = 0.0; // Fallback ke virtual TP di ManageTakeProfits

            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, tp, "ZSX-EMA-S"))
               m_failCooldownUntil = now + 5;
         }
      }
   }
};

#endif
