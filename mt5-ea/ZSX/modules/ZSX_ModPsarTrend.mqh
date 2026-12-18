//+------------------------------------------------------------------+
//|                                            ZSX_ModPsarTrend.mqh  |
//|  Modul 03: ZS-X PSAR TREND (All-in-One Parabolic SAR Pro)        |
//|  - BUY saat titik PSAR di bawah candle, SELL saat di atas candle |
//|  - Opsi Ide A: Fresh Flip Only (anti beli di pucuk / jual dasar) |
//|  - Opsi Ide B: Re-Entry aktif setelah TP selama searah PSAR      |
//|  - Opsi Ide C: Multi-Timeframe PSAR (HTF M15/H1 anti-sideways)   |
//|  - Opsi Filter EMA (default 21, bebas ganti) & Filter Volume     |
//|  - SL & Trailing otomatis mengikuti titik PSAR + Auto Breakeven  |
//|  - Auto-Close otomatis saat titik PSAR berbalik arah             |
//|  - Murni satuan Pips -> langsung akurat di Demo IDR & Cent USC   |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODPSARTREND_MQH__
#define __ZSX_MODPSARTREND_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModPsarTrend
{
private:
   string          m_symbol;
   long            m_magic;

   int             m_sarH;
   int             m_htfSarH;
   int             m_emaH;

   ENUM_TIMEFRAMES m_cExecTF;
   ENUM_TIMEFRAMES m_cHtfTF;
   double          m_cStep;
   double          m_cMax;
   int             m_cEmaPer;

   datetime        m_lastEvalBar;
   datetime        m_lastEntryTime;
   datetime        m_tradedWaveBar; // Penanda gelombang PSAR yang sudah dientry (untuk mode Fresh Flip)

   // Live info untuk HUD chart MT5
   string          m_hudPsar;
   double          m_hudSarVal;
   string          m_hudHtf;
   string          m_hudEma;

   void ReleaseHandles()
   {
      if(m_sarH    != INVALID_HANDLE) { IndicatorRelease(m_sarH);    m_sarH    = INVALID_HANDLE; }
      if(m_htfSarH != INVALID_HANDLE) { IndicatorRelease(m_htfSarH); m_htfSarH = INVALID_HANDLE; }
      if(m_emaH    != INVALID_HANDLE) { IndicatorRelease(m_emaH);    m_emaH    = INVALID_HANDLE; }
   }

   bool EnsureHandles(const ZSXPsarTrendParams &p)
   {
      ENUM_TIMEFRAMES execTF = MinutesToTimeframe(p.timeframeMinutes);
      ENUM_TIMEFRAMES htfTF  = MinutesToTimeframe(p.htfMinutes);
      double          step   = MathMax(0.001, MathMin(0.5, p.psarStep));
      double          mx     = MathMax(step,  MathMin(1.0, p.psarMax));
      int             emaPer = MathMax(2, p.emaPeriod);

      bool need = (m_sarH == INVALID_HANDLE || m_htfSarH == INVALID_HANDLE || m_emaH == INVALID_HANDLE ||
                   execTF != m_cExecTF || htfTF != m_cHtfTF ||
                   MathAbs(step - m_cStep) > 1e-6 || MathAbs(mx - m_cMax) > 1e-6 ||
                   emaPer != m_cEmaPer);

      if(need)
      {
         ReleaseHandles();
         m_sarH    = iSAR(m_symbol, execTF, step, mx);
         m_htfSarH = iSAR(m_symbol, htfTF,  step, mx);
         m_emaH    = iMA(m_symbol,  execTF, emaPer, 0, MODE_EMA, PRICE_CLOSE);

         m_cExecTF     = execTF;
         m_cHtfTF      = htfTF;
         m_cStep       = step;
         m_cMax        = mx;
         m_cEmaPer     = emaPer;
         m_lastEvalBar = 0;
      }

      return (m_sarH != INVALID_HANDLE && m_htfSarH != INVALID_HANDLE && m_emaH != INVALID_HANDLE);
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

   // Kawal Auto Breakeven + Trailing SL mengikuti titik Parabolic SAR (tidak pernah melebarkan SL)
   void ManageStops(CTrade &trade, const ZSXPsarTrendParams &p)
   {
      if(!p.usePsarTrail && p.beTriggerPips <= 0.0)
         return;

      double sarBuf[1];
      double sarVal = 0.0;
      if(p.usePsarTrail && m_sarH != INVALID_HANDLE && CopyBuffer(m_sarH, 0, 1, 1, sarBuf) >= 1)
         sarVal = sarBuf[0];

      double beTrig  = (p.beTriggerPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.beTriggerPips) : 0.0;
      double lockOff = (p.beTriggerPips > 0.0) ? ZSX_PipsToPrice(m_symbol, MathMin(1.5, MathMax(0.5, p.beTriggerPips * 0.2))) : 0.0;
      double bufDist = ZSX_PipsToPrice(m_symbol, MathMax(0.0, p.psarBufferPips));
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);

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

            if(p.usePsarTrail && sarVal > 0.0 && sarVal < bid)
            {
               double psarSL = sarVal - bufDist;
               if(psarSL > 0.0 && psarSL <= bid - minDist)
                  candSL = MathMax(candSL, psarSL);
            }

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

            if(p.usePsarTrail && sarVal > 0.0 && sarVal > ask)
            {
               double psarSL = sarVal + bufDist;
               if(psarSL >= ask + minDist)
                  candSL = (candSL > 0.0) ? MathMin(candSL, psarSL) : psarSL;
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
   CModPsarTrend()
      : m_symbol(""), m_magic(0),
        m_sarH(INVALID_HANDLE), m_htfSarH(INVALID_HANDLE), m_emaH(INVALID_HANDLE),
        m_cExecTF(PERIOD_M5), m_cHtfTF(PERIOD_M15), m_cStep(0.0), m_cMax(0.0), m_cEmaPer(0),
        m_lastEvalBar(0), m_lastEntryTime(0), m_tradedWaveBar(0),
        m_hudPsar("MENUNGGU"), m_hudSarVal(0.0), m_hudHtf("NETRAL"), m_hudEma("NETRAL") {}

   void Init(const string sym, const long magic)
   {
      m_symbol        = sym;
      m_magic         = magic;
      m_lastEvalBar   = 0;
      m_lastEntryTime = 0;
      m_tradedWaveBar = 0;
   }

   void Deinit()
   {
      ReleaseHandles();
   }

   string GetHudLine() const
   {
      return StringFormat("PSAR: %s (%.2f) | HTF: %s | EMA: %s",
                          m_hudPsar, m_hudSarVal, m_hudHtf, m_hudEma);
   }

   void OnTick(CTrade &trade,
               const ZSXPsarTrendParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandles(p))
         return;

      // 1. Selalu kawal Breakeven & PSAR Trailing (termasuk saat Mode Aman)
      ManageStops(trade, p);

      if(manageOnly)
         return;

      // Evaluasi sinyal pada setiap penutupan candle (anti sinyal palsu tick acak)
      datetime barTime = iTime(m_symbol, m_cExecTF, 0);
      if(barTime == 0 || barTime == m_lastEvalBar)
         return;

      // Ambil 5 bar PSAR tertutup terakhir (non-series: indeks 4=shift1, 3=shift2, 2=shift3, 1=shift4, 0=shift5)
      double sarHist[5], htfSarBuf[1], emaBuf[1];
      if(CopyBuffer(m_sarH, 0, 1, 5, sarHist) < 5)
         return;

      bool needHtf = p.useHtfPsar;
      bool needEma = (p.useEmaFilter || p.maxDistFromEmaPips > 0.0);
      bool hasHtf  = (CopyBuffer(m_htfSarH, 0, 0, 1, htfSarBuf) >= 1);
      bool hasEma  = (CopyBuffer(m_emaH,    0, 1, 1, emaBuf)    >= 1);
      if((needHtf && !hasHtf) || (needEma && !hasEma))
         return;

      double open1  = iOpen(m_symbol,  m_cExecTF, 1);
      double high1  = iHigh(m_symbol,  m_cExecTF, 1);
      double low1   = iLow(m_symbol,   m_cExecTF, 1);
      double close1 = iClose(m_symbol, m_cExecTF, 1);
      double htfC0  = hasHtf ? iClose(m_symbol, m_cHtfTF, 0) : 0.0;
      if(close1 <= 0.0 || (needHtf && htfC0 <= 0.0))
         return;

      m_lastEvalBar = barTime;

      double sar1 = sarHist[4];
      bool   psarBull = (sar1 < close1);
      bool   psarBear = (sar1 > close1);

      // Deteksi umur gelombang PSAR (apakah Fresh Flip dalam 1-3 candle terakhir + catat bar flip)
      int      barsSinceFlip = 5;
      datetime waveFlipBar   = 0;
      for(int sh = 1; sh <= 4; sh++)
      {
         double sCurr = sarHist[5 - sh];
         double cCurr = iClose(m_symbol, m_cExecTF, sh);
         double sPrev = sarHist[5 - (sh + 1)];
         double cPrev = iClose(m_symbol, m_cExecTF, sh + 1);
         if(cCurr <= 0.0 || cPrev <= 0.0) break;

         bool bCurr = (sCurr < cCurr);
         bool bPrev = (sPrev < cPrev);
         if(bCurr != bPrev)
         {
            barsSinceFlip = sh;
            waveFlipBar   = iTime(m_symbol, m_cExecTF, sh);
            break;
         }
      }
      bool isFreshWave = (barsSinceFlip <= 3);

      // Bias HTF PSAR (Ide C)
      bool htfBull = (hasHtf && htfC0 > 0.0 && htfSarBuf[0] < htfC0);
      bool htfBear = (hasHtf && htfC0 > 0.0 && htfSarBuf[0] > htfC0);

      // Filter EMA (default EMA 21)
      double ema1    = hasEma ? emaBuf[0] : 0.0;
      bool   emaBull = (hasEma && close1 > ema1);
      bool   emaBear = (hasEma && close1 < ema1);

      // Update status HUD live
      m_hudSarVal = sar1;
      m_hudPsar   = psarBull ? "BUY (BAWAH)" : (psarBear ? "SELL (ATAS)" : "NETRAL");
      m_hudHtf    = p.useHtfPsar   ? (htfBull ? "BUY"  : (htfBear ? "SELL"  : "NETRAL")) : "OFF";
      m_hudEma    = p.useEmaFilter ? (emaBull ? "ATAS" : (emaBear ? "BAWAH" : "NETRAL")) : "OFF";

      int    buyCnt = 0, sellCnt = 0;
      double buyPL  = 0.0, sellPL = 0.0;
      double buyHigh = 0.0, sellLow = 0.0;
      ScanSide(POSITION_TYPE_BUY,  buyCnt,  buyPL,  buyHigh);
      ScanSide(POSITION_TYPE_SELL, sellCnt, sellPL, sellLow);

      // 2. AUTO-CLOSE SAAT TITIK PSAR BERBALIK ARAH
      if(p.closeOnPsarFlip)
      {
         if(psarBear && buyCnt > 0)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            PrintFormat("[ZS-X PSAR Trend] PSAR pindah ke ATAS (%.2f) -> Tutup %d posisi BUY (Net %.2f)",
                        sar1, cls, buyPL);
            ScanSide(POSITION_TYPE_BUY, buyCnt, buyPL, buyHigh);
         }
         if(psarBull && sellCnt > 0)
         {
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            PrintFormat("[ZS-X PSAR Trend] PSAR pindah ke BAWAH (%.2f) -> Tutup %d posisi SELL (Net %.2f)",
                        sar1, cls, sellPL);
            ScanSide(POSITION_TYPE_SELL, sellCnt, sellPL, sellLow);
         }
      }

      if(!spreadOk)
         return;

      datetime now = TimeCurrent();
      if(now < m_lastEntryTime + MathMax(0, p.cooldownSec))
         return;

      // 3. OPSIONAL FILTER VOLUME (Candle searah + Volume kuat)
      bool volOkBuy  = true;
      bool volOkSell = true;
      if(p.useVolFilter)
      {
         double vol1   = (double)iVolume(m_symbol, m_cExecTF, 1);
         double vol2   = (double)iVolume(m_symbol, m_cExecTF, 2);
         double volSum = 0.0;
         int    volCnt = 0;
         for(int i = 2; i < 22; i++)
         {
            double vi = (double)iVolume(m_symbol, m_cExecTF, i);
            if(vi > 0.0) { volSum += vi; volCnt++; }
         }
         double avgVol    = (volCnt > 0) ? (volSum / (double)volCnt) : vol1;
         double range1    = high1 - low1;
         double body1     = MathAbs(close1 - open1);
         bool   validBody = (range1 > 0.0 && (body1 / range1) >= 0.20);
         bool   volStrong = (p.volMultiplier <= 0.0) ? (vol1 > vol2) : (vol1 >= avgVol * p.volMultiplier);

         volOkBuy  = (close1 > open1 && validBody && volStrong);
         volOkSell = (close1 < open1 && validBody && volStrong);
      }

      // 4. OPSIONAL FILTER ANTI-PUCUK (Jarak Maksimal dari EMA)
      bool distOk = true;
      if(p.maxDistFromEmaPips > 0.0 && ema1 > 0.0)
      {
         double maxDist = ZSX_PipsToPrice(m_symbol, p.maxDistFromEmaPips);
         if(MathAbs(close1 - ema1) > maxDist)
            distOk = false;
      }

      // 5. CEK MODE FRESH FLIP (Ide A) vs RE-ENTRY AKTIF (Ide B)
      bool freshEntryAllowed = true;
      if(p.freshFlipOnly)
      {
         if(!isFreshWave)
            freshEntryAllowed = false;
         else if(waveFlipBar > 0 && waveFlipBar == m_tradedWaveBar)
            freshEntryAllowed = false;
      }

      if(!distOk)
         return;

      bool buySig  = psarBull && (!p.useHtfPsar || htfBull) && (!p.useEmaFilter || emaBull) && volOkBuy;
      bool sellSig = psarBear && (!p.useHtfPsar || htfBear) && (!p.useEmaFilter || emaBear) && volOkSell;
      if(!buySig && !sellSig)
         return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      double lot     = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));
      double tpDist  = (p.tpPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.tpPips)) : 0.0;
      double slDist  = (p.slPips > 0.0) ? MathMax(minDist, ZSX_PipsToPrice(m_symbol, p.slPips)) : 0.0;
      double bufDist = ZSX_PipsToPrice(m_symbol, MathMax(0.0, p.psarBufferPips));
      double addStep = ZSX_PipsToPrice(m_symbol, MathMax(5.0, (p.beTriggerPips > 0.0 ? p.beTriggerPips : 8.0)));
      int    maxSide = MathMax(1, MathMin(5, p.maxOpenPerSide));

      if(buySig)
      {
         bool canOpen = (buyCnt == 0 && freshEntryAllowed) ||
                        (buyCnt > 0 && buyCnt < maxSide && buyPL > 0.0 && ask >= buyHigh + addStep);
         if(canOpen)
         {
            double sl = 0.0;
            if(p.usePsarTrail && sar1 > 0.0 && sar1 < bid)
            {
               double psarSL = sar1 - bufDist;
               if(psarSL > 0.0 && psarSL <= bid - minDist)
                  sl = psarSL;
            }
            if(slDist > 0.0)
            {
               double capSL = ask - slDist;
               if(sl <= 0.0 || sl < capSL) sl = capSL;
            }
            if(sl > 0.0)
            {
               sl = ZSX_NormalizePrice(m_symbol, sl);
               if(sl > bid - minDist) sl = ZSX_NormalizePrice(m_symbol, bid - minDist);
            }

            double tp = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, ask + tpDist) : 0.0;
            string cmt = StringFormat("ZSX-PSAR-B%d", buyCnt + 1);

            if(trade.Buy(lot, m_symbol, 0.0, sl, tp, cmt))
            {
               m_lastEntryTime = now;
               if(waveFlipBar > 0) m_tradedWaveBar = waveFlipBar;
               PrintFormat("[ZS-X PSAR Trend] BUY #%d (%.2f lot) | PSAR=%.2f (bar+%d) | EMA(%d)=%.2f | SL=%.2f | TP=%.2f",
                           buyCnt + 1, lot, sar1, barsSinceFlip, p.emaPeriod, ema1, sl, tp);
            }
         }
      }
      else if(sellSig)
      {
         bool canOpen = (sellCnt == 0 && freshEntryAllowed) ||
                        (sellCnt > 0 && sellCnt < maxSide && sellPL > 0.0 && bid <= sellLow - addStep);
         if(canOpen)
         {
            double sl = 0.0;
            if(p.usePsarTrail && sar1 > ask)
            {
               double psarSL = sar1 + bufDist;
               if(psarSL >= ask + minDist)
                  sl = psarSL;
            }
            if(slDist > 0.0)
            {
               double capSL = bid + slDist;
               if(sl <= 0.0 || sl > capSL) sl = capSL;
            }
            if(sl > 0.0)
            {
               sl = ZSX_NormalizePrice(m_symbol, sl);
               if(sl < ask + minDist) sl = ZSX_NormalizePrice(m_symbol, ask + minDist);
            }

            double tp = (tpDist > 0.0) ? ZSX_NormalizePrice(m_symbol, bid - tpDist) : 0.0;
            string cmt = StringFormat("ZSX-PSAR-S%d", sellCnt + 1);

            if(trade.Sell(lot, m_symbol, 0.0, sl, tp, cmt))
            {
               m_lastEntryTime = now;
               if(waveFlipBar > 0) m_tradedWaveBar = waveFlipBar;
               PrintFormat("[ZS-X PSAR Trend] SELL #%d (%.2f lot) | PSAR=%.2f (bar+%d) | EMA(%d)=%.2f | SL=%.2f | TP=%.2f",
                           sellCnt + 1, lot, sar1, barsSinceFlip, p.emaPeriod, ema1, sl, tp);
            }
         }
      }
   }
};

#endif
