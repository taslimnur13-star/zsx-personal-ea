//+------------------------------------------------------------------+
//|                                          ZSX_ModStopBreakout.mqh |
//|   ZS-X BUY STOP & SELL STOP ENGINE v6.00 (Order Engine Straddle) |
//|  - Dual Pending Breakout: BUY STOP di atas Ask, SELL STOP di bwh |
//|  - OCO Otomatis: saat 1 sisi terpicu, sisi lawan langsung hapus  |
//|  - Smart Trailing Pending (opsional mengikuti harga sebelum hit) |
//|  - Auto Breakeven + Trailing SL+ untuk mengunci profit           |
//|  - Disiplin Cooldown, Max Trades/Hari, & Auto Expire Pending     |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_STOP_BREAKOUT_MQH__
#define __ZSX_MOD_STOP_BREAKOUT_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModStopBreakout
{
private:
   string   m_symbol;
   long     m_magic;
   datetime m_lastCloseTime;
   datetime m_lastModifyTime;
   datetime m_pendingPlacedTime;
   double   m_buyStopPrice;
   double   m_sellStopPrice;
   ulong    m_buyStopTicket;
   ulong    m_sellStopTicket;
   int      m_cooldownLeftSec;
   string   m_hudPhase;

   void ScanPendings()
   {
      m_buyStopPrice   = 0.0;
      m_sellStopPrice  = 0.0;
      m_buyStopTicket  = 0;
      m_sellStopTicket = 0;

      int total = OrdersTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         double px = OrderGetDouble(ORDER_PRICE_OPEN);
         if(otype == ORDER_TYPE_BUY_STOP)
         {
            m_buyStopTicket = ticket;
            m_buyStopPrice  = px;
         }
         else if(otype == ORDER_TYPE_SELL_STOP)
         {
            m_sellStopTicket = ticket;
            m_sellStopPrice  = px;
         }
      }
   }

   int DeleteOrderType(CTrade &trade, const ENUM_ORDER_TYPE targetType)
   {
      int deleted = 0;
      int total   = OrdersTotal();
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

   void ManageTrailingStops(CTrade &trade, const ZSXStopBreakoutParams &p)
   {
      if(p.trailStartPips <= 0.0)
         return;

      double bid        = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask        = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double pt         = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double minDist    = ZSX_MinStopDistance(m_symbol);
      double startDist  = ZSX_PipsToPrice(m_symbol, p.trailStartPips);
      double lockDist   = ZSX_PipsToPrice(m_symbol, MathMax(0.0, p.beLockPips));
      double trailDist  = (p.trailStepPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.trailStepPips) : 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         double newSL  = currSL;

         if(side == POSITION_TYPE_BUY)
         {
            double profitDist = bid - openPx;
            if(profitDist >= startDist)
            {
               double candSL = openPx + lockDist;
               if(trailDist > 0.0)
               {
                  double tr = bid - trailDist;
                  if(tr > candSL) candSL = tr;
               }
               if(candSL > bid - minDist) candSL = bid - minDist;
               candSL = ZSX_NormalizePrice(m_symbol, candSL);
               if(candSL > openPx && (currSL == 0.0 || candSL > currSL + 2.0 * pt))
                  newSL = candSL;
            }
         }
         else if(side == POSITION_TYPE_SELL)
         {
            double profitDist = openPx - ask;
            if(profitDist >= startDist)
            {
               double candSL = openPx - lockDist;
               if(trailDist > 0.0)
               {
                  double tr = ask + trailDist;
                  if(tr < candSL) candSL = tr;
               }
               if(candSL < ask + minDist) candSL = ask + minDist;
               candSL = ZSX_NormalizePrice(m_symbol, candSL);
               if(candSL < openPx && (currSL == 0.0 || candSL < currSL - 2.0 * pt))
                  newSL = candSL;
            }
         }

         if(newSL != currSL)
            trade.PositionModify(ticket, newSL, currTP);
      }
   }

   void FollowPendingStops(CTrade &trade, const ZSXStopBreakoutParams &p, const double ask, const double bid)
   {
      if(!p.followPrice)
         return;

      datetime now = TimeCurrent();
      if(now < m_lastModifyTime + 3)
         return;

      double minDist   = ZSX_MinStopDistance(m_symbol);
      double offset    = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 1.0), ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips)));
      double slDist    = (p.stopLossPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.stopLossPips)) : 0.0;
      double tpDist    = (p.takeProfitPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.takeProfitPips)) : 0.0;
      double minMove   = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips * 0.25));

      bool modified = false;

      if(m_buyStopTicket > 0)
      {
         double targetPx = ZSX_NormalizePrice(m_symbol, ask + offset);
         // Hanya geser turun mendekati harga (tidak menjauh dari breakout)
         if(targetPx < m_buyStopPrice - minMove)
         {
            double newSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx - slDist) : 0.0;
            double newTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx + tpDist) : 0.0;
            if(trade.OrderModify(m_buyStopTicket, targetPx, newSL, newTP, ORDER_TIME_GTC, 0))
            {
               m_buyStopPrice = targetPx;
               modified       = true;
            }
         }
      }

      if(m_sellStopTicket > 0)
      {
         double targetPx = ZSX_NormalizePrice(m_symbol, bid - offset);
         // Hanya geser naik mendekati harga (tidak menjauh dari breakout)
         if(targetPx > m_sellStopPrice + minMove)
         {
            double newSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx + slDist) : 0.0;
            double newTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx - tpDist) : 0.0;
            if(trade.OrderModify(m_sellStopTicket, targetPx, newSL, newTP, ORDER_TIME_GTC, 0))
            {
               m_sellStopPrice = targetPx;
               modified        = true;
            }
         }
      }

      if(modified)
         m_lastModifyTime = now;
   }

