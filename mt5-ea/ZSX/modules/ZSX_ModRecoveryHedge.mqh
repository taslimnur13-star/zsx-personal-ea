//+------------------------------------------------------------------+
//|                                       ZSX_ModRecoveryHedge.mqh   |
//|     Modul 4: Instant Takeover Hedge Lock + Profit Step-Trim      |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODRECOVERYHEDGE_MQH__
#define __ZSX_MODRECOVERYHEDGE_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModRecoveryHedge
{
private:
   string   m_symbol;
   long     m_magic;
   datetime m_lastHedgeTime;

   void AnalyzePortfolio(int &buyCount,
                         int &sellCount,
                         double &buyLots,
                         double &sellLots,
                         double &buyPL,
                         double &sellPL,
                         ulong &worstBuyTicket,
                         double &worstBuyPL,
                         ulong &worstSellTicket,
                         double &worstSellPL)
   {
      buyCount        = 0;
      sellCount       = 0;
      buyLots         = 0.0;
      sellLots        = 0.0;
      buyPL           = 0.0;
      sellPL          = 0.0;
      worstBuyTicket  = 0;
      worstBuyPL      = 0.0;
      worstSellTicket = 0;
      worstSellPL     = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double vol = PositionGetDouble(POSITION_VOLUME);
         double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(ptype == POSITION_TYPE_BUY)
         {
            buyCount++;
            buyLots += vol;
            buyPL   += pl;
            if(pl < worstBuyPL)
            {
               worstBuyPL     = pl;
               worstBuyTicket = ticket;
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            sellCount++;
            sellLots += vol;
            sellPL   += pl;
            if(pl < worstSellPL)
            {
               worstSellPL     = pl;
               worstSellTicket = ticket;
            }
         }
      }
   }

public:
   CModRecoveryHedge() : m_symbol(""), m_magic(0), m_lastHedgeTime(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastHedgeTime = 0;
   }

   void OnTick(CTrade &trade,
               const ZSXRecoveryParams &p,
               const bool manageOnly,
               const bool spreadOk,
               double &trimProfitPool)
   {
      int    buyCount = 0, sellCount = 0;
      double buyLots = 0.0, sellLots = 0.0;
      double buyPL = 0.0, sellPL = 0.0;
      ulong  worstBuyTicket = 0, worstSellTicket = 0;
      double worstBuyPL = 0.0, worstSellPL = 0.0;

      AnalyzePortfolio(buyCount, sellCount, buyLots, sellLots, buyPL, sellPL,
                       worstBuyTicket, worstBuyPL, worstSellTicket, worstSellPL);

      int totalOpen = buyCount + sellCount;
      if(totalOpen == 0)
      {
         trimProfitPool = 0.0;
         return;
      }

      double totalPL = buyPL + sellPL;

      // 1. RECOVERY BASKET EXIT: jika gabungan floating + pool sudah surplus target -> tutup semua!
      if(totalPL >= p.basketExitProfit || (totalPL + trimProfitPool >= p.basketExitProfit && trimProfitPool > 0.0))
      {
         int closed = ZSX_CloseAllPositions(trade, m_symbol, m_magic);
         if(closed > 0)
         {
            PrintFormat("[ZS-X Recovery] Basket Exit tercapai! Floating=%.2f Pool=%.2f -> %d posisi ditutup.",
                        totalPL, trimProfitPool, closed);
            trimProfitPool = 0.0;
         }
         return;
      }

      // 2. STEP-TRIM: pakai profit dari kolam hedge untuk mencicil 1 layer minus terdalam
      ulong  worstTicket = (worstBuyPL <= worstSellPL) ? worstBuyTicket : worstSellTicket;
      double worstPL     = (worstBuyPL <= worstSellPL) ? worstBuyPL     : worstSellPL;

      if(worstTicket > 0 && worstPL < 0.0 && trimProfitPool > 0.0)
      {
         double needed = MathAbs(worstPL) + MathMax(0.0, p.trimBufferAmount);
         if(trimProfitPool >= needed)
         {
            if(trade.PositionClose(worstTicket))
            {
               trimProfitPool -= MathAbs(worstPL);
               if(trimProfitPool < 0.0) trimProfitPool = 0.0;
               PrintFormat("[ZS-X Recovery Trim] Pangkas layer #%I64u (%.2f). Sisa pool: %.2f",
                           worstTicket, worstPL, trimProfitPool);
               return;
            }
         }
      }

      // Di mode manageOnly (Mode Aman / Graceful Switch), tidak membuka order hedge baru
      if(manageOnly || !spreadOk)
         return;

      // 3. KONTROL HEDGE LOCK (hanya jika total floating melewati ambang trigger)
      if(totalPL > -MathAbs(p.triggerLossAmount))
         return;

      datetime now = TimeCurrent();
      if(now - m_lastHedgeTime < MathMax(5, p.hedgeCooldownSec))
         return;

      double ratio   = MathMax(0.10, MathMin(1.00, p.hedgeRatio));
      double minLot  = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      int    maxHdg  = MathMax(1, p.maxHedgeOrders);

      // Kasus A: Terjebak dominan BUY (BUY minus & volume BUY > SELL) -> buka Hedge SELL
      if(buyLots > sellLots && buyPL < 0.0 && sellCount < maxHdg)
      {
         double targetSellLots = buyLots * ratio;
         double needLots       = targetSellLots - sellLots;
         if(needLots >= minLot)
         {
            if(p.maxHedgeLot > 0.0 && needLots > p.maxHedgeLot)
               needLots = p.maxHedgeLot;
            double lot = ZSX_NormalizeLots(m_symbol, needLots);

            double tp = (p.hedgeTpUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, bid - p.hedgeTpUSD) : 0.0;
            double sl = (p.hedgeSlUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, ask + p.hedgeSlUSD) : 0.0;
            if(tp > 0.0 && tp > bid - minDist) tp = 0.0;
            if(sl > 0.0 && sl < ask + minDist) sl = 0.0;

            if(trade.Sell(lot, m_symbol, 0.0, sl, tp, "ZSX-REC-HDG-S"))
            {
               m_lastHedgeTime = now;
               PrintFormat("[ZS-X Recovery] Buka Hedge SELL %.2f lot (BUY=%.2f vs SELL=%.2f)", lot, buyLots, sellLots);
            }
         }
      }
      // Kasus B: Terjebak dominan SELL (SELL minus & volume SELL > BUY) -> buka Hedge BUY
      else if(sellLots > buyLots && sellPL < 0.0 && buyCount < maxHdg)
      {
         double targetBuyLots = sellLots * ratio;
         double needLots      = targetBuyLots - buyLots;
         if(needLots >= minLot)
         {
            if(p.maxHedgeLot > 0.0 && needLots > p.maxHedgeLot)
               needLots = p.maxHedgeLot;
            double lot = ZSX_NormalizeLots(m_symbol, needLots);

            double tp = (p.hedgeTpUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, ask + p.hedgeTpUSD) : 0.0;
            double sl = (p.hedgeSlUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, bid - p.hedgeSlUSD) : 0.0;
            if(tp > 0.0 && tp < ask + minDist) tp = 0.0;
            if(sl > 0.0 && sl > bid - minDist) sl = 0.0;

            if(trade.Buy(lot, m_symbol, 0.0, sl, tp, "ZSX-REC-HDG-B"))
            {
               m_lastHedgeTime = now;
               PrintFormat("[ZS-X Recovery] Buka Hedge BUY %.2f lot (SELL=%.2f vs BUY=%.2f)", lot, sellLots, buyLots);
            }
         }
      }
   }
};

#endif
