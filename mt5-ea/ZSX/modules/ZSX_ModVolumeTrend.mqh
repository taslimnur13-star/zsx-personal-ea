//+------------------------------------------------------------------+
//|                                          ZSX_ModVolumeTrend.mqh  |
//|  Modul 03: ZS-X VOLUME TREND                                     |
//|  - Volume Hijau (Bullish + Volume Kuat) -> BUY                   |
//|  - Volume Merah (Bearish + Volume Kuat) -> SELL                  |
//|  - Opsi Filter Tren EMA 21 (ON/OFF & periode bisa diganti-ganti) |
//|  - Profit Maximizer: Hard TP/SL + Auto Breakeven + Trailing Stop |
//|    + Auto-Close saat Volume Berbalik + Positive Pyramiding       |
//|  - Murni Pips -> langsung akurat di Demo IDR maupun Live Cent    |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODVOLUMETREND_MQH__
#define __ZSX_MODVOLUMETREND_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModVolumeTrend
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_emaHandle;
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedEmaPeriod;
   datetime        m_lastEvalBar;
   datetime        m_lastEntryTime;

   // Info live untuk ditampilkan pada HUD chart MT5
   string          m_hudVolState;
   double          m_hudVolRatio;
   string          m_hudEmaState;

   void ReleaseHandle()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXVolumeTrendParams &p)
   {
      ENUM_TIMEFRAMES tf  = MinutesToTimeframe(p.timeframeMinutes);
      int             per = MathMax(2, p.emaPeriod);
      if(m_emaHandle == INVALID_HANDLE || tf != m_cachedTF || per != m_cachedEmaPeriod)
      {
         ReleaseHandle();
         m_emaHandle       = iMA(m_symbol, tf, per, 0, MODE_EMA, PRICE_CLOSE);
         m_cachedTF        = tf;
         m_cachedEmaPeriod = per;
         m_lastEvalBar     = 0;
      }
      return (m_emaHandle != INVALID_HANDLE);
   }

   void ScanSide(const ENUM_POSITION_TYPE side, int &cnt, double &totalPL, double &extremeOpen)
   {
      cnt         = 0;
      totalPL     = 0.0;
      extremeOpen = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         if(cnt == 0)
            extremeOpen = openPx;
         else if(side == POSITION_TYPE_BUY && openPx > extremeOpen)
            extremeOpen = openPx;
         else if(side == POSITION_TYPE_SELL && openPx < extremeOpen)
            extremeOpen = openPx;

         cnt++;
         totalPL += pl;
      }
   }

   int CloseSideGuaranteed(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         closed += ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         int rem = 0; double dummyPL = 0.0, dummyPx = 0.0;
         ScanSide(side, rem, dummyPL, dummyPx);
         if(rem == 0)
            break;
      }
      return closed;
   }

   // Auto Breakeven (+kunci profit tipis) + Dynamic Trailing Stop agar profit bisa lari jauh
   void ManageBreakevenAndTrailing(CTrade &trade, const ZSXVolumeTrendParams &p)
   {
      if(p.beTriggerPips <= 0.0 && p.trailDistPips <= 0.0)
         return;

      double beTrig    = (p.beTriggerPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.beTriggerPips) : 0.0;
      double lockOff   = (p.beTriggerPips > 0.0) ? ZSX_PipsToPrice(m_symbol, MathMin(1.5, MathMax(0.5, p.beTriggerPips * 0.2))) : 0.0;
      double trailDist = (p.trailDistPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.trailDistPips) : 0.0;
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

      if(trailDist > 0.0 && trailDist < minDist)
         trailDist = minDist;

      double trailStart = MathMax(beTrig, trailDist);

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             currSL = PositionGetDouble(POSITION_SL);
         double             currTP = PositionGetDouble(POSITION_TP);

         if(ptype == POSITION_TYPE_BUY)
         {
            double gain   = bid - openPx;
            double candSL = 0.0;

            if(beTrig > 0.0 && gain >= beTrig)
               candSL = openPx + lockOff;

            if(trailDist > 0.0 && gain >= trailStart)
               candSL = MathMax(candSL, bid - trailDist);

            if(candSL > 0.0)
            {
               candSL = ZSX_NormalizePrice(m_symbol, candSL);
               if((currSL == 0.0 || candSL > currSL + 2.0 * pt) && candSL <= bid - minDist)
                  trade.PositionModify(ticket, candSL, currTP);
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double gain   = openPx - ask;
            double candSL = 0.0;

            if(beTrig > 0.0 && gain >= beTrig)
               candSL = openPx - lockOff;

            if(trailDist > 0.0 && gain >= trailStart)
            {
               double tSL = ask + trailDist;
               candSL = (candSL > 0.0) ? MathMin(candSL, tSL) : tSL;
            }

            if(candSL > 0.0)
            {
               candSL = ZSX_NormalizePrice(m_symbol, candSL);
               if((currSL == 0.0 || candSL < currSL - 2.0 * pt) && candSL >= ask + minDist)
                  trade.PositionModify(ticket, candSL, currTP);
            }
         }
      }
   }

