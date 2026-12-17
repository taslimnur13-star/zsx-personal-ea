//+------------------------------------------------------------------+
//|                                            ZSX_ModGridLimit.mqh  |
//|      Modul 04: Dual-Side Pending Limit Grid + Auto-Trim          |
//|      - Antrean BUY LIMIT (bawah harga) & SELL LIMIT (atas harga) |
//|      - Auto-Trim memangkas 1 layer terjauh memakai profit grid   |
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
   double   m_lastLot;
   double   m_lastStep;
   double   m_lastTp;

   bool HasLevelOrderOrPosition(ENUM_POSITION_TYPE side, double levelPrice, double tolerance)
   {
      // Cek posisi aktif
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

      // Cek pending order limit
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

   // Pastikan setiap posisi terbuka memiliki TP (pengaman jika terjadi slippage/re-attach)
   void EnsureTakeProfits(CTrade &trade, double tpUSD)
   {
      if(tpUSD <= 0.0) return;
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

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl        = PositionGetDouble(POSITION_SL);

         if(ptype == POSITION_TYPE_BUY)
         {
            double newTP = ZSX_NormalizePrice(m_symbol, openPrice + tpUSD);
            if(newTP >= ask + minDist)
               trade.PositionModify(ticket, sl, newTP);
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double newTP = ZSX_NormalizePrice(m_symbol, openPrice - tpUSD);
            if(newTP <= bid - minDist)
               trade.PositionModify(ticket, sl, newTP);
         }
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
   CModGridLimit() : m_symbol(""), m_magic(0), m_lastGridCheck(0), m_lastLot(0.0), m_lastStep(0.0), m_lastTp(0.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastGridCheck = 0;
      m_lastLot       = 0.0;
      m_lastStep      = 0.0;
      m_lastTp        = 0.0;
   }

   void OnTick(CTrade &trade,
               const ZSXGridLimitParams &p,
               const bool manageOnly,
               const bool spreadOk,
               double &trimProfitPool)
   {
      // 1. Pastikan TP dan jalankan Auto-Trim (tetap aktif baik di Normal maupun Mode Aman)
      EnsureTakeProfits(trade, p.takeProfitUSD);
      RunAutoTrim(trade, p, trimProfitPool);

      if(manageOnly || !spreadOk)
         return;

      double step = MathMax(0.10, p.gridStepUSD);
      double tp   = MathMax(0.10, p.takeProfitUSD);
      int    lvls = MathMax(1, MathMin(25, p.pendingLevels));
      double lot  = ZSX_NormalizeLots(m_symbol, p.baseLot);

      // Jika parameter grid diubah live lewat tombol TUNE di Web Dashboard, susun ulang pending
      bool tuned = (m_lastStep > 0.0 && (MathAbs(step - m_lastStep) > 1e-6 ||
                                         MathAbs(lot  - m_lastLot)  > 1e-6 ||
                                         MathAbs(tp   - m_lastTp)   > 1e-6));
      if(tuned)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         m_lastGridCheck = 0;
      }
      m_lastLot  = lot;
      m_lastStep = step;
      m_lastTp   = tp;

      // Batasi pemeliharaan pending grid maksimal 1x per detik agar hemat CPU & tidak spam broker
      datetime now = TimeCurrent();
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

      int buyCount  = CountSidePositions(POSITION_TYPE_BUY);
      int sellCount = CountSidePositions(POSITION_TYPE_SELL);

      // Pasang antrean BUY LIMIT di bawah harga
      if(buyCount < p.maxOpenPerSide)
      {
         for(int i = 0; i < lvls; i++)
         {
            double price = ZSX_NormalizePrice(m_symbol, anchorBuy - i * step);
            if(price >= ask - minDist) continue;

            if(!HasLevelOrderOrPosition(POSITION_TYPE_BUY, price, tol))
            {
               double tpPrice = ZSX_NormalizePrice(m_symbol, price + tp);
               if(tpPrice >= price + minDist)
                  trade.BuyLimit(lot, price, m_symbol, 0.0, tpPrice, ORDER_TIME_GTC, 0, "ZSX-GLIM-B");
            }
         }
      }

      // Pasang antrean SELL LIMIT di atas harga
      if(sellCount < p.maxOpenPerSide)
      {
         for(int i = 0; i < lvls; i++)
         {
            double price = ZSX_NormalizePrice(m_symbol, anchorSell + i * step);
            if(price <= bid + minDist) continue;

            if(!HasLevelOrderOrPosition(POSITION_TYPE_SELL, price, tol))
            {
               double tpPrice = ZSX_NormalizePrice(m_symbol, price - tp);
               if(tpPrice <= price - minDist)
                  trade.SellLimit(lot, price, m_symbol, 0.0, tpPrice, ORDER_TIME_GTC, 0, "ZSX-GLIM-S");
            }
         }
      }
   }
};

#endif
