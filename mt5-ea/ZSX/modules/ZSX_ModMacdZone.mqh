//+------------------------------------------------------------------+
//|                                              ZSX_ModMacdZone.mqh |
//|   ZS-X MACD ZONE 5/10/85/90 ENGINE v7.00 (Normalized 0-100)      |
//|  - MACD(12,26,9) dinormalisasi simetris 0-100 (MACD 0 = 50.00)   |
//|  - BUY  : <= 10 & <= 5  -> Market BUY + Pending BUY LIMIT        |
//|  - SELL : >= 85 & >= 90 -> Market SELL + Pending SELL LIMIT      |
//|  - TP   : Kembali ke garis tengah 50 & profit > minProfitMoney   |
//|  - Live (shift 0), anti-spam per level, bersih pending otomatis  |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_MACD_ZONE_MQH__
#define __ZSX_MOD_MACD_ZONE_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModMacdZone
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_macdH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cFast;
   int             m_cSlow;
   int             m_cSig;
   datetime        m_lastCloseTime;
   datetime        m_lastAttemptTime;
   bool            m_buy10Done;
   bool            m_buy5Done;
   bool            m_sell85Done;
   bool            m_sell90Done;
   double          m_buyLimitPrice;
   double          m_sellLimitPrice;
   double          m_hudScaled;
   double          m_hudRawMain;
   string          m_hudPhase;

   void ReleaseHandle()
   {
      if(m_macdH != INVALID_HANDLE)
      {
         IndicatorRelease(m_macdH);
         m_macdH = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXMacdZoneParams &p)
   {
      ENUM_TIMEFRAMES tf   = MinutesToTimeframe(p.timeframeMinutes);
      int             fast = MathMax(2, p.fastEMA);
      int             slow = MathMax(fast + 1, p.slowEMA);
      int             sig  = MathMax(2, p.signalSMA);

      if(m_macdH == INVALID_HANDLE || tf != m_cTF || fast != m_cFast || slow != m_cSlow || sig != m_cSig)
      {
         ReleaseHandle();
         m_macdH = iMACD(m_symbol, tf, fast, slow, sig, PRICE_CLOSE);
         m_cTF   = tf;
         m_cFast = fast;
         m_cSlow = slow;
         m_cSig  = sig;
      }
      return (m_macdH != INVALID_HANDLE);
   }

   void ResetCycleFlags()
   {
      m_buy10Done  = false;
      m_buy5Done   = false;
      m_sell85Done = false;
      m_sell90Done = false;
   }

   void ScanPositions(const ENUM_POSITION_TYPE side,
                      int &posCount,
                      double &totalPL,
                      double &lowestOpen,
                      double &highestOpen) const
   {
      posCount    = 0;
      totalPL     = 0.0;
      lowestOpen  = 0.0;
      highestOpen = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double px = PositionGetDouble(POSITION_PRICE_OPEN);
         double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         if(posCount == 0)
         {
            lowestOpen  = px;
            highestOpen = px;
         }
         else
         {
            if(px < lowestOpen)  lowestOpen  = px;
            if(px > highestOpen) highestOpen = px;
         }
         posCount++;
         totalPL += pl;
      }
   }

   void ScanLimits(int &buyLimCnt,
                   int &sellLimCnt,
                   double &buyLimLow,
                   double &buyLimHigh,
                   double &sellLimLow,
                   double &sellLimHigh)
   {
      buyLimCnt   = 0;
      sellLimCnt  = 0;
      buyLimLow   = 0.0;
      buyLimHigh  = 0.0;
      sellLimLow  = 0.0;
      sellLimHigh = 0.0;

      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0 || OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         double px = OrderGetDouble(ORDER_PRICE_OPEN);
         if(ot == ORDER_TYPE_BUY_LIMIT)
         {
            if(buyLimCnt == 0) { buyLimLow = px; buyLimHigh = px; }
            else { if(px < buyLimLow) buyLimLow = px; if(px > buyLimHigh) buyLimHigh = px; }
            buyLimCnt++;
         }
         else if(ot == ORDER_TYPE_SELL_LIMIT)
         {
            if(sellLimCnt == 0) { sellLimLow = px; sellLimHigh = px; }
            else { if(px < sellLimLow) sellLimLow = px; if(px > sellLimHigh) sellLimHigh = px; }
            sellLimCnt++;
         }
      }

      // Harga limit terdekat ke market ditampilkan di dashboard
      m_buyLimitPrice  = buyLimHigh;
      m_sellLimitPrice = sellLimLow;
   }

   int DeleteSideLimits(CTrade &trade, const ENUM_ORDER_TYPE targetType)
   {
      int del = 0;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0 || OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         if((ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE) != targetType) continue;
         if(trade.OrderDelete(tk)) del++;
      }
      return del;
   }

   int CloseSide(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;
         if(trade.PositionClose(tk)) closed++;
      }
      return closed;
   }

   bool PlaceBuyBundle(CTrade &trade,
                       const double lot,
                       const int limitLayers,
                       const double stepUSD,
                       const int maxTotal,
                       const int curPosCnt,
                       const int curPendCnt,
                       const double anchorPrice,
                       const string tag)
   {
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      int    room    = maxTotal - (curPosCnt + curPendCnt);
      if(room <= 0)
         return false;

      bool anyOk = false;
      if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-MC-%s", tag)))
      {
         anyOk = true;
         room--;
      }

      int    toPlace = MathMin(MathMax(0, limitLayers), room);
      double startPx = (anchorPrice > 0.0 && anchorPrice < ask) ? anchorPrice : ask;
      int    placed  = 0;

      for(int k = 1; k <= toPlace; k++)
      {
         double rawPx = startPx - k * stepUSD;
         if(rawPx > ask - minDist)
            rawPx = ask - minDist - (k - 1) * stepUSD;
         double limPx = ZSX_NormalizePrice(m_symbol, rawPx);
         if(limPx <= 0.0 || limPx >= ask - minDist)
            continue;

         if(trade.BuyLimit(lot, limPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, StringFormat("ZSX-MC-%sL%d", tag, k)))
         {
            anyOk = true;
            placed++;
         }
      }

      PrintFormat("[ZS-X MACD ZONE] %s! Market=%s + %d BUY LIMIT (Step %.2f USD | Lot %.2f)",
                  tag, anyOk ? "OK" : "FAIL", placed, stepUSD, lot);
      return anyOk;
   }

   bool PlaceSellBundle(CTrade &trade,
                        const double lot,
                        const int limitLayers,
                        const double stepUSD,
                        const int maxTotal,
                        const int curPosCnt,
                        const int curPendCnt,
                        const double anchorPrice,
                        const string tag)
   {
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double minDist = ZSX_MinStopDistance(m_symbol);
      int    room    = maxTotal - (curPosCnt + curPendCnt);
      if(room <= 0)
         return false;

      bool anyOk = false;
      if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-MC-%s", tag)))
      {
         anyOk = true;
         room--;
      }

      int    toPlace = MathMin(MathMax(0, limitLayers), room);
      double startPx = (anchorPrice > 0.0 && anchorPrice > bid) ? anchorPrice : bid;
      int    placed  = 0;

      for(int k = 1; k <= toPlace; k++)
      {
         double rawPx = startPx + k * stepUSD;
         if(rawPx < bid + minDist)
            rawPx = bid + minDist + (k - 1) * stepUSD;
         double limPx = ZSX_NormalizePrice(m_symbol, rawPx);
         if(limPx <= 0.0 || limPx <= bid + minDist)
            continue;

         if(trade.SellLimit(lot, limPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, StringFormat("ZSX-MC-%sL%d", tag, k)))
         {
            anyOk = true;
            placed++;
         }
      }

      PrintFormat("[ZS-X MACD ZONE] %s! Market=%s + %d SELL LIMIT (Step %.2f USD | Lot %.2f)",
                  tag, anyOk ? "OK" : "FAIL", placed, stepUSD, lot);
      return anyOk;
   }

