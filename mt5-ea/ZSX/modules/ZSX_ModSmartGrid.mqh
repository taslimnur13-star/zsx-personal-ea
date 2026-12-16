//+------------------------------------------------------------------+
//|                                            ZSX_ModSmartGrid.mqh  |
//|  Modul 03: Smart Grid Basket v1.70                               |
//|  1. Multiplier 1.35 & Grid Step 13 Pips (kurva lot halus:        |
//|     0.01, 0.01, 0.02, 0.02, 0.03, 0.04)                          |
//|  2. Basket Close by Money / Equity (+5.0 USC per keranjang)      |
//|     tutup serentak semua tiket keranjang tanpa tiket tertinggal  |
//|  3. Auto-Compounding Konservatif (lot awal dijaga 0.01 - 0.02    |
//|     agar ketahanan pip >350 pips, tidak ikut dikali 11x)         |
//|  4. Filter Spread Maksimal mencegah buka layer saat rollover/news|
//+------------------------------------------------------------------+
#ifndef __ZSX_MODSMARTGRID_MQH__
#define __ZSX_MODSMARTGRID_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXBasketInfo
{
   int    count;
   double totalLots;
   double totalPL;
   double lowestOpen;
   double highestOpen;
};

class CModSmartGrid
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
         m_emaHandle = iMA(m_symbol, PERIOD_M5, 50, 0, MODE_EMA, PRICE_CLOSE);
      return (m_emaHandle != INVALID_HANDLE);
   }

   void ResetBasket(ZSXBasketInfo &b)
   {
      b.count       = 0;
      b.totalLots   = 0.0;
      b.totalPL     = 0.0;
      b.lowestOpen  = 0.0;
      b.highestOpen = 0.0;
   }

   void ScanBaskets(ZSXBasketInfo &buyB, ZSXBasketInfo &sellB)
   {
      ResetBasket(buyB);
      ResetBasket(sellB);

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
            if(buyB.count == 0)
            {
               buyB.lowestOpen  = openPx;
               buyB.highestOpen = openPx;
            }
            else
            {
               if(openPx < buyB.lowestOpen)  buyB.lowestOpen  = openPx;
               if(openPx > buyB.highestOpen) buyB.highestOpen = openPx;
            }
            buyB.count++;
            buyB.totalLots += vol;
            buyB.totalPL   += pl;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(sellB.count == 0)
            {
               sellB.lowestOpen  = openPx;
               sellB.highestOpen = openPx;
            }
            else
            {
               if(openPx < sellB.lowestOpen)  sellB.lowestOpen  = openPx;
               if(openPx > sellB.highestOpen) sellB.highestOpen = openPx;
            }
            sellB.count++;
            sellB.totalLots += vol;
            sellB.totalPL   += pl;
         }
      }
   }

   int CountSidePositions(const ENUM_POSITION_TYPE side)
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

   // Tutup seluruh posisi satu keranjang dengan retry agar tidak ada tiket tertinggal saat spread melebar
   int CloseBasketGuaranteed(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int totalClosed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         totalClosed += ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         if(CountSidePositions(side) == 0)
            break;
      }
      return totalClosed;
   }

   // Auto-Compounding Konservatif: jaga lot awal di 0.01 - 0.02 (tidak dikali 11x saat saldo naik)
   double ComputeStartLot(const ZSXSmartGridParams &p)
   {
      double lot = MathMax(0.01, p.baseLot);
      if(p.autoCompoundEnabled && p.balancePerStepUSC > 0.0)
      {
         double bal   = AccountInfoDouble(ACCOUNT_BALANCE);
         int    steps = (int)MathFloor(bal / p.balancePerStepUSC);
         if(steps > 0)
            lot = p.baseLot + (double)steps * 0.01;
      }
      if(p.maxStartLot > 0.0 && lot > p.maxStartLot)
         lot = p.maxStartLot;

      return ZSX_NormalizeLotsNearest(m_symbol, lot);
   }

   // Kurva lot halus (default 1.35x dari 0.01 -> 0.01, 0.01, 0.02, 0.02, 0.03, 0.04)
   double ComputeLayerLot(const ZSXSmartGridParams &p, const double startLot, const int layerIndex)
   {
      double mult = MathMax(1.0, MathMin(3.0, p.lotMultiplier));
      double raw  = startLot * MathPow(mult, (double)layerIndex);
      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;
      return ZSX_NormalizeLotsNearest(m_symbol, raw);
   }

