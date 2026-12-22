//+------------------------------------------------------------------+
//|                                               ZSX_ModRsi999.mqh  |
//|     ZS-X RSI 99-9 ENGINE v6.40 (Re-Entry Cycle + Trailing TP)    |
//|  - BUY  : RSI <= 5 entry -> naik >= 50 (reset) -> turun <= 1     |
//|           langsung re-entry BUY lagi (ulang terus s/d maxLayers) |
//|  - SELL : RSI >= 95 entry -> turun <= 50 (reset) -> naik >= 99   |
//|           langsung re-entry SELL lagi (ulang terus s/d maxLayers)|
//|  - EXIT : Jika SEMUA posisi profit & >= trailStartPips dari BEP, |
//|           TP & SL+ aktif mengikuti profit (jarak trailDistance)  |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_RSI_999_MQH__
#define __ZSX_MOD_RSI_999_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModRsi999
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cRsiPer;
   datetime        m_lastCloseTime;
   datetime        m_lastEntryTime;
   bool            m_buyArmed;       // True setelah RSI naik >= rsiResetLevel saat pegang BUY
   bool            m_sellArmed;      // True setelah RSI turun <= rsiResetLevel saat pegang SELL
   bool            m_trailingActive; // True saat semua posisi profit & Trailing TP/SL+ aktif
   double          m_hudRsi;
   string          m_hudPhase;

   void ReleaseHandle()
   {
      if(m_rsiH != INVALID_HANDLE) { IndicatorRelease(m_rsiH); m_rsiH = INVALID_HANDLE; }
   }

   bool EnsureHandle(const ZSXRsi999Params &p)
   {
      ENUM_TIMEFRAMES tf     = MinutesToTimeframe(p.timeframeMinutes);
      int             rsiPer = MathMax(2, p.rsiPeriod);

      if(m_rsiH == INVALID_HANDLE || tf != m_cTF || rsiPer != m_cRsiPer)
      {
         ReleaseHandle();
         m_rsiH    = iRSI(m_symbol, tf, rsiPer, PRICE_CLOSE);
         m_cTF     = tf;
         m_cRsiPer = rsiPer;
      }
      return (m_rsiH != INVALID_HANDLE);
   }

   void ScanSide(const ENUM_POSITION_TYPE side, int &posCount, double &totalLots, double &avgPrice, double &totalPL)
   {
      posCount  = 0;
      totalLots = 0.0;
      avgPrice  = 0.0;
      totalPL   = 0.0;
      double weightedSum = 0.0;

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

         posCount++;
         totalLots   += vol;
         totalPL     += pl;
         weightedSum += px * vol;
      }

      if(totalLots > 0.0)
         avgPrice = weightedSum / totalLots;
   }

   void ClearSideStops(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double sl = PositionGetDouble(POSITION_SL);
         double tp = PositionGetDouble(POSITION_TP);
         if(sl != 0.0 || tp != 0.0)
            trade.PositionModify(tk, 0.0, 0.0);
      }
      m_trailingActive = false;
   }

   void ApplyTrailingStops(CTrade &trade,
                           const ENUM_POSITION_TYPE side,
                           const double bid,
                           const double ask,
                           const double pt,
                           const double minDist,
                           const double candSL,
                           const double targetTP)
   {
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         double newSL  = currSL;
         double newTP  = currTP;

         if(side == POSITION_TYPE_BUY)
         {
            if(candSL > 0.0 && candSL <= bid - minDist && (currSL == 0.0 || candSL > currSL + 2.0 * pt))
               newSL = candSL;
            if(targetTP > 0.0 && targetTP >= bid + minDist && (currTP == 0.0 || targetTP > currTP + 2.0 * pt))
               newTP = targetTP;
         }
         else
         {
            if(candSL > 0.0 && candSL >= ask + minDist && (currSL == 0.0 || candSL < currSL - 2.0 * pt))
               newSL = candSL;
            if(targetTP > 0.0 && targetTP <= ask - minDist && (currTP == 0.0 || targetTP < currTP - 2.0 * pt))
               newTP = targetTP;
         }

         if(newSL != currSL || newTP != currTP)
            trade.PositionModify(tk, newSL, newTP);
      }
   }

   void ManageBasketTrailingTP(CTrade &trade,
                               const ZSXRsi999Params &p,
                               const ENUM_POSITION_TYPE side,
                               const int posCount,
                               const double avgPrice,
                               const double totalPL)
   {
      if(posCount == 0 || avgPrice <= 0.0)
         return;

      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double startDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.trailStartPips));
      double trailDist = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.trailDistancePips));
      if(trailDist < minDist) trailDist = minDist;

      double gainDist = (side == POSITION_TYPE_BUY) ? (bid - avgPrice) : (avgPrice - ask);

      // Wajib SEMUA posisi gabungan sudah profit bersih sebelum Trailing TP/SL+ aktif
      if(!m_trailingActive && (totalPL <= 0.0 || gainDist < startDist))
         return;

      m_trailingActive = true;
      double candSL   = 0.0;
      double targetTP = 0.0;

      if(side == POSITION_TYPE_BUY)
      {
         double floorSL = avgPrice + MathMax(2.0 * pt, minDist * 0.2);
         candSL = bid - trailDist;
         if(candSL < floorSL) candSL = floorSL;
         if(candSL > bid - minDist) candSL = bid - minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         targetTP = bid + trailDist;
         if(targetTP < bid + minDist) targetTP = bid + minDist;
         targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         m_hudPhase = StringFormat("TRAIL PROFIT BUY (%dL | +%.2f)", posCount, totalPL);
      }
      else
      {
         double floorSL = avgPrice - MathMax(2.0 * pt, minDist * 0.2);
         candSL = ask + trailDist;
         if(candSL > floorSL) candSL = floorSL;
         if(candSL < ask + minDist) candSL = ask + minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         targetTP = ask - trailDist;
         if(targetTP > ask - minDist) targetTP = ask - minDist;
         targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         m_hudPhase = StringFormat("TRAIL PROFIT SELL (%dL | +%.2f)", posCount, totalPL);
      }

      ApplyTrailingStops(trade, side, bid, ask, pt, minDist, candSL, targetTP);
   }