public:
   CModMacdZone()
      : m_symbol(""), m_magic(0), m_macdH(INVALID_HANDLE),
        m_cTF(PERIOD_M15), m_cFast(0), m_cSlow(0), m_cSig(0),
        m_lastCloseTime(0), m_lastAttemptTime(0),
        m_buy10Done(false), m_buy5Done(false), m_sell85Done(false), m_sell90Done(false),
        m_buyLimitPrice(0.0), m_sellLimitPrice(0.0),
        m_hudScaled(50.0), m_hudRawMain(0.0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol          = sym;
      m_magic           = magic;
      m_lastCloseTime   = 0;
      m_lastAttemptTime = 0;
      m_buyLimitPrice   = 0.0;
      m_sellLimitPrice  = 0.0;
      m_hudScaled       = 50.0;
      m_hudRawMain      = 0.0;
      m_hudPhase        = "READY";
      ResetCycleFlags();
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   void ResetState()
   {
      m_lastCloseTime   = 0;
      m_lastAttemptTime = 0;
      m_buyLimitPrice   = 0.0;
      m_sellLimitPrice  = 0.0;
      m_hudPhase        = "RESET";
      ResetCycleFlags();
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   double GetBuyLimitPrice() const  { return m_buyLimitPrice; }
   double GetSellLimitPrice() const { return m_sellLimitPrice; }

   string GetHudLine() const
   {
      return StringFormat("MACD ZONE | S:%.1f (raw %.2f) | %s", m_hudScaled, m_hudRawMain, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXMacdZoneParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandle(p))
         return;

      int nBars = MathMax(20, MathMin(500, p.normBars));
      double mainBuf[];
      double sigBuf[];
      ArraySetAsSeries(mainBuf, true);
      ArraySetAsSeries(sigBuf, true);

      if(CopyBuffer(m_macdH, 0, 0, nBars, mainBuf) < nBars)
         return;
      if(CopyBuffer(m_macdH, 1, 0, nBars, sigBuf) < nBars)
         return;

      double absMax = 0.0;
      for(int i = 0; i < nBars; i++)
      {
         if(!MathIsValidNumber(mainBuf[i]) || !MathIsValidNumber(sigBuf[i]))
            continue;
         double a = MathAbs(mainBuf[i]);
         double b = MathAbs(sigBuf[i]);
         if(a > absMax) absMax = a;
         if(b > absMax) absMax = b;
      }
      if(absMax <= 1e-9 || !MathIsValidNumber(mainBuf[0]))
         return;

      double rawMain   = mainBuf[0];
      double scaledVal = 50.0 + (rawMain / absMax) * 50.0;
      if(scaledVal < 0.0)   scaledVal = 0.0;
      if(scaledVal > 100.0) scaledVal = 100.0;

      m_hudRawMain = rawMain;
      m_hudScaled  = scaledVal;

      int    buyCnt = 0, sellCnt = 0, buyLimCnt = 0, sellLimCnt = 0;
      double buyPL = 0.0, sellPL = 0.0;
      double buyLow = 0.0, buyHigh = 0.0, sellLow = 0.0, sellHigh = 0.0;
      double bLimLow = 0.0, bLimHigh = 0.0, sLimLow = 0.0, sLimHigh = 0.0;
      ScanPositions(POSITION_TYPE_BUY,  buyCnt,  buyPL,  buyLow,  buyHigh);
      ScanPositions(POSITION_TYPE_SELL, sellCnt, sellPL, sellLow, sellHigh);
      ScanLimits(buyLimCnt, sellLimCnt, bLimLow, bLimHigh, sLimLow, sLimHigh);

      datetime now = TimeCurrent();
      double minProf = MathMax(0.0, p.minProfitMoney);

      // 1. TP BASKET DI GARIS TENGAH (50) — selalu aktif termasuk Mode Aman!
      if(buyCnt > 0 && scaledVal >= p.tpLevel && buyPL > minProf)
      {
         int del = DeleteSideLimits(trade, ORDER_TYPE_BUY_LIMIT);
         int cls = CloseSide(trade, POSITION_TYPE_BUY);
         ResetCycleFlags();
         m_lastCloseTime = now;
         m_buyLimitPrice = 0.0;
         m_hudPhase = StringFormat("TP BUY %dL (+%.2f)", cls, buyPL);
         PrintFormat("[ZS-X MACD ZONE] TP BUY! Scaled=%.1f >= %.1f | %d pos ditutup, %d limit dihapus | Profit +%.2f",
                     scaledVal, p.tpLevel, cls, del, buyPL);
         return;
      }

      if(sellCnt > 0 && scaledVal <= p.tpLevel && sellPL > minProf)
      {
         int del = DeleteSideLimits(trade, ORDER_TYPE_SELL_LIMIT);
         int cls = CloseSide(trade, POSITION_TYPE_SELL);
         ResetCycleFlags();
         m_lastCloseTime  = now;
         m_sellLimitPrice = 0.0;
         m_hudPhase = StringFormat("TP SELL %dL (+%.2f)", cls, sellPL);
         PrintFormat("[ZS-X MACD ZONE] TP SELL! Scaled=%.1f <= %.1f | %d pos ditutup, %d limit dihapus | Profit +%.2f",
                     scaledVal, p.tpLevel, cls, del, sellPL);
         return;
      }

      // Bersihkan pending yatim bila semua posisi sudah tertutup / MACD kembali ke tengah
      if(buyCnt == 0 && sellCnt == 0)
      {
         bool closedAfterEntry = (m_lastCloseTime >= m_lastAttemptTime);
         bool buyMissed  = (buyLimCnt > 0 && scaledVal >= p.tpLevel);
         bool sellMissed = (sellLimCnt > 0 && scaledVal <= p.tpLevel);
         if((buyLimCnt > 0 || sellLimCnt > 0) && (closedAfterEntry || buyMissed || sellMissed))
         {
            DeleteSideLimits(trade, ORDER_TYPE_BUY_LIMIT);
            DeleteSideLimits(trade, ORDER_TYPE_SELL_LIMIT);
            m_buyLimitPrice  = 0.0;
            m_sellLimitPrice = 0.0;
            buyLimCnt        = 0;
            sellLimCnt       = 0;
            ResetCycleFlags();
         }
         else if(buyLimCnt == 0 && sellLimCnt == 0)
         {
            ResetCycleFlags();
         }
      }
      else
      {
         // Re-arm flag jika MACD sempat kembali ke garis tengah saat basket belum profit
         if(buyCnt > 0 && scaledVal >= p.tpLevel)   { m_buy10Done = false; m_buy5Done = false; }
         if(sellCnt > 0 && scaledVal <= p.tpLevel)  { m_sell85Done = false; m_sell90Done = false; }
      }

      if(manageOnly)
      {
         m_hudPhase = (buyCnt + sellCnt > 0)
                      ? StringFormat("MODE AMAN (%dL -> TP %.0f)", buyCnt + sellCnt, p.tpLevel)
                      : "MODE AMAN";
         return;
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      double lot      = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      int    limLay   = MathMax(0, MathMin(15, p.limitLayers));
      double stepUSD  = MathMax(0.05, p.limitStepUSD);
      int    maxTot   = MathMax(1, MathMin(30, p.maxTotalLayers));
      bool   retryOk  = (now >= m_lastAttemptTime + 3);

      // 2. ZONA BUY: garis 10 & garis 5 -> Market BUY + Pending BUY LIMIT
      if(sellCnt == 0 && sellLimCnt == 0)
      {
         if(buyCnt == 0 && now < m_lastCloseTime + MathMax(0, p.cooldownSec) &&
            (scaledVal <= p.buyLevel || scaledVal <= p.deepBuyLevel))
         {
            m_hudPhase = "COOLDOWN";
            return;
         }

         double buyAnchor = 0.0;
         if(buyCnt > 0 && buyLimCnt > 0) buyAnchor = MathMin(buyLow, bLimLow);
         else if(buyCnt > 0)             buyAnchor = buyLow;
         else if(buyLimCnt > 0)          buyAnchor = bLimLow;

         if(scaledVal <= p.buyLevel && !m_buy10Done && retryOk)
         {
            m_lastAttemptTime = now;
            if(PlaceBuyBundle(trade, lot, limLay, stepUSD, maxTot, buyCnt, buyLimCnt, buyAnchor, "B10"))
               m_buy10Done = true;
            else if(buyCnt + buyLimCnt >= maxTot)
               m_buy10Done = true;
            m_hudPhase = StringFormat("BUY @%.0f (S:%.1f)", p.buyLevel, scaledVal);
            return;
         }

         if(scaledVal <= p.deepBuyLevel && !m_buy5Done && retryOk)
         {
            m_lastAttemptTime = now;
            if(PlaceBuyBundle(trade, lot, limLay, stepUSD, maxTot, buyCnt, buyLimCnt, buyAnchor, "B5"))
               m_buy5Done = true;
            else if(buyCnt + buyLimCnt >= maxTot)
               m_buy5Done = true;
            m_hudPhase = StringFormat("BUY @%.0f (S:%.1f)", p.deepBuyLevel, scaledVal);
            return;
         }
      }

      // 3. ZONA SELL: garis 85 & garis 90 -> Market SELL + Pending SELL LIMIT
      if(buyCnt == 0 && buyLimCnt == 0)
      {
         if(sellCnt == 0 && now < m_lastCloseTime + MathMax(0, p.cooldownSec) &&
            (scaledVal >= p.sellLevel || scaledVal >= p.deepSellLevel))
         {
            m_hudPhase = "COOLDOWN";
            return;
         }

         double sellAnchor = 0.0;
         if(sellCnt > 0 && sellLimCnt > 0) sellAnchor = MathMax(sellHigh, sLimHigh);
         else if(sellCnt > 0)              sellAnchor = sellHigh;
         else if(sellLimCnt > 0)           sellAnchor = sLimHigh;

         if(scaledVal >= p.sellLevel && !m_sell85Done && retryOk)
         {
            m_lastAttemptTime = now;
            if(PlaceSellBundle(trade, lot, limLay, stepUSD, maxTot, sellCnt, sellLimCnt, sellAnchor, "S85"))
               m_sell85Done = true;
            else if(sellCnt + sellLimCnt >= maxTot)
               m_sell85Done = true;
            m_hudPhase = StringFormat("SELL @%.0f (S:%.1f)", p.sellLevel, scaledVal);
            return;
         }

         if(scaledVal >= p.deepSellLevel && !m_sell90Done && retryOk)
         {
            m_lastAttemptTime = now;
            if(PlaceSellBundle(trade, lot, limLay, stepUSD, maxTot, sellCnt, sellLimCnt, sellAnchor, "S90"))
               m_sell90Done = true;
            else if(sellCnt + sellLimCnt >= maxTot)
               m_sell90Done = true;
            m_hudPhase = StringFormat("SELL @%.0f (S:%.1f)", p.deepSellLevel, scaledVal);
            return;
         }
      }

      if(buyCnt > 0)
         m_hudPhase = StringFormat("BUY %dL+%dLM (PL %.2f -> TP %.0f)", buyCnt, buyLimCnt, buyPL, p.tpLevel);
      else if(sellCnt > 0)
         m_hudPhase = StringFormat("SELL %dL+%dLM (PL %.2f -> TP %.0f)", sellCnt, sellLimCnt, sellPL, p.tpLevel);
      else
         m_hudPhase = StringFormat("TUNGGU (<=%.0f/%.0f | >=%.0f/%.0f)",
                                   p.buyLevel, p.deepBuyLevel, p.sellLevel, p.deepSellLevel);
   }
};

#endif
