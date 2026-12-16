//+------------------------------------------------------------------+
//|                                           ZSX_ModEmaScalper.mqh  |
//|  Modul 02: EMA Scalper v1.70                                     |
//|  - Sinyal 1 EMA: Harga > EMA -> BUY, Harga < EMA -> SELL         |
//|  - 1 Layer: TP 2 pips langsung buka lagi searah EMA              |
//|  - 2 Layer: Basket Exit per sisi (TP rata-rata + net profit)     |
//|  - >=3 Layer: TP 10 pips diukur dari entry Layer ke-3 (semua     |
//|    layer sisi tsb diselaraskan ke target TP Layer 3)             |
//|  - Profit Total >= +10000 -> langsung tutup semua posisi         |
//|  - Rugi Total <= -1000 -> langsung tutup semua posisi            |
//|  - Entry Terjauh/Terbawah <= -100 -> tutup semua posisi sisi tsb |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODEMASCALPER_MQH__
#define __ZSX_MODEMASCALPER_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXSideStats
{
   int    count;
   double totalLots;
   double weightedPriceSum;
   double totalPL;
   double lowestOpen;
   double highestOpen;
   double worstSinglePL;
   double edgeEntryPL; // SELL: PL entry paling bawah | BUY: PL entry paling atas
   double layer3Open;  // Harga entry posisi ke-3 (berdasarkan urutan buka paling awal)
};