public:
   CModVolumeTrend()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M5), m_cachedEmaPeriod(0),
        m_lastEvalBar(0), m_lastEntryTime(0),
        m_hudVolState("MENUNGGU"), m_hudVolRatio(1.0), m_hudEmaState("NETRAL") {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastEvalBar   = 0;
      m_lastEntryTime = 0;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   string GetHudLine() const
   {
      return StringFormat("Vol: %s (%.2fx Avg) | EMA: %s", m_hudVolState, m_hudVolRatio, m_hudEmaState);
   }

   void OnTick(CTrade &trade,
               const ZSXVolumeTrendParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      // 1. Selalu kawal Breakeven & Trailing Stop (baik mode Normal maupun Mode Aman)
      ManageBreakevenAndTrailing(trade, p);

      if(!EnsureHandle(p))
         return;

      if(manageOnly)
         return;

      // Evaluasi sinyal pada penutupan candle timeframe aktif (anti sinyal palsu tick acak)
      datetime barTime = iTime(m_symbol, m_cachedTF, 0);
      if(barTime == 0 || barTime == m_lastEvalBar)
         return;

      double emaBuf[1];
      if(CopyBuffer(m_emaHandle, 0, 1, 1, emaBuf) < 1)
         return;

      double open1  = iOpen(m_symbol,  m_cachedTF, 1);
      double high1  = iHigh(m_symbol,  m_cachedTF, 1);
      double low1   = iLow(m_symbol,   m_cachedTF, 1);
      double close1 = iClose(m_symbol, m_cachedTF, 1);
      double vol1   = (double)iVolume(m_symbol, m_cachedTF, 1);
      double vol2   = (double)iVolume(m_symbol, m_cachedTF, 2);

      if(close1 <= 0.0 || open1 <= 0.0 || vol1 <= 0.0)
         return;

      // Hitung rata-rata volume X candle sebelumnya (shift 2 .. volMaPeriod+1)
      int    maLen  = MathMax(2, MathMin(100, p.volMaPeriod));
      double volSum = 0.0;
      int    volCnt = 0;
      for(int i = 2; i < 2 + maLen; i++)
      {
         double vi = (double)iVolume(m_symbol, m_cachedTF, i);
         if(vi > 0.0) { volSum += vi; volCnt++; }
      }
      double avgVol   = (volCnt > 0) ? (volSum / (double)volCnt) : vol1;
      double volRatio = (avgVol > 0.0) ? (vol1 / avgVol) : 1.0;

      // Tandai candle ini sudah dievaluasi
      m_lastEvalBar = barTime;

      double ema1   = emaBuf[0];
      bool   emaUp  = (close1 > ema1);
      bool   emaDn  = (close1 < ema1);

      double range1    = high1 - low1;
      double body1     = MathAbs(close1 - open1);
      bool   validBody = (range1 > 0.0 && (body1 / range1) >= 0.20); // anti doji ragu-ragu

      // Kekuatan Volume:
      // - volMultiplier <= 0 : cukup volume naik dibanding candle sebelumnya (Vol[1] > Vol[2])
      // - volMultiplier > 0  : volume >= rata-rata * volMultiplier (misal 1.0x atau 1.3x Avg)
      bool volStrong = (p.volMultiplier <= 0.0) ? (vol1 > vol2) : (vol1 >= avgVol * p.volMultiplier);

      bool volHijau = (close1 > open1 && validBody && volStrong);
      bool volMerah = (close1 < open1 && validBody && volStrong);

      // Update status HUD live
      m_hudVolRatio = volRatio;
      m_hudVolState = volHijau ? "HIJAU" : (volMerah ? "MERAH" : "LEMAH");
      m_hudEmaState = emaUp ? "BULL (ATAS)" : (emaDn ? "BEAR (BAWAH)" : "NETRAL");

      int    buyCnt = 0, sellCnt = 0;
      double buyPL  = 0.0, sellPL = 0.0;
      double buyHigh = 0.0, sellLow = 0.0;
      ScanSide(POSITION_TYPE_BUY,  buyCnt,  buyPL,  buyHigh);
      ScanSide(POSITION_TYPE_SELL, sellCnt, sellPL, sellLow);

      // 2. AUTO-CLOSE SAAT VOLUME BERBALIK ARAH (amankan profit / potong dini sebelum tren balik)
      if(p.closeOnOpposite)
      {
         if(volMerah && buyCnt > 0)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            PrintFormat("[ZS-X Volume Trend] Volume MERAH (%.2fx Avg) -> Tutup %d posisi BUY (Net %.2f)",
                        volRatio, cls, buyPL);
            ScanSide(POSITION_TYPE_BUY, buyCnt, buyPL, buyHigh);
         }
         if(volHijau && sellCnt > 0)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            PrintFormat("[ZS-X Volume Trend] Volume HIJAU (%.2fx Avg) -> Tutup %d posisi SELL (Net %.2f)",
                        volRatio, cls, sellPL);
            ScanSide(POSITION_TYPE_SELL, sellCnt, sellPL, sellLow);
         }
      }

      if(!spreadOk)
         return;

      datetime now = TimeCurrent();
      if(now < m_lastEntryTime + MathMax(0, p.cooldownSec))
         return;

      // 3. SINYAL ENTRY (Volume Hijau = BUY, Volume Merah = SELL + Opsi Filter EMA 21)
      bool buySig  = volHijau && (!p.useEmaFilter || emaUp);
      bool sellSig = volMerah && (!p.useEmaFilter || emaDn);
      if(!buySig && !sellSig)
         return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      double lot       = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      double tpDist    = (p.tpPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.tpPips)) : 0.0;
      double slDist    = (p.slPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.slPips)) : 0.0;
      double addStep   = ZSX_PipsToPrice(m_symbol, MathMax(5.0, (p.beTriggerPips > 0.0 ? p.beTriggerPips : 8.0)));
      int    maxSide   = MathMax(1, MathMin(5, p.maxOpenPerSide));

      if(buySig)
      {
         // Positive Pyramiding: posisi ke-2+ HANYA dibuka jika posisi BUY sebelumnya sudah profit & harga lanjut naik
         bool canOpen = (buyCnt == 0) || (buyCnt < maxSide && buyPL > 0.0 && ask >= buyHigh + addStep);
         if(canOpen)
         {
            double sl = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, ask - slDist) : 0.0;
            double tp = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, ask + tpDist) : 0.0;
            if(sl > 0.0 && sl > bid - minDist) sl = ZSX_NormalizePrice(m_symbol, bid - minDist);

            string cmt = StringFormat("ZSX-VOL-B%d", buyCnt + 1);
            if(trade.Buy(lot, m_symbol, 0.0, sl, tp, cmt))
            {
               m_lastEntryTime = now;
               PrintFormat("[ZS-X Volume Trend] BUY #%d (%.2f lot) | Vol HIJAU %.2fx Avg | EMA(%d)=%.2f | SL=%.2f | TP=%.2f",
                           buyCnt + 1, lot, volRatio, p.emaPeriod, ema1, sl, tp);
            }
         }
      }
      else if(sellSig)
      {
         // Positive Pyramiding: posisi ke-2+ HANYA dibuka jika posisi SELL sebelumnya sudah profit & harga lanjut turun
         bool canOpen = (sellCnt == 0) || (sellCnt < maxSide && sellPL > 0.0 && bid <= sellLow - addStep);
         if(canOpen)
         {
            double sl = (slDist > 0.0) ? ZSX_NormalizePrice(m_symbol, bid + slDist) : 0.0;
            double tp = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, bid - tpDist) : 0.0;
            if(sl > 0.0 && sl < ask + minDist) sl = ZSX_NormalizePrice(m_symbol, ask + minDist);

            string cmt = StringFormat("ZSX-VOL-S%d", sellCnt + 1);
            if(trade.Sell(lot, m_symbol, 0.0, sl, tp, cmt))
            {
               m_lastEntryTime = now;
               PrintFormat("[ZS-X Volume Trend] SELL #%d (%.2f lot) | Vol MERAH %.2fx Avg | EMA(%d)=%.2f | SL=%.2f | TP=%.2f",
                           sellCnt + 1, lot, volRatio, p.emaPeriod, ema1, sl, tp);
            }
         }
      }
   }
};

#endif