public:
   CModStopBreakout()
      : m_symbol(""), m_magic(0), m_lastCloseTime(0), m_lastModifyTime(0), m_pendingPlacedTime(0),
        m_buyStopPrice(0.0), m_sellStopPrice(0.0), m_buyStopTicket(0), m_sellStopTicket(0),
        m_cooldownLeftSec(0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_lastCloseTime     = 0;
      m_lastModifyTime    = 0;
      m_pendingPlacedTime = 0;
      m_buyStopPrice      = 0.0;
      m_sellStopPrice     = 0.0;
      m_buyStopTicket     = 0;
      m_sellStopTicket    = 0;
      m_cooldownLeftSec   = 0;
      m_hudPhase          = "READY";
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   void ResetState()
   {
      m_buyStopPrice      = 0.0;
      m_sellStopPrice     = 0.0;
      m_buyStopTicket     = 0;
      m_sellStopTicket    = 0;
      m_pendingPlacedTime = 0;
      m_cooldownLeftSec   = 0;
      m_hudPhase          = "RESET";
   }

   double GetBuyStopPrice() const  { return m_buyStopPrice; }
   double GetSellStopPrice() const { return m_sellStopPrice; }
   int    GetCooldownLeft() const  { return m_cooldownLeftSec; }

   string GetHudLine() const
   {
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string bs  = (m_buyStopPrice > 0.0) ? DoubleToString(m_buyStopPrice, digits) : "-";
      string ss  = (m_sellStopPrice > 0.0) ? DoubleToString(m_sellStopPrice, digits) : "-";
      string cd  = (m_cooldownLeftSec > 0) ? StringFormat("%ds", m_cooldownLeftSec) : "READY";
      return StringFormat("STOP ENGINE | BS: %s | SS: %s | CD: %s | %s", bs, ss, cd, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXStopBreakoutParams &p,
               const bool manageOnly,
               const bool spreadOk,
               const int todayTrades)
   {
      ScanPendings();

      int buyPos = 0, sellPos = 0, pendCnt = 0;
      double bLot = 0.0, sLot = 0.0, fltPL = 0.0;
      ZSX_CountExposure(m_symbol, m_magic, buyPos, sellPos, bLot, sLot, fltPL, pendCnt);
      int openPos = buyPos + sellPos;

      datetime now = TimeCurrent();
      int cdRemain = (int)((long)m_lastCloseTime + MathMax(0, p.cooldownSec) - (long)now);
      m_cooldownLeftSec = (cdRemain > 0 && openPos == 0) ? cdRemain : 0;

      // 1. Jika ada posisi aktif -> OCO hapus pending lawan + kawal BE/Trailing SL+
      if(openPos > 0)
      {
         if(p.ocoEnabled && (m_buyStopTicket > 0 || m_sellStopTicket > 0))
         {
            if(buyPos > 0 && m_sellStopTicket > 0) DeleteOrderType(trade, ORDER_TYPE_SELL_STOP);
            if(sellPos > 0 && m_buyStopTicket > 0) DeleteOrderType(trade, ORDER_TYPE_BUY_STOP);
            if(buyPos > 0 && m_buyStopTicket > 0)  DeleteOrderType(trade, ORDER_TYPE_BUY_STOP);
            if(sellPos > 0 && m_sellStopTicket > 0) DeleteOrderType(trade, ORDER_TYPE_SELL_STOP);
            ScanPendings();
         }
         ManageTrailingStops(trade, p);
         m_hudPhase = StringFormat("ACTIVE %s (%d POS)", buyPos > 0 ? "BUY" : "SELL", openPos);
         return;
      }

      if(manageOnly)
      {
         m_hudPhase = "MODE AMAN";
         return;
      }

      // 2. Cek batas maksimal trade harian
      if(p.maxTradesPerDay > 0 && todayTrades >= p.maxTradesPerDay)
      {
         if(m_buyStopTicket > 0 || m_sellStopTicket > 0)
         {
            ZSX_DeleteAllPending(trade, m_symbol, m_magic);
            ScanPendings();
         }
         m_hudPhase = StringFormat("MAX TRADE (%d/%d)", todayTrades, p.maxTradesPerDay);
         return;
      }

      // 3. Auto-expire pending yang terlalu lama tidak tersentuh
      if(p.maxPendingAgeSec > 0 && (m_buyStopTicket > 0 || m_sellStopTicket > 0) &&
         m_pendingPlacedTime > 0 && now >= m_pendingPlacedTime + p.maxPendingAgeSec)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         ScanPendings();
         m_pendingPlacedTime = 0;
         Print("[ZS-X Stop Engine] Pending expired -> pasang ulang mengikuti harga terbaru.");
      }

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
         return;

      // 4. Jika pending sudah terpasang lengkap -> smart trailing pending
      if(m_buyStopTicket > 0 || m_sellStopTicket > 0)
      {
         if(spreadOk)
            FollowPendingStops(trade, p, ask, bid);
         m_hudPhase = "STRADDLE ARMED";
         return;
      }

      // 5. Cek Cooldown sebelum pasang pasangan BUY STOP / SELL STOP baru
      if(m_cooldownLeftSec > 0)
      {
         m_hudPhase = StringFormat("COOLDOWN %ds", m_cooldownLeftSec);
         return;
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      // 6. Pasang pasangan BUY STOP & SELL STOP baru
      double lot     = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.lotSize));
      double minDist = ZSX_MinStopDistance(m_symbol);
      double offset  = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 1.0), ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips)));
      double slDist  = (p.stopLossPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.stopLossPips)) : 0.0;
      double tpDist  = (p.takeProfitPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.takeProfitPips)) : 0.0;

      double buyPx  = ZSX_NormalizePrice(m_symbol, ask + offset);
      double buySL  = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx - slDist) : 0.0;
      double buyTP  = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx + tpDist) : 0.0;

      double sellPx = ZSX_NormalizePrice(m_symbol, bid - offset);
      double sellSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx + slDist) : 0.0;
      double sellTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx - tpDist) : 0.0;

      bool okBuy  = trade.BuyStop(lot, buyPx, m_symbol, buySL, buyTP, ORDER_TIME_GTC, 0, "ZSX-BS");
      bool okSell = trade.SellStop(lot, sellPx, m_symbol, sellSL, sellTP, ORDER_TIME_GTC, 0, "ZSX-SS");
      if(okBuy || okSell)
      {
         m_pendingPlacedTime = now;
         m_lastModifyTime    = now;
         ScanPendings();
         m_hudPhase = "STRADDLE ARMED";
         PrintFormat("[ZS-X Stop Engine] Pasang BUY STOP @ %.3f & SELL STOP @ %.3f (Lot %.2f, SL %.1fp, TP %.1fp)",
                     buyPx, sellPx, lot, p.stopLossPips, p.takeProfitPips);
      }
   }
};

#endif