class CModEmaScalper
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedEmaPeriod;
   datetime        m_buyCooldownUntil;
   datetime        m_sellCooldownUntil;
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

   void ResetSideStats(ZSXSideStats &st)
   {
      st.count            = 0;
      st.totalLots        = 0.0;
      st.weightedPriceSum = 0.0;
      st.totalPL          = 0.0;
      st.lowestOpen       = 0.0;
      st.highestOpen      = 0.0;
      st.worstSinglePL    = 0.0;
      st.edgeEntryPL      = 0.0;
      st.layer3Open       = 0.0;
   }

   // Temukan harga open posisi ke-3 (berdasarkan urutan waktu buka paling awal) pada sisi tertentu
   double FindLayer3OpenPrice(const ENUM_POSITION_TYPE side)
   {
      long   times[];
      double prices[];
      int    n = 0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         ArrayResize(times,  n + 1);
         ArrayResize(prices, n + 1);
         times[n]  = PositionGetInteger(POSITION_TIME_MSC);
         prices[n] = PositionGetDouble(POSITION_PRICE_OPEN);
         n++;
      }

      if(n < 3) return 0.0;

      // Insertion sort berdasarkan waktu buka (oldest -> newest)
      for(int i = 1; i < n; i++)
      {
         long   keyT = times[i];
         double keyP = prices[i];
         int    j    = i - 1;
         while(j >= 0 && times[j] > keyT)
         {
            times[j + 1]  = times[j];
            prices[j + 1] = prices[j];
            j--;
         }
         times[j + 1]  = keyT;
         prices[j + 1] = keyP;
      }

      return prices[2]; // Indeks 2 = Layer ke-3
   }

   void CollectSideStats(ZSXSideStats &buySt, ZSXSideStats &sellSt)
   {
      ResetSideStats(buySt);
      ResetSideStats(sellSt);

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
            if(buySt.count == 0)
            {
               buySt.lowestOpen    = openPx;
               buySt.highestOpen   = openPx;
               buySt.worstSinglePL = pl;
               buySt.edgeEntryPL   = pl;
            }
            else
            {
               if(openPx < buySt.lowestOpen)
                  buySt.lowestOpen = openPx;
               if(openPx > buySt.highestOpen)
               {
                  buySt.highestOpen = openPx;
                  buySt.edgeEntryPL = pl;
               }
               if(pl < buySt.worstSinglePL)
                  buySt.worstSinglePL = pl;
            }
            buySt.count++;
            buySt.totalLots        += vol;
            buySt.weightedPriceSum += openPx * vol;
            buySt.totalPL          += pl;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(sellSt.count == 0)
            {
               sellSt.lowestOpen    = openPx;
               sellSt.highestOpen   = openPx;
               sellSt.worstSinglePL = pl;
               sellSt.edgeEntryPL   = pl;
            }
            else
            {
               if(openPx < sellSt.lowestOpen)
               {
                  sellSt.lowestOpen  = openPx;
                  sellSt.edgeEntryPL = pl;
               }
               if(openPx > sellSt.highestOpen)
                  sellSt.highestOpen = openPx;
               if(pl < sellSt.worstSinglePL)
                  sellSt.worstSinglePL = pl;
            }
            sellSt.count++;
            sellSt.totalLots        += vol;
            sellSt.weightedPriceSum += openPx * vol;
            sellSt.totalPL          += pl;
         }
      }

      if(buySt.count >= 3)
         buySt.layer3Open = FindLayer3OpenPrice(POSITION_TYPE_BUY);
      if(sellSt.count >= 3)
         sellSt.layer3Open = FindLayer3OpenPrice(POSITION_TYPE_SELL);
   }

   // Sinkronkan TP sisi tertentu:
   // - >= 3 Layer & layer3TpPips > 0 -> TP serentak di entry Layer ke-3 +/- layer3TpPips (default 10 pips)
   // - 2 Layer & Basket Exit ON      -> TP serentak di rata-rata tertimbang +/- tpPips
   // - Single Layer (atau OFF)       -> TP normal 2 pips per posisi
   void ManageSideTakeProfits(CTrade &trade,
                              const ENUM_POSITION_TYPE side,
                              const ZSXSideStats &st,
                              const ZSXEmaScalpParams &p)
   {
      if(st.count == 0) return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      // Mode A: >= 3 layer terbuka -> TP 10 pips diukur dari entry Layer ke-3
      if(st.count >= 3 && p.layer3TpPips > 0.0 && st.layer3Open > 0.0)
      {
         double l3Dist = ZSX_PipsToPrice(m_symbol, p.layer3TpPips);
         double l3TP   = (side == POSITION_TYPE_BUY)
                         ? ZSX_NormalizePrice(m_symbol, st.layer3Open + l3Dist)
                         : ZSX_NormalizePrice(m_symbol, st.layer3Open - l3Dist);

         // Jika harga sudah menyentuh/melewati target TP Layer ke-3 -> tutup serentak semua layer sisi ini
         if((side == POSITION_TYPE_BUY  && bid >= l3TP) ||
            (side == POSITION_TYPE_SELL && ask <= l3TP))
         {
            int closed = ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
            PrintFormat("[ZS-X EMA Scalper] TP LAYER-3 TERCAPAI (%s)! %d layer ditutup serentak di %s (Net %.2f).",
                        (side == POSITION_TYPE_BUY ? "BUY" : "SELL"), closed,
                        DoubleToString(l3TP, (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS)), st.totalPL);
            return;
         }

         int total = PositionsTotal();
         for(int i = total - 1; i >= 0; i--)
         {
            ulong ticket = PositionGetTicket(i);
            if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
            if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
            if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
            if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

            double currSL = PositionGetDouble(POSITION_SL);
            double currTP = PositionGetDouble(POSITION_TP);

            if(side == POSITION_TYPE_BUY)
            {
               if(l3TP >= ask + minDist && MathAbs(currTP - l3TP) > 5.0 * pt)
                  trade.PositionModify(ticket, currSL, l3TP);
            }
            else
            {
               if(l3TP <= bid - minDist && MathAbs(currTP - l3TP) > 5.0 * pt)
                  trade.PositionModify(ticket, currSL, l3TP);
            }
         }
         return;
      }

      // Mode B: 2 layer (Basket Exit) atau Single layer (TP 2 pips)
      double tpDist = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.tpPips));
      if(tpDist <= 0.0) return;

      bool   useBasketTP = (p.basketExitEnabled && st.count >= 2 && st.totalLots > 0.0);
      double basketAvg   = useBasketTP ? (st.weightedPriceSum / st.totalLots) : 0.0;
      double basketTP    = 0.0;
      if(useBasketTP)
      {
         basketTP = (side == POSITION_TYPE_BUY)
                    ? ZSX_NormalizePrice(m_symbol, basketAvg + tpDist)
                    : ZSX_NormalizePrice(m_symbol, basketAvg - tpDist);
      }

      int total = PositionsTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);

         if(useBasketTP)
         {
            if(side == POSITION_TYPE_BUY)
            {
               if(basketTP >= ask + minDist && MathAbs(currTP - basketTP) > 5.0 * pt)
                  trade.PositionModify(ticket, currSL, basketTP);
            }
            else
            {
               if(basketTP <= bid - minDist && MathAbs(currTP - basketTP) > 5.0 * pt)
                  trade.PositionModify(ticket, currSL, basketTP);
            }
         }
         else
         {
            if(side == POSITION_TYPE_BUY)
            {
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
                  trade.PositionClose(ticket);
               }
            }
            else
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
   }

