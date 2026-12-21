//+------------------------------------------------------------------+
//|                                             ZSX_ModLimitGrid.mqh |
//|  ZS-X BUY LIMIT & SELL LIMIT ENGINE v6.10 (Mean Reversion Pair)  |
//|  - Dual Pending Bounce: BUY LIMIT di bawah Ask, SELL LIMIT atas  |
//|  - OCO Otomatis: saat 1 sisi terpicu, sisi lawan langsung hapus  |
//|  - Smart Pending Trailing (mengikuti harga saat melaju menjauh)  |
//|  - Auto Breakeven + Trailing SL+ untuk mengunci profit           |
//|  - Disiplin Cooldown, Max Trades/Hari, & Auto Expire Pending     |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_LIMIT_GRID_MQH__
#define __ZSX_MOD_LIMIT_GRID_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModLimitGrid
{
private:
   string   m_symbol;
   long     m_magic;
   datetime m_lastCloseTime;
   datetime m_lastModifyTime;
   datetime m_pendingPlacedTime;
   double   m_buyLimitPrice;
   double   m_sellLimitPrice;
   ulong    m_buyLimitTicket;
   ulong    m_sellLimitTicket;
   int      m_cooldownLeftSec;
   string   m_hudPhase;

   void ScanPendings()
   {
      m_buyLimitPrice   = 0.0;
      m_sellLimitPrice  = 0.0;
      m_buyLimitTicket  = 0;
      m_sellLimitTicket = 0;

      int total = OrdersTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         double px = OrderGetDouble(ORDER_PRICE_OPEN);
         if(otype == ORDER_TYPE_BUY_LIMIT)
         {
            m_buyLimitTicket = ticket;
            m_buyLimitPrice  = px;
         }
         else if(otype == ORDER_TYPE_SELL_LIMIT)
         {
            m_sellLimitTicket = ticket;
            m_sellLimitPrice  = px;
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

   void ManageTrailingStops(CTrade &trade, const ZSXLimitBounceParams &p)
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

   void FollowPendingLimits(CTrade &trade, const ZSXLimitBounceParams &p, const double ask, const double bid)
   {
      if(!p.followPrice)
         return;

      datetime now = TimeCurrent();
      if(now < m_lastModifyTime + 3)
         return;

      double minDist = ZSX_MinStopDistance(m_symbol);
      double offset  = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 1.0), ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips)));
      double slDist  = (p.stopLossPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.stopLossPips)) : 0.0;
      double tpDist  = (p.takeProfitPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.takeProfitPips)) : 0.0;
      double minMove = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips * 0.25));

      bool modified = false;

      if(m_buyLimitTicket > 0)
      {
         double targetPx = ZSX_NormalizePrice(m_symbol, bid - offset);
         // Untuk BUY LIMIT: jika harga naik menjauh, geser BUY LIMIT ikut naik
         if(targetPx > m_buyLimitPrice + minMove && targetPx <= ask - minDist)
         {
            double newSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx - slDist) : 0.0;
            double newTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx + tpDist) : 0.0;
            if(trade.OrderModify(m_buyLimitTicket, targetPx, newSL, newTP, ORDER_TIME_GTC, 0))
            {
               m_buyLimitPrice = targetPx;
               modified        = true;
            }
         }
      }

      if(m_sellLimitTicket > 0)
      {
         double targetPx = ZSX_NormalizePrice(m_symbol, ask + offset);
         // Untuk SELL LIMIT: jika harga turun menjauh, geser SELL LIMIT ikut turun
         if(targetPx < m_sellLimitPrice - minMove && targetPx >= bid + minDist)
         {
            double newSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx + slDist) : 0.0;
            double newTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, targetPx - tpDist) : 0.0;
            if(trade.OrderModify(m_sellLimitTicket, targetPx, newSL, newTP, ORDER_TIME_GTC, 0))
            {
               m_sellLimitPrice = targetPx;
               modified         = true;
            }
         }
      }

      if(modified)
         m_lastModifyTime = now;
   }

