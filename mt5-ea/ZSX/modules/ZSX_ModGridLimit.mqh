//+------------------------------------------------------------------+
//|                                            ZSX_ModGridLimit.mqh  |
//|  Modul 04: Dual-Side Pending Limit Grid + Auto-Trim + SL/Basket  |
//|  - Antrean BUY LIMIT (bawah harga) & SELL LIMIT (atas harga)     |
//|  - Auto-Trim memangkas 1 layer terjauh memakai profit grid       |
//|  - Hard SL jauh per tiket di broker (opsional, 0 = OFF)          |
//|  - Cut Loss Per Sisi (USC): tutup sisi minus saja, lawan lanjut  |
//|  - Basket TP Per Sisi (USC): close serentak >=2 layer net profit |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODGRIDLIMIT_MQH__
#define __ZSX_MODGRIDLIMIT_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModGridLimit
{
private:
   string   m_symbol;
   long     m_magic;
   datetime m_lastGridCheck;
   datetime m_buyCooldownUntil;
   datetime m_sellCooldownUntil;
   double   m_lastLot;
   double   m_lastStep;
   double   m_lastTp;
   double   m_lastSl;

   bool HasLevelOrderOrPosition(ENUM_POSITION_TYPE side, double levelPrice, double tolerance)
   {
      int totalPos = PositionsTotal();
      for(int i = 0; i < totalPos; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         if(MathAbs(openPrice - levelPrice) <= tolerance)
            return true;
      }

      ENUM_ORDER_TYPE targetOrdType = (side == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
      int totalOrd = OrdersTotal();
      for(int i = 0; i < totalOrd; i++)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) != targetOrdType) continue;

         double ordPrice = OrderGetDouble(ORDER_PRICE_OPEN);
         if(MathAbs(ordPrice - levelPrice) <= tolerance)
            return true;
      }
      return false;
   }

   int CountSidePositions(ENUM_POSITION_TYPE side)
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

   void GetSideStats(ENUM_POSITION_TYPE side, int &cnt, double &totalPL)
   {
      cnt     = 0;
      totalPL = 0.0;
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         cnt++;
         totalPL += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      }
   }

   int DeleteSidePending(CTrade &trade, ENUM_POSITION_TYPE side)
   {
      ENUM_ORDER_TYPE targetType = (side == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_SELL_LIMIT;
      int deleted = 0;
      int total = OrdersTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) != targetType) continue;

         if(trade.OrderDelete(ticket))
            deleted++;
      }
      return deleted;
   }

   int CloseSideGuaranteed(CTrade &trade, ENUM_POSITION_TYPE side)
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

   // Hapus pending order yang sudah terlalu jauh dari harga aktif agar antrean selalu rapi
   void PruneDistantPending(CTrade &trade, double bid, double ask, double step, int levels)
   {
      double maxDist = (levels + 2.5) * step;
      int total = OrdersTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         double oprice = OrderGetDouble(ORDER_PRICE_OPEN);

         if(otype == ORDER_TYPE_BUY_LIMIT && (bid - oprice) > maxDist)
            trade.OrderDelete(ticket);
         else if(otype == ORDER_TYPE_SELL_LIMIT && (oprice - ask) > maxDist)
            trade.OrderDelete(ticket);
      }
   }

   // Pastikan setiap posisi terbuka memiliki TP dan (jika aktif) Hard SL
   void EnsureStops(CTrade &trade, double tpUSD, double slUSD)
   {
      if(tpUSD <= 0.0 && slUSD <= 0.0) return;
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

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double currSL    = PositionGetDouble(POSITION_SL);
         double currTP    = PositionGetDouble(POSITION_TP);
         double newSL     = currSL;
         double newTP     = currTP;
         bool   needMod   = false;

         if(ptype == POSITION_TYPE_BUY)
         {
            if(tpUSD > 0.0 && currTP == 0.0)
            {
               double calcTP = ZSX_NormalizePrice(m_symbol, openPrice + tpUSD);
               if(calcTP >= ask + minDist) { newTP = calcTP; needMod = true; }
            }
            if(slUSD > 0.0 && currSL == 0.0)
            {
               double calcSL = ZSX_NormalizePrice(m_symbol, openPrice - slUSD);
               if(calcSL > 0.0 && calcSL <= bid - minDist) { newSL = calcSL; needMod = true; }
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            if(tpUSD > 0.0 && currTP == 0.0)
            {
               double calcTP = ZSX_NormalizePrice(m_symbol, openPrice - tpUSD);
               if(calcTP > 0.0 && calcTP <= bid - minDist) { newTP = calcTP; needMod = true; }
            }
            if(slUSD > 0.0 && currSL == 0.0)
            {
               double calcSL = ZSX_NormalizePrice(m_symbol, openPrice + slUSD);
               if(calcSL >= ask + minDist) { newSL = calcSL; needMod = true; }
            }
         }

         if(needMod)
            trade.PositionModify(ticket, newSL, newTP);
      }
   }

   // Auto-Trim: gunakan akumulasi profit grid untuk memangkas 1 layer terjauh yang minus
   void RunAutoTrim(CTrade &trade, const ZSXGridLimitParams &p, double &trimProfitPool)
   {
      if(!p.autoTrimEnabled || trimProfitPool <= 0.0) return;

      int buyCount  = CountSidePositions(POSITION_TYPE_BUY);
      int sellCount = CountSidePositions(POSITION_TYPE_SELL);
      if(buyCount < p.autoTrimMinLayers && sellCount < p.autoTrimMinLayers)
         return;

      ulong  worstTicket = 0;
      double worstProfit = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         if(ptype == POSITION_TYPE_BUY && buyCount < p.autoTrimMinLayers) continue;
         if(ptype == POSITION_TYPE_SELL && sellCount < p.autoTrimMinLayers) continue;

         double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         if(pl < worstProfit)
         {
            worstProfit = pl;
            worstTicket = ticket;
         }
      }

      if(worstTicket > 0 && worstProfit < 0.0)
      {
         double needed = MathAbs(worstProfit) + MathMax(0.0, p.autoTrimBufferUSC);
         if(trimProfitPool >= needed)
         {
            if(trade.PositionClose(worstTicket))
            {
               trimProfitPool -= MathAbs(worstProfit);
               if(trimProfitPool < 0.0) trimProfitPool = 0.0;
               PrintFormat("[ZS-X Auto-Trim] Pangkas layer #%I64u (%.2f USC). Sisa pool: %.2f USC",
                           worstTicket, worstProfit, trimProfitPool);
            }
         }
      }
   }