public:
   CModEmaScalper()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M1), m_cachedEmaPeriod(0),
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
               const ZSXEmaScalpParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      ZSXSideStats buySt, sellSt;
      CollectSideStats(buySt, sellSt);

      int      openPos = buySt.count + sellSt.count;
      double   totalPL = buySt.totalPL + sellSt.totalPL;
      datetime now     = TimeCurrent();
      int      cdSec   = MathMax(1, p.cooldownSec);

      // 1A. TARGET PROFIT TOTAL (default +10.000) -> LANGSUNG TUTUP SEMUA POSISI
      if(p.maxFloatingProfit > 0.0 && openPos > 0 && totalPL >= p.maxFloatingProfit)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         int closed = ZSX_CloseAllPositions(trade, m_symbol, m_magic);
         m_buyCooldownUntil  = now + cdSec;
         m_sellCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X EMA Scalper] TAKE PROFIT TOTAL! Floating +%.2f >= +%.2f -> Semua %d posisi ditutup. Cooldown %ds.",
                     totalPL, p.maxFloatingProfit, closed, cdSec);
         return;
      }

      // 1B. CUT LOSS TOTAL (default -1.000) -> LANGSUNG TUTUP SEMUA POSISI
      if(p.maxFloatingLoss > 0.0 && openPos > 0 && totalPL <= -p.maxFloatingLoss)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         int closed = ZSX_CloseAllPositions(trade, m_symbol, m_magic);
         m_buyCooldownUntil  = now + cdSec;
         m_sellCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X EMA Scalper] CUT LOSS TOTAL! Floating %.2f <= -%.2f -> Semua %d posisi ditutup. Cooldown %ds.",
                     totalPL, p.maxFloatingLoss, closed, cdSec);
         return;
      }

      // 2. CUT LOSS PER SISI (default -100):
      //    - Jika posisi SELL paling bawah / terburuk minus <= -100 -> tutup SEMUA SELL saja (BUY tetap jalan)
      //    - Jika posisi BUY paling atas / terburuk minus <= -100 -> tutup SEMUA BUY saja (SELL tetap jalan)
      bool sideChanged = false;
      if(p.maxSingleLoss > 0.0)
      {
         if(sellSt.count > 0 && MathMin(sellSt.edgeEntryPL, sellSt.worstSinglePL) <= -p.maxSingleLoss)
         {
            int closedSell = ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + cdSec;
            sideChanged = true;
            PrintFormat("[ZS-X EMA Scalper] CUT SISI SELL! Entry terbawah %.2f (terburuk %.2f) <= -%.2f -> %d posisi SELL ditutup (BUY tetap jalan).",
                        sellSt.edgeEntryPL, sellSt.worstSinglePL, p.maxSingleLoss, closedSell);
         }

         if(buySt.count > 0 && MathMin(buySt.edgeEntryPL, buySt.worstSinglePL) <= -p.maxSingleLoss)
         {
            int closedBuy = ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + cdSec;
            sideChanged = true;
            PrintFormat("[ZS-X EMA Scalper] CUT SISI BUY! Entry teratas %.2f (terburuk %.2f) <= -%.2f -> %d posisi BUY ditutup (SELL tetap jalan).",
                        buySt.edgeEntryPL, buySt.worstSinglePL, p.maxSingleLoss, closedBuy);
         }
      }

      if(sideChanged)
         CollectSideStats(buySt, sellSt);

      // 3. BASKET EXIT PER SISI (khusus saat 2 layer, atau jika layer3TpPips == 0 untuk >=2 layer)
      if(p.basketExitEnabled)
      {
         double targetNet    = MathMax(0.05, p.basketProfitUSC);
         bool   basketClosed = false;

         bool sellUseBasket = (sellSt.count == 2 || (sellSt.count >= 2 && p.layer3TpPips <= 0.0));
         if(sellUseBasket && sellSt.totalPL >= targetNet)
         {
            int closedSell = ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_SELL);
            basketClosed = true;
            PrintFormat("[ZS-X EMA Scalper] BASKET EXIT SELL! %d layer ditutup serentak (Net +%.2f >= +%.2f).",
                        closedSell, sellSt.totalPL, targetNet);
         }

         bool buyUseBasket = (buySt.count == 2 || (buySt.count >= 2 && p.layer3TpPips <= 0.0));
         if(buyUseBasket && buySt.totalPL >= targetNet)
         {
            int closedBuy = ZSX_CloseSidePositions(trade, m_symbol, m_magic, POSITION_TYPE_BUY);
            basketClosed = true;
            PrintFormat("[ZS-X EMA Scalper] BASKET EXIT BUY! %d layer ditutup serentak (Net +%.2f >= +%.2f).",
                        closedBuy, buySt.totalPL, targetNet);
         }

         if(basketClosed)
            CollectSideStats(buySt, sellSt);
      }

      // 4. Kawal TP (1 layer = 2p, 2 layer = Basket TP, >=3 layer = TP 10 pips dari entry Layer ke-3)
      ManageSideTakeProfits(trade, POSITION_TYPE_BUY,  buySt,  p);
      ManageSideTakeProfits(trade, POSITION_TYPE_SELL, sellSt, p);

      if(manageOnly || !spreadOk)
         return;

      if(now < m_failCooldownUntil)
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

      double minDist    = ZSX_MinStopDistance(m_symbol);
      double tpDist     = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.tpPips));
      double layerStep  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.layerStepPips));
      double lot        = ZSX_NormalizeLots(m_symbol, p.baseLot);
      int    maxPerSide = MathMax(1, MathMin(50, p.maxOpenPerSide));

      // 5. Entry BUY bila harga di atas EMA
      if(buySignal && now >= m_buyCooldownUntil)
      {
         bool canOpenBuy = (buySt.count == 0) ||
                           (buySt.count < maxPerSide && ask <= buySt.lowestOpen - layerStep);
         if(canOpenBuy)
         {
            double tp = ZSX_NormalizePrice(m_symbol, ask + tpDist);
            if(tp < ask + minDist) tp = 0.0;

            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, tp, "ZSX-EMA-B"))
               m_failCooldownUntil = now + 5;
         }
      }
      // 6. Entry SELL bila harga di bawah EMA
      else if(sellSignal && now >= m_sellCooldownUntil)
      {
         bool canOpenSell = (sellSt.count == 0) ||
                            (sellSt.count < maxPerSide && bid >= sellSt.highestOpen + layerStep);
         if(canOpenSell)
         {
            double tp = ZSX_NormalizePrice(m_symbol, bid - tpDist);
            if(tp > bid - minDist) tp = 0.0;

            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, tp, "ZSX-EMA-S"))
               m_failCooldownUntil = now + 5;
         }
      }
   }
};

#endif