public:
   CModLimitGrid()
      : m_symbol(""), m_magic(0), m_lastCloseTime(0), m_lastModifyTime(0), m_pendingPlacedTime(0),
        m_buyLimitPrice(0.0), m_sellLimitPrice(0.0), m_buyLimitTicket(0), m_sellLimitTicket(0),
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
      m_buyLimitPrice     = 0.0;
      m_sellLimitPrice    = 0.0;
      m_buyLimitTicket    = 0;
      m_sellLimitTicket   = 0;
      m_cooldownLeftSec   = 0;
      m_hudPhase          = "READY";
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   void ResetState()
   {
      m_buyLimitPrice     = 0.0;
      m_sellLimitPrice    = 0.0;
      m_buyLimitTicket    = 0;
      m_sellLimitTicket   = 0;
      m_pendingPlacedTime = 0;
      m_cooldownLeftSec   = 0;
      m_hudPhase          = "RESET";
   }

   double GetBuyLimitPrice() const  { return m_buyLimitPrice; }
   double GetSellLimitPrice() const { return m_sellLimitPrice; }
   int    GetCooldownLeft() const   { return m_cooldownLeftSec; }

   string GetHudLine() const
   {
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string bl  = (m_buyLimitPrice > 0.0) ? DoubleToString(m_buyLimitPrice, digits) : "-";
      string sl  = (m_sellLimitPrice > 0.0) ? DoubleToString(m_sellLimitPrice, digits) : "-";
      string cd  = (m_cooldownLeftSec > 0) ? StringFormat("%ds", m_cooldownLeftSec) : "READY";
      return StringFormat("LIMIT ENGINE | BL: %s | SL: %s | CD: %s | %s", bl, sl, cd, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXLimitBounceParams &p,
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
         if(p.ocoEnabled && (m_buyLimitTicket > 0 || m_sellLimitTicket > 0))
         {
            if(buyPos > 0 && m_sellLimitTicket > 0)  DeleteOrderType(trade, ORDER_TYPE_SELL_LIMIT);
            if(sellPos > 0 && m_buyLimitTicket > 0)  DeleteOrderType(trade, ORDER_TYPE_BUY_LIMIT);
            if(buyPos > 0 && m_buyLimitTicket > 0)   DeleteOrderType(trade, ORDER_TYPE_BUY_LIMIT);
            if(sellPos > 0 && m_sellLimitTicket > 0) DeleteOrderType(trade, ORDER_TYPE_SELL_LIMIT);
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
         if(m_buyLimitTicket > 0 || m_sellLimitTicket > 0)
         {
            ZSX_DeleteAllPending(trade, m_symbol, m_magic);
            ScanPendings();
         }
         m_hudPhase = StringFormat("MAX TRADE (%d/%d)", todayTrades, p.maxTradesPerDay);
         return;
      }

      // 3. Auto-expire pending yang terlalu lama tidak tersentuh
      if(p.maxPendingAgeSec > 0 && (m_buyLimitTicket > 0 || m_sellLimitTicket > 0) &&
         m_pendingPlacedTime > 0 && now >= m_pendingPlacedTime + p.maxPendingAgeSec)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         ScanPendings();
         m_pendingPlacedTime = 0;
         Print("[ZS-X Limit Engine] Pending expired -> pasang ulang mengikuti harga terbaru.");
      }

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
         return;

      // 4. Jika pending sudah terpasang -> smart trailing limit
      if(m_buyLimitTicket > 0 || m_sellLimitTicket > 0)
      {
         if(spreadOk)
            FollowPendingLimits(trade, p, ask, bid);
         m_hudPhase = "LIMIT ARMED";
         return;
      }

      // 5. Cek Cooldown sebelum pasang pasangan BUY LIMIT / SELL LIMIT baru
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

      // 6. Pasang pasangan BUY LIMIT (di bawah Bid/Ask) & SELL LIMIT (di atas Ask/Bid)
      double lot     = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.lotSize));
      double minDist = ZSX_MinStopDistance(m_symbol);
      double offset  = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 1.0), ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.entryOffsetPips)));
      double slDist  = (p.stopLossPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.stopLossPips)) : 0.0;
      double tpDist  = (p.takeProfitPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.takeProfitPips)) : 0.0;

      double buyPx  = ZSX_NormalizePrice(m_symbol, MathMin(bid - offset, ask - minDist));
      double buySL  = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx - slDist) : 0.0;
      double buyTP  = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx + tpDist) : 0.0;

      double sellPx = ZSX_NormalizePrice(m_symbol, MathMax(ask + offset, bid + minDist));
      double sellSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx + slDist) : 0.0;
      double sellTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx - tpDist) : 0.0;

      bool okBuy  = trade.BuyLimit(lot, buyPx, m_symbol, buySL, buyTP, ORDER_TIME_GTC, 0, "ZSX-BL");
      bool okSell = trade.SellLimit(lot, sellPx, m_symbol, sellSL, sellTP, ORDER_TIME_GTC, 0, "ZSX-SL");
      if(okBuy || okSell)
      {
         m_pendingPlacedTime = now;
         m_lastModifyTime    = now;
         ScanPendings();
         m_hudPhase = "LIMIT ARMED";
         PrintFormat("[ZS-X Limit Engine] Pasang BUY LIMIT @ %.3f & SELL LIMIT @ %.3f (Lot %.2f, SL %.1fp, TP %.1fp)",
                     buyPx, sellPx, lot, p.stopLossPips, p.takeProfitPips);
      }
   }
};

#endif