public:
   CModRsi999()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_cTF(PERIOD_M1), m_cRsiPer(0),
        m_lastCloseTime(0), m_lastEntryTime(0),
        m_buyArmed(false), m_sellArmed(false), m_trailingActive(false),
        m_hudRsi(50.0), m_hudPhase("STANDBY")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol         = sym;
      m_magic          = magic;
      m_lastCloseTime  = 0;
      m_lastEntryTime  = 0;
      m_buyArmed       = false;
      m_sellArmed      = false;
      m_trailingActive = false;
      m_hudRsi         = 50.0;
      m_hudPhase       = "READY";
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   void ResetState()
   {
      m_lastCloseTime  = 0;
      m_lastEntryTime  = 0;
      m_buyArmed       = false;
      m_sellArmed      = false;
      m_trailingActive = false;
      m_hudPhase       = "RESET";
   }

   void OnDealClosed()
   {
      m_lastCloseTime = TimeCurrent();
   }

   string GetHudLine() const
   {
      int rsiShow = (m_cRsiPer > 0) ? m_cRsiPer : 3;
      return StringFormat("RSI 99-9 | RSI(%d): %.1f | %s", rsiShow, m_hudRsi, m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXRsi999Params &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandle(p))
         return;

      double rsiBuf[1];
      if(CopyBuffer(m_rsiH, 0, 0, 1, rsiBuf) < 1)
         return;
      double rsiVal = rsiBuf[0];
      if(!MathIsValidNumber(rsiVal) || rsiVal < 0.0 || rsiVal > 100.0)
         return;
      m_hudRsi = rsiVal;

      int    buyCnt = 0, sellCnt = 0;
      double buyLots = 0.0, sellLots = 0.0, buyAvg = 0.0, sellAvg = 0.0, buyPL = 0.0, sellPL = 0.0;
      ScanSide(POSITION_TYPE_BUY,  buyCnt,  buyLots,  buyAvg,  buyPL);
      ScanSide(POSITION_TYPE_SELL, sellCnt, sellLots, sellAvg, sellPL);

      datetime now = TimeCurrent();

      // Reset state jika semua posisi sudah tertutup
      if(buyCnt == 0 && sellCnt == 0)
      {
         m_buyArmed       = false;
         m_sellArmed      = false;
         m_trailingActive = false;
      }

      // 1. KAWAL TRAILING TP & SL+ (selalu aktif termasuk saat Mode Aman!)
      if(buyCnt > 0)
         ManageBasketTrailingTP(trade, p, POSITION_TYPE_BUY, buyCnt, buyAvg, buyPL);
      if(sellCnt > 0)
         ManageBasketTrailingTP(trade, p, POSITION_TYPE_SELL, sellCnt, sellAvg, sellPL);

      if(manageOnly)
      {
         if(buyCnt == 0 && sellCnt == 0)
            m_hudPhase = "MODE AMAN";
         return;
      }

      int    maxLay = MathMax(1, MathMin(30, p.maxLayers));
      double lot    = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));

      // 2. SIKLUS RE-ENTRY BUY:
      //    Setelah posisi BUY terbuka -> tunggu RSI naik >= rsiResetLevel (50) -> re-arm -> turun <= rsiBuyReentryLevel (1) buka lagi!
      if(buyCnt > 0)
      {
         if(rsiVal >= p.rsiResetLevel)
            m_buyArmed = true;

         if(!m_trailingActive && m_buyArmed && buyCnt < maxLay &&
            spreadOk && now >= m_lastEntryTime + 1 && rsiVal <= p.rsiBuyReentryLevel)
         {
            if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-B%d", buyCnt + 1)))
            {
               m_buyArmed      = false;
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_BUY);
               PrintFormat("[ZS-X RSI 99-9] RE-ENTRY BUY #%d/%d! RSI(%d)=%.1f <= %.1f | Lot %.2f",
                           buyCnt + 1, maxLay, p.rsiPeriod, rsiVal, p.rsiBuyReentryLevel, lot);
            }
            return;
         }

         if(!m_trailingActive)
         {
            m_hudPhase = m_buyArmed
                         ? StringFormat("BUY %dL ARMED -> TUNGGU <=%.0f", buyCnt, p.rsiBuyReentryLevel)
                         : StringFormat("BUY %dL -> RESET >=%.0f", buyCnt, p.rsiResetLevel);
         }
         return;
      }

      // 3. SIKLUS RE-ENTRY SELL:
      //    Setelah posisi SELL terbuka -> tunggu RSI turun <= rsiResetLevel (50) -> re-arm -> naik >= rsiSellReentryLevel (99) buka lagi!
      if(sellCnt > 0)
      {
         if(rsiVal <= p.rsiResetLevel)
            m_sellArmed = true;

         if(!m_trailingActive && m_sellArmed && sellCnt < maxLay &&
            spreadOk && now >= m_lastEntryTime + 1 && rsiVal >= p.rsiSellReentryLevel)
         {
            if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, StringFormat("ZSX-999-S%d", sellCnt + 1)))
            {
               m_sellArmed     = false;
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_SELL);
               PrintFormat("[ZS-X RSI 99-9] RE-ENTRY SELL #%d/%d! RSI(%d)=%.1f >= %.1f | Lot %.2f",
                           sellCnt + 1, maxLay, p.rsiPeriod, rsiVal, p.rsiSellReentryLevel, lot);
            }
            return;
         }

         if(!m_trailingActive)
         {
            m_hudPhase = m_sellArmed
                         ? StringFormat("SELL %dL ARMED -> TUNGGU >=%.0f", sellCnt, p.rsiSellReentryLevel)
                         : StringFormat("SELL %dL -> RESET <=%.0f", sellCnt, p.rsiResetLevel);
         }
         return;
      }

      // 4. ENTRY PERTAMA (0 posisi terbuka — real-time tick, tanpa tunggu close candle!)
      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      if(now < m_lastCloseTime + MathMax(0, p.cooldownSec))
      {
         m_hudPhase = "COOLDOWN";
         return;
      }

      if(rsiVal <= p.rsiBuyLevel)
      {
         if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-B1"))
         {
            m_buyArmed       = false;
            m_sellArmed      = false;
            m_trailingActive = false;
            m_lastEntryTime  = now;
            m_hudPhase       = "BUY #1 AKTIF";
            PrintFormat("[ZS-X RSI 99-9] ENTRY BUY #1! RSI(%d)=%.1f <= %.1f | Lot %.2f",
                        p.rsiPeriod, rsiVal, p.rsiBuyLevel, lot);
         }
         return;
      }

      if(rsiVal >= p.rsiSellLevel)
      {
         if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-999-S1"))
         {
            m_buyArmed       = false;
            m_sellArmed      = false;
            m_trailingActive = false;
            m_lastEntryTime  = now;
            m_hudPhase       = "SELL #1 AKTIF";
            PrintFormat("[ZS-X RSI 99-9] ENTRY SELL #1! RSI(%d)=%.1f >= %.1f | Lot %.2f",
                        p.rsiPeriod, rsiVal, p.rsiSellLevel, lot);
         }
         return;
      }

      m_hudPhase = StringFormat("TUNGGU RSI (<=%.0f BUY | >=%.0f SELL)", p.rsiBuyLevel, p.rsiSellLevel);
   }
};

#endif