public:
   CModGridLimit()
      : m_symbol(""), m_magic(0), m_lastGridCheck(0),
        m_buyCooldownUntil(0), m_sellCooldownUntil(0),
        m_lastLot(0.0), m_lastStep(0.0), m_lastTp(0.0), m_lastSl(-1.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_lastGridCheck     = 0;
      m_buyCooldownUntil  = 0;
      m_sellCooldownUntil = 0;
      m_lastLot           = 0.0;
      m_lastStep          = 0.0;
      m_lastTp            = 0.0;
      m_lastSl            = -1.0;
   }

   void OnTick(CTrade &trade,
               const ZSXGridLimitParams &p,
               const bool manageOnly,
               const bool spreadOk,
               double &trimProfitPool)
   {
      datetime now   = TimeCurrent();
      int      cdSec = MathMax(0, p.cutCooldownSec);

      int    buyCount = 0, sellCount = 0;
      double buyPL    = 0.0, sellPL  = 0.0;
      GetSideStats(POSITION_TYPE_BUY,  buyCount,  buyPL);
      GetSideStats(POSITION_TYPE_SELL, sellCount, sellPL);

      // 1. CUT LOSS PER SISI (USC): tutup semua posisi & pending di sisi minus saja, sisi lawan tetap jalan
      if(p.sideCutLossUSC > 0.0)
      {
         if(buyCount > 0 && buyPL <= -p.sideCutLossUSC)
         {
            int del = DeleteSidePending(trade, POSITION_TYPE_BUY);
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            m_buyCooldownUntil = now + cdSec;
            PrintFormat("[ZS-X Grid Limit] CUT SISI BUY! Floating %.2f <= -%.2f -> %d posisi & %d pending BUY ditutup (SELL tetap jalan). Cooldown %ds.",
                        buyPL, p.sideCutLossUSC, cls, del, cdSec);
            GetSideStats(POSITION_TYPE_BUY, buyCount, buyPL);
         }

         if(sellCount > 0 && sellPL <= -p.sideCutLossUSC)
         {
            int del = DeleteSidePending(trade, POSITION_TYPE_SELL);
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            m_sellCooldownUntil = now + cdSec;
            PrintFormat("[ZS-X Grid Limit] CUT SISI SELL! Floating %.2f <= -%.2f -> %d posisi & %d pending SELL ditutup (BUY tetap jalan). Cooldown %ds.",
                        sellPL, p.sideCutLossUSC, cls, del, cdSec);
            GetSideStats(POSITION_TYPE_SELL, sellCount, sellPL);
         }
      }

      // 2. BASKET TP PER SISI (USC): saat >= 2 layer & net floating >= target -> tutup serentak semua layer sisi tsb
      if(p.sideBasketTpUSC > 0.0)
      {
         if(buyCount >= 2 && buyPL >= p.sideBasketTpUSC)
         {
            DeleteSidePending(trade, POSITION_TYPE_BUY);
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            PrintFormat("[ZS-X Grid Limit] BASKET TP BUY! %d layer ditutup serentak (Net +%.2f >= +%.2f).",
                        cls, buyPL, p.sideBasketTpUSC);
            GetSideStats(POSITION_TYPE_BUY, buyCount, buyPL);
         }

         if(sellCount >= 2 && sellPL >= p.sideBasketTpUSC)
         {
            DeleteSidePending(trade, POSITION_TYPE_SELL);
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            PrintFormat("[ZS-X Grid Limit] BASKET TP SELL! %d layer ditutup serentak (Net +%.2f >= +%.2f).",
                        cls, sellPL, p.sideBasketTpUSC);
            GetSideStats(POSITION_TYPE_SELL, sellCount, sellPL);
         }
      }

      // 3. Pastikan TP / Hard SL dan jalankan Auto-Trim (tetap aktif di Normal maupun Mode Aman)
      EnsureStops(trade, p.takeProfitUSD, p.stopLossUSD);
      RunAutoTrim(trade, p, trimProfitPool);

      if(manageOnly || !spreadOk)
         return;

      double step = MathMax(0.10, p.gridStepUSD);
      double tp   = MathMax(0.10, p.takeProfitUSD);
      double sl   = MathMax(0.0,  p.stopLossUSD);
      int    lvls = MathMax(1, MathMin(25, p.pendingLevels));
      double lot  = ZSX_NormalizeLots(m_symbol, p.baseLot);

      // Jika parameter grid diubah live lewat tombol TUNE di Web Dashboard, susun ulang pending
      bool tuned = (m_lastStep > 0.0 && (MathAbs(step - m_lastStep) > 1e-6 ||
                                         MathAbs(lot  - m_lastLot)  > 1e-6 ||
                                         MathAbs(tp   - m_lastTp)   > 1e-6 ||
                                         MathAbs(sl   - m_lastSl)   > 1e-6));
      if(tuned)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         m_lastGridCheck = 0;
      }
      m_lastLot  = lot;
      m_lastStep = step;
      m_lastTp   = tp;
      m_lastSl   = sl;

      // Batasi pemeliharaan pending grid maksimal 1x per detik agar hemat CPU & tidak spam broker
      if(now == m_lastGridCheck) return;
      m_lastGridCheck = now;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);

      if(bid <= 0.0 || ask <= 0.0) return;

      // Bersihkan pending yang sudah terlalu jauh
      PruneDistantPending(trade, bid, ask, step, lvls);

      double anchorBuy  = MathFloor(bid / step) * step;
      double anchorSell = MathCeil(ask / step) * step;
      double tol        = step * 0.45;

      // Pasang antrean BUY LIMIT di bawah harga (bila tidak sedang cooldown cut loss BUY)
      if(now >= m_buyCooldownUntil && buyCount < p.maxOpenPerSide)
      {
         for(int i = 0; i < lvls; i++)
         {
            double price = ZSX_NormalizePrice(m_symbol, anchorBuy - i * step);
            if(price >= ask - minDist) continue;

            if(!HasLevelOrderOrPosition(POSITION_TYPE_BUY, price, tol))
            {
               double tpPrice = ZSX_NormalizePrice(m_symbol, price + tp);
               double slPrice = (sl > 0.0) ? ZSX_NormalizePrice(m_symbol, price - sl) : 0.0;
               if(slPrice > 0.0 && slPrice > price - minDist) slPrice = 0.0;

               if(tpPrice >= price + minDist)
                  trade.BuyLimit(lot, price, m_symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, "ZSX-GLIM-B");
            }
         }
      }

      // Pasang antrean SELL LIMIT di atas harga (bila tidak sedang cooldown cut loss SELL)
      if(now >= m_sellCooldownUntil && sellCount < p.maxOpenPerSide)
      {
         for(int i = 0; i < lvls; i++)
         {
            double price = ZSX_NormalizePrice(m_symbol, anchorSell + i * step);
            if(price <= bid + minDist) continue;

            if(!HasLevelOrderOrPosition(POSITION_TYPE_SELL, price, tol))
            {
               double tpPrice = ZSX_NormalizePrice(m_symbol, price - tp);
               double slPrice = (sl > 0.0) ? ZSX_NormalizePrice(m_symbol, price + sl) : 0.0;
               if(slPrice > 0.0 && slPrice < price + minDist) slPrice = 0.0;

               if(tpPrice <= price - minDist)
                  trade.SellLimit(lot, price, m_symbol, slPrice, tpPrice, ORDER_TIME_GTC, 0, "ZSX-GLIM-S");
            }
         }
      }
   }
};

#endif