public:
   CModSmartGrid()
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

   // Cek apakah spread saat ini lolos filter khusus Smart Grid
   bool IsSpreadAllowed(const ZSXSmartGridParams &p)
   {
      if(p.maxSpreadPoints <= 0.0) return true;
      return (ZSX_CurrentSpreadPoints(m_symbol) <= p.maxSpreadPoints);
   }

   void OnTick(CTrade &trade,
               const ZSXSmartGridParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      ZSXBasketInfo buyB, sellB;
      ScanBaskets(buyB, sellB);

      datetime now   = TimeCurrent();
      int      cdSec = MathMax(0, p.cooldownSec);

      // 1. BASKET CLOSE BY MONEY / EQUITY (Prioritas utama — tetap jalan meski spread melebar / Mode Aman)
      double targetMoney = MathMax(0.10, p.basketTargetUSC);

      if(buyB.count > 0 && buyB.totalPL >= targetMoney)
      {
         int closed = CloseBasketGuaranteed(trade, POSITION_TYPE_BUY);
         m_buyCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X Smart Grid] BASKET BUY TP MONEY! %d layer ditutup serentak | Net +%.2f >= +%.2f",
                     closed, buyB.totalPL, targetMoney);
         ScanBaskets(buyB, sellB);
      }

      if(sellB.count > 0 && sellB.totalPL >= targetMoney)
      {
         int closed = CloseBasketGuaranteed(trade, POSITION_TYPE_SELL);
         m_sellCooldownUntil = now + cdSec;
         PrintFormat("[ZS-X Smart Grid] BASKET SELL TP MONEY! %d layer ditutup serentak | Net +%.2f >= +%.2f",
                     closed, sellB.totalPL, targetMoney);
         ScanBaskets(buyB, sellB);
      }

      // 2. OPSIONAL: Cut Loss per Keranjang berbasis uang (jika diaktifkan > 0)
      if(p.basketCutLossUSC > 0.0)
      {
         if(buyB.count > 0 && buyB.totalPL <= -p.basketCutLossUSC)
         {
            int closed = CloseBasketGuaranteed(trade, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + MathMax(5, cdSec);
            PrintFormat("[ZS-X Smart Grid] CUT LOSS BASKET BUY! %d layer ditutup | Floating %.2f <= -%.2f",
                        closed, buyB.totalPL, p.basketCutLossUSC);
            ScanBaskets(buyB, sellB);
         }
         if(sellB.count > 0 && sellB.totalPL <= -p.basketCutLossUSC)
         {
            int closed = CloseBasketGuaranteed(trade, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + MathMax(5, cdSec);
            PrintFormat("[ZS-X Smart Grid] CUT LOSS BASKET SELL! %d layer ditutup | Floating %.2f <= -%.2f",
                        closed, sellB.totalPL, p.basketCutLossUSC);
            ScanBaskets(buyB, sellB);
         }
      }

      // 3. Jika Mode Aman / Graceful Switch -> tidak buka layer baru, hanya tunggu Basket Close
      if(manageOnly)
         return;

      // 4. FILTER SPREAD MAKSIMAL (Cegah buka layer baru saat spread rollover / rilis berita)
      if(!spreadOk || !IsSpreadAllowed(p))
         return;

      if(now < m_failCooldownUntil)
         return;

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      // Tentukan izin arah awal bila mode Single-Side (dualSideEnabled == false)
      bool allowNewBuy  = true;
      bool allowNewSell = true;
      if(!p.dualSideEnabled)
      {
         if(!EnsureEmaHandle()) return;
         double emaBuf[1];
         if(CopyBuffer(m_emaHandle, 0, 0, 1, emaBuf) < 1) return;
         double mid = (bid + ask) * 0.5;
         allowNewBuy  = (mid > emaBuf[0] && sellB.count == 0);
         allowNewSell = (mid < emaBuf[0] && buyB.count == 0);
      }

      double startLot  = ComputeStartLot(p);
      double gridStep  = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.gridStepPips));
      int    maxLayers = MathMax(1, MathMin(30, p.maxLayersPerSide));

      // 5. KERANJANG BUY (Buka Layer 1 atau Averaging tiap Grid Step 13 Pips)
      if(now >= m_buyCooldownUntil)
      {
         if(buyB.count == 0 && allowNewBuy)
         {
            double lot = ComputeLayerLot(p, startLot, 0);
            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-SG-B1"))
               m_failCooldownUntil = now + 5;
         }
         else if(buyB.count > 0 && buyB.count < maxLayers && ask <= buyB.lowestOpen - gridStep)
         {
            double lot = ComputeLayerLot(p, startLot, buyB.count);
            string cmt = StringFormat("ZSX-SG-B%d", buyB.count + 1);
            if(!trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, cmt))
               m_failCooldownUntil = now + 5;
         }
      }

      // 6. KERANJANG SELL (Buka Layer 1 atau Averaging tiap Grid Step 13 Pips)
      if(now >= m_sellCooldownUntil)
      {
         if(sellB.count == 0 && allowNewSell)
         {
            double lot = ComputeLayerLot(p, startLot, 0);
            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-SG-S1"))
               m_failCooldownUntil = now + 5;
         }
         else if(sellB.count > 0 && sellB.count < maxLayers && bid >= sellB.highestOpen + gridStep)
         {
            double lot = ComputeLayerLot(p, startLot, sellB.count);
            string cmt = StringFormat("ZSX-SG-S%d", sellB.count + 1);
            if(!trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, cmt))
               m_failCooldownUntil = now + 5;
         }
      }
   }
};

#endif
