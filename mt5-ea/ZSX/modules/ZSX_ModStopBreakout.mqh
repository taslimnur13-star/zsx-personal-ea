//+------------------------------------------------------------------+
//|                                          ZSX_ModStopBreakout.mqh |
//|   ZS-X BUY/SELL STOP GRID STRADDLE ENGINE v7.20 (Pyramid + H1)   |
//|  - Pasang N BUY STOP di atas Ask & N SELL STOP di bawah Bid      |
//|    berjarak rata gridStepPips (sesuai gambar: 10+10 @ 0.30 USD)  |
//|  - OCO: saat 1 sisi terpicu, grid lawan otomatis dihapus         |
//|  - Siklus H1 (ON/OFF): hapus/tutup semua di menit 49, buka di 1  |
//|  - Basket TP/SL (uang akun) + Basket BE/Trailing SL+ dari BEP    |
//|  - Auto-expire refresh pending & Cooldown disiplin               |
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
   datetime m_pendingPlacedTime;
   datetime m_lastH1PlacedBar;
   double   m_buyStopPrice;
   double   m_sellStopPrice;
   int      m_buyStopCount;
   int      m_sellStopCount;
   int      m_cooldownLeftSec;
   string   m_hudPhase;

   void ScanPendings()
   {
      m_buyStopPrice  = 0.0;
      m_sellStopPrice = 0.0;
      m_buyStopCount  = 0;
      m_sellStopCount = 0;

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
            // Nearest BUY STOP = harga paling rendah
            if(m_buyStopCount == 0 || px < m_buyStopPrice)
               m_buyStopPrice = px;
            m_buyStopCount++;
         }
         else if(otype == ORDER_TYPE_SELL_STOP)
         {
            // Nearest SELL STOP = harga paling tinggi
            if(m_sellStopCount == 0 || px > m_sellStopPrice)
               m_sellStopPrice = px;
            m_sellStopCount++;
         }
      }
   }

   void ScanBasket(const ENUM_POSITION_TYPE side,
                   int &cnt,
                   double &totalLots,
                   double &avgPrice,
                   double &totalPL) const
   {
      cnt       = 0;
      totalLots = 0.0;
      avgPrice  = 0.0;
      totalPL   = 0.0;
      double weighted = 0.0;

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

         cnt++;
         totalLots += vol;
         weighted  += px * vol;
         totalPL   += pl;
      }

      if(totalLots > 0.0)
         avgPrice = weighted / totalLots;
   }

   int DeleteOrderType(CTrade &trade, const ENUM_ORDER_TYPE targetType)
   {
      int deleted = 0;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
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

   void ManageBasketTrailing(CTrade &trade,
                             const ZSXStopBreakoutParams &p,
                             const ENUM_POSITION_TYPE side,
                             const int posCnt,
                             const double avgPx,
                             const double sidePL)
   {
      if(p.trailStartPips <= 0.0 || posCnt == 0 || avgPx <= 0.0 || sidePL <= 0.0)
         return;

      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double startDist = ZSX_PipsToPrice(m_symbol, p.trailStartPips);
      double lockDist  = ZSX_PipsToPrice(m_symbol, MathMax(0.0, p.beLockPips));
      double trailDist = (p.trailStepPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.trailStepPips) : 0.0;

      double gain = (side == POSITION_TYPE_BUY) ? (bid - avgPx) : (avgPx - ask);
      if(gain < startDist)
         return;

      double candSL = 0.0;
      if(side == POSITION_TYPE_BUY)
      {
         candSL = avgPx + lockDist;
         if(trailDist > 0.0 && (bid - trailDist) > candSL)
            candSL = bid - trailDist;
         if(candSL > bid - minDist)
            candSL = bid - minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);
         if(candSL <= avgPx)
            return;
      }
      else
      {
         candSL = avgPx - lockDist;
         if(trailDist > 0.0 && (ask + trailDist) < candSL)
            candSL = ask + trailDist;
         if(candSL < ask + minDist)
            candSL = ask + minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);
         if(candSL >= avgPx)
            return;
      }

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         bool improve = (side == POSITION_TYPE_BUY)
                        ? (currSL == 0.0 || candSL > currSL + 2.0 * pt)
                        : (currSL == 0.0 || candSL < currSL - 2.0 * pt);
         if(improve)
            trade.PositionModify(tk, candSL, currTP);
      }
   }

   void CloseAllAndClean(CTrade &trade, const datetime now)
   {
      ZSX_DeleteAllPending(trade, m_symbol, m_magic);
      ZSX_CloseAllPositions(trade, m_symbol, m_magic);
      m_lastCloseTime     = now;
      m_pendingPlacedTime = 0;
      ScanPendings();
   }

public:
   CModStopBreakout()
      : m_symbol(""), m_magic(0), m_lastCloseTime(0), m_pendingPlacedTime(0), m_lastH1PlacedBar(0),
        m_buyStopPrice(0.0), m_sellStopPrice(0.0), m_buyStopCount(0), m_sellStopCount(0),
        m_cooldownLeftSec(0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_lastCloseTime     = 0;
      m_pendingPlacedTime = 0;
      m_lastH1PlacedBar   = 0;
      m_buyStopPrice      = 0.0;
      m_sellStopPrice     = 0.0;
      m_buyStopCount      = 0;
      m_sellStopCount     = 0;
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
      m_buyStopCount      = 0;
      m_sellStopCount     = 0;
      m_pendingPlacedTime = 0;
      m_lastH1PlacedBar   = 0;
      m_cooldownLeftSec   = 0;
      m_hudPhase          = "RESET";
   }

   double GetBuyStopPrice() const  { return m_buyStopPrice; }
   double GetSellStopPrice() const { return m_sellStopPrice; }
   int    GetCooldownLeft() const  { return m_cooldownLeftSec; }

   string GetHudLine() const
   {
      int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      string bs  = (m_buyStopPrice > 0.0) ? StringFormat("%s(%d)", DoubleToString(m_buyStopPrice, digits), m_buyStopCount) : "-";
      string ss  = (m_sellStopPrice > 0.0) ? StringFormat("%s(%d)", DoubleToString(m_sellStopPrice, digits), m_sellStopCount) : "-";
      string cd  = (m_cooldownLeftSec > 0) ? StringFormat("%ds", m_cooldownLeftSec) : "READY";
      return StringFormat("STOP GRID | BS: %s | SS: %s | CD: %s | %s", bs, ss, cd, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXStopBreakoutParams &p,
               const bool manageOnly,
               const bool spreadOk,
               const int todayTrades)
   {
      ScanPendings();

      int    buyPos = 0, sellPos = 0;
      double bLot = 0.0, sLot = 0.0, bAvg = 0.0, sAvg = 0.0, bPL = 0.0, sPL = 0.0;
      ScanBasket(POSITION_TYPE_BUY,  buyPos,  bLot, bAvg, bPL);
      ScanBasket(POSITION_TYPE_SELL, sellPos, sLot, sAvg, sPL);
      int    openPos = buyPos + sellPos;
      double netPL   = bPL + sPL;

      datetime now = TimeCurrent();
      MqlDateTime dtNow;
      TimeToStruct(now, dtNow);
      datetime h1Bar    = iTime(m_symbol, PERIOD_H1, 0);
      int      h1CloseM = MathMax(1, MathMin(59, p.h1CloseMinute));
      int      h1OpenM  = MathMax(0, MathMin(h1CloseM - 1, p.h1OpenMinute));

      // 0. SIKLUS H1 (ON/OFF): Di menit >= 49 (default) hapus semua pending & tutup semua posisi!
      if(p.h1CycleEnabled && dtNow.min >= h1CloseM)
      {
         if(openPos > 0 || m_buyStopCount > 0 || m_sellStopCount > 0)
         {
            CloseAllAndClean(trade, now);
            PrintFormat("[ZS-X Stop Grid] SIKLUS H1 M:%02d >= %02d -> Tutup semua posisi & hapus semua pending.",
                        dtNow.min, h1CloseM);
         }
         m_lastH1PlacedBar = 0;
         m_hudPhase = StringFormat("H1 CLOSE (M:%02d >= %02d)", dtNow.min, h1CloseM);
         return;
      }

      int cdRemain = (int)((long)m_lastCloseTime + MathMax(0, p.cooldownSec) - (long)now);
      m_cooldownLeftSec = (cdRemain > 0 && openPos == 0) ? cdRemain : 0;

      // 1. Jika ada posisi aktif -> Basket TP/SL, OCO hapus grid lawan, Basket Trailing SL+
      if(openPos > 0)
      {
         if(p.basketTpMoney > 0.0 && netPL >= p.basketTpMoney)
         {
            CloseAllAndClean(trade, now);
            m_hudPhase = StringFormat("BASKET TP (+%.2f)", netPL);
            PrintFormat("[ZS-X Stop Grid] BASKET TP tercapai! Net +%.2f >= %.2f -> Tutup semua.", netPL, p.basketTpMoney);
            return;
         }

         if(p.basketSlMoney > 0.0 && netPL <= -p.basketSlMoney)
         {
            CloseAllAndClean(trade, now);
            m_hudPhase = StringFormat("BASKET SL (%.2f)", netPL);
            PrintFormat("[ZS-X Stop Grid] BASKET SL tersentuh! Net %.2f <= -%.2f -> Tutup semua.", netPL, p.basketSlMoney);
            return;
         }

         // OCO: hapus grid sisi lawan saja; grid sisi aktif dibiarkan agar terus pyramid!
         if(p.ocoEnabled)
         {
            if(buyPos > 0 && sellPos == 0 && m_sellStopCount > 0)
            {
               DeleteOrderType(trade, ORDER_TYPE_SELL_STOP);
               ScanPendings();
            }
            else if(sellPos > 0 && buyPos == 0 && m_buyStopCount > 0)
            {
               DeleteOrderType(trade, ORDER_TYPE_BUY_STOP);
               ScanPendings();
            }
         }

         if(buyPos > 0)  ManageBasketTrailing(trade, p, POSITION_TYPE_BUY,  buyPos,  bAvg, bPL);
         if(sellPos > 0) ManageBasketTrailing(trade, p, POSITION_TYPE_SELL, sellPos, sAvg, sPL);

         m_hudPhase = StringFormat("AKTIF %dL (PL %.2f | %dBS/%dSS)", openPos, netPL, m_buyStopCount, m_sellStopCount);
         return;
      }

      if(manageOnly)
      {
         m_hudPhase = "MODE AMAN";
         return;
      }

      // 2. Jika 0 posisi tapi masih ada sisa pending 1 sisi (mis. trailing SL+ selesai) -> bersihkan & mulai cooldown
      if(m_buyStopCount > 0 && m_sellStopCount == 0 && m_lastCloseTime >= m_pendingPlacedTime)
      {
         DeleteOrderType(trade, ORDER_TYPE_BUY_STOP);
         ScanPendings();
      }
      else if(m_sellStopCount > 0 && m_buyStopCount == 0 && m_lastCloseTime >= m_pendingPlacedTime)
      {
         DeleteOrderType(trade, ORDER_TYPE_SELL_STOP);
         ScanPendings();
      }

      // 3. Auto-expire grid pending jika terlalu lama tidak tersentuh
      if(p.maxPendingAgeSec > 0 && (m_buyStopCount > 0 || m_sellStopCount > 0) &&
         m_pendingPlacedTime > 0 && now >= m_pendingPlacedTime + p.maxPendingAgeSec)
      {
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);
         ScanPendings();
         m_pendingPlacedTime = 0;
         Print("[ZS-X Stop Grid] Grid pending expired -> pasang ulang mengikuti harga terbaru.");
      }

      // 4. Jika grid sudah terpasang -> standby menunggu breakout
      if(m_buyStopCount > 0 || m_sellStopCount > 0)
      {
         m_hudPhase = StringFormat("GRID SIAP (%dBS/%dSS)", m_buyStopCount, m_sellStopCount);
         return;
      }

      // 4b. SIKLUS H1: Tunggu menit >= h1OpenMinute (default 1) & hanya 1x grid baru per candle H1
      if(p.h1CycleEnabled)
      {
         if(dtNow.min < h1OpenM)
         {
            m_hudPhase = StringFormat("H1 TUNGGU M:%02d", h1OpenM);
            return;
         }
         if(h1Bar > 0 && h1Bar == m_lastH1PlacedBar)
         {
            m_hudPhase = StringFormat("H1 SELESAI (TUNGGU H1 BARU)");
            return;
         }
      }

      // 5. Cek Cooldown & Spread sebelum pasang grid baru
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

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      if(ask <= 0.0 || bid <= 0.0)
         return;

      // 6. Pasang N BUY STOP di atas Ask & N SELL STOP di bawah Bid berjarak gridStepPips
      int    layers  = MathMax(1, MathMin(30, p.layersPerSide));
      double lot     = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.lotSize));
      double minDist = ZSX_MinStopDistance(m_symbol);
      double offset  = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 0.5),
                               ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.entryOffsetPips)));
      double step    = MathMax(SymbolInfoDouble(m_symbol, SYMBOL_POINT) * 10.0,
                               ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.gridStepPips)));
      double slDist  = (p.stopLossPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.stopLossPips)) : 0.0;
      double tpDist  = (p.takeProfitPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.takeProfitPips)) : 0.0;

      int okBuy = 0, okSell = 0;
      for(int k = 0; k < layers; k++)
      {
         double buyPx = ZSX_NormalizePrice(m_symbol, ask + offset + k * step);
         double buySL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx - slDist) : 0.0;
         double buyTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, buyPx + tpDist) : 0.0;
         if(trade.BuyStop(lot, buyPx, m_symbol, buySL, buyTP, ORDER_TIME_GTC, 0, StringFormat("ZSX-BS%d", k + 1)))
            okBuy++;

         double sellPx = ZSX_NormalizePrice(m_symbol, bid - offset - k * step);
         double sellSL = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx + slDist) : 0.0;
         double sellTP = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, sellPx - tpDist) : 0.0;
         if(trade.SellStop(lot, sellPx, m_symbol, sellSL, sellTP, ORDER_TIME_GTC, 0, StringFormat("ZSX-SS%d", k + 1)))
            okSell++;
      }

      if(okBuy > 0 || okSell > 0)
      {
         m_pendingPlacedTime = now;
         if(p.h1CycleEnabled && h1Bar > 0)
            m_lastH1PlacedBar = h1Bar;
         ScanPendings();
         m_hudPhase = StringFormat("GRID SIAP (%dBS/%dSS)", okBuy, okSell);
         PrintFormat("[ZS-X Stop Grid] Pasang %d BUY STOP & %d SELL STOP (Lot %.2f, Offset %.1fp, Step %.1fp | H1:%s)",
                     okBuy, okSell, lot, p.entryOffsetPips, p.gridStepPips, p.h1CycleEnabled ? "ON" : "OFF");
      }
   }
};

#endif
