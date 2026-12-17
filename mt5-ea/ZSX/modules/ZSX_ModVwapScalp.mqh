//+------------------------------------------------------------------+
//|                                          ZSX_ModVwapScalp.mqh    |
//|  Modul 05: GOLD SCALP M5 (Konversi Penuh Ea_Super_cuan.txt)      |
//|  - Bias HTF H1: EMA Fast (21) vs EMA Slow (55)                   |
//|  - Session VWAP ±1 SD Band (kumulatif 07:00 - 20:00 GMT)         |
//|  - Trigger M5: RSI(14) Cross >=52 / <=48 + EMA(9/21) + opt FVG   |
//|  - Risk Management: Auto-Lot Risk % Equity (0.75%) atau Fixed Lot|
//|  - Split 2 TP: 50% lot di TP1 (1.0R) & 50% lot di TP2 (2.5R)     |
//|  - Trailing Stop (0.5x ATR) + Breakeven aktif setelah kena TP1   |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODVWAPSCALP_MQH__
#define __ZSX_MODVWAPSCALP_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModVwapScalp
{
private:
   string          m_symbol;
   long            m_magic;

   int             m_emaFastH;
   int             m_emaSlowH;
   int             m_rsiH;
   int             m_atrH;
   int             m_htfFastH;
   int             m_htfSlowH;

   ENUM_TIMEFRAMES m_cachedExecTF;
   ENUM_TIMEFRAMES m_cachedHtfTF;
   int             m_cEmaF, m_cEmaS, m_cRsi, m_cAtr, m_cHtfF, m_cHtfS;
   datetime        m_lastEvalBar;

   // Live status untuk ditampilkan pada HUD chart MT5
   string          m_hudBias;
   double          m_hudRsi;
   string          m_hudVwapZone;
   double          m_lastEntryAtr;
   double          m_lastTp1Dist;

   void ReleaseHandles()
   {
      if(m_emaFastH != INVALID_HANDLE) { IndicatorRelease(m_emaFastH); m_emaFastH = INVALID_HANDLE; }
      if(m_emaSlowH != INVALID_HANDLE) { IndicatorRelease(m_emaSlowH); m_emaSlowH = INVALID_HANDLE; }
      if(m_rsiH     != INVALID_HANDLE) { IndicatorRelease(m_rsiH);     m_rsiH     = INVALID_HANDLE; }
      if(m_atrH     != INVALID_HANDLE) { IndicatorRelease(m_atrH);     m_atrH     = INVALID_HANDLE; }
      if(m_htfFastH != INVALID_HANDLE) { IndicatorRelease(m_htfFastH); m_htfFastH = INVALID_HANDLE; }
      if(m_htfSlowH != INVALID_HANDLE) { IndicatorRelease(m_htfSlowH); m_htfSlowH = INVALID_HANDLE; }
   }

   bool EnsureHandles(const ZSXVwapScalpParams &p)
   {
      ENUM_TIMEFRAMES execTF = MinutesToTimeframe(p.execTimeframeMin);
      ENUM_TIMEFRAMES htfTF  = MinutesToTimeframe(p.htfMinutes);
      int ef = MathMax(2, p.emaFast);
      int es = MathMax(3, p.emaSlow);
      int rl = MathMax(2, p.rsiLength);
      int al = MathMax(2, p.atrLength);
      int hf = MathMax(2, p.htfEmaFast);
      int hs = MathMax(3, p.htfEmaSlow);

      bool need = (m_emaFastH == INVALID_HANDLE || m_emaSlowH == INVALID_HANDLE ||
                   m_rsiH     == INVALID_HANDLE || m_atrH     == INVALID_HANDLE ||
                   m_htfFastH == INVALID_HANDLE || m_htfSlowH == INVALID_HANDLE ||
                   execTF != m_cachedExecTF || htfTF != m_cachedHtfTF ||
                   ef != m_cEmaF || es != m_cEmaS || rl != m_cRsi ||
                   al != m_cAtr  || hf != m_cHtfF || hs != m_cHtfS);

      if(need)
      {
         ReleaseHandles();
         m_emaFastH = iMA(m_symbol, execTF, ef, 0, MODE_EMA, PRICE_CLOSE);
         m_emaSlowH = iMA(m_symbol, execTF, es, 0, MODE_EMA, PRICE_CLOSE);
         m_rsiH     = iRSI(m_symbol, execTF, rl, PRICE_CLOSE);
         m_atrH     = iATR(m_symbol, execTF, al);
         m_htfFastH = iMA(m_symbol, htfTF,  hf, 0, MODE_EMA, PRICE_CLOSE);
         m_htfSlowH = iMA(m_symbol, htfTF,  hs, 0, MODE_EMA, PRICE_CLOSE);

         m_cachedExecTF = execTF;
         m_cachedHtfTF  = htfTF;
         m_cEmaF = ef; m_cEmaS = es; m_cRsi = rl;
         m_cAtr  = al; m_cHtfF = hf; m_cHtfS = hs;
         m_lastEvalBar = 0;
      }

      return (m_emaFastH != INVALID_HANDLE && m_emaSlowH != INVALID_HANDLE &&
              m_rsiH     != INVALID_HANDLE && m_atrH     != INVALID_HANDLE &&
              m_htfFastH != INVALID_HANDLE && m_htfSlowH != INVALID_HANDLE);
   }

   bool IsHourInSession(const int hourGMT, const int startH, const int endH)
   {
      if(startH == endH) return true;
      if(startH < endH)
         return (hourGMT >= startH && hourGMT < endH);
      return (hourGMT >= startH || hourGMT < endH);
   }

   // Konversi waktu bar server ke waktu GMT (akurat di Live maupun Strategy Tester)
   long GetServerToGmtOffsetSec()
   {
      if(MQLInfoInteger(MQL_TESTER))
         return 0; // Exness historical server time = UTC+0 (GMT)
      return (long)TimeCurrent() - (long)TimeGMT();
   }

   // Hitung VWAP Session Band kumulatif (±1 SD) persis seperti Pine Script v5
   bool ComputeSessionVwap(const ENUM_TIMEFRAMES tf,
                           const int startHourGMT,
                           const int endHourGMT,
                           double &vwapOut,
                           double &upper1Out,
                           double &lower1Out)
   {
      vwapOut   = 0.0;
      upper1Out = 0.0;
      lower1Out = 0.0;

      long     offsetSec = GetServerToGmtOffsetSec();
      datetime bar1Srv   = iTime(m_symbol, tf, 1);
      if(bar1Srv == 0) return false;

      datetime    bar1Gmt = (datetime)((long)bar1Srv - offsetSec);
      MqlDateTime dt1;
      TimeToStruct(bar1Gmt, dt1);

      if(!IsHourInSession(dt1.hour, startHourGMT, endHourGMT))
         return false;

      // Cari awal sesi GMT (hari yang sama; jika sesi lintas tengah malam & jam < endH, mundur 1 hari)
      MqlDateTime dtStart = dt1;
      dtStart.hour = startHourGMT;
      dtStart.min  = 0;
      dtStart.sec  = 0;
      datetime sessStartGmt = StructToTime(dtStart);
      if(startHourGMT > endHourGMT && dt1.hour < endHourGMT)
         sessStartGmt -= 86400;

      double pv = 0.0;
      double sq = 0.0;
      double vv = 0.0;

      int maxScan = MathMin(400, iBars(m_symbol, tf) - 2);
      for(int i = 1; i <= maxScan; i++)
      {
         datetime tSrv = iTime(m_symbol, tf, i);
         if(tSrv == 0) break;

         datetime tGmt = (datetime)((long)tSrv - offsetSec);
         if(tGmt < sessStartGmt)
            break;

         MqlDateTime dti;
         TimeToStruct(tGmt, dti);
         if(!IsHourInSession(dti.hour, startHourGMT, endHourGMT))
            continue;

         double h = iHigh(m_symbol,  tf, i);
         double l = iLow(m_symbol,   tf, i);
         double c = iClose(m_symbol, tf, i);
         double v = (double)iVolume(m_symbol, tf, i);
         if(v <= 0.0) v = 1.0;

         double pTyp = (h + l + c) / 3.0;
         pv += pTyp * v;
         sq += pTyp * pTyp * v;
         vv += v;
      }

      if(vv <= 0.0) return false;

      vwapOut   = pv / vv;
      double var = sq / vv - vwapOut * vwapOut;
      if(var < 0.0) var = 0.0;
      double sd = MathSqrt(var);
      upper1Out = vwapOut + sd;
      lower1Out = vwapOut - sd;
      return true;
   }

   // Hitung total lot berdasarkan Risk % Equity & jarak SL (otomatis akurat di USC maupun IDR)
   double CalculateTotalLot(const ZSXVwapScalpParams &p, const double slDist)
   {
      double lot = p.baseLot;
      if(p.useRiskPercent && p.riskPct > 0.0 && slDist > 0.0)
      {
         double equity    = AccountInfoDouble(ACCOUNT_EQUITY);
         double riskMoney = equity * (p.riskPct / 100.0);
         double tickSize  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
         double tickVal   = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);

         if(tickSize > 0.0 && tickVal > 0.0)
         {
            double lossPer1Lot = (slDist / tickSize) * tickVal;
            if(lossPer1Lot > 0.0)
               lot = riskMoney / lossPer1Lot;
         }
      }

      if(p.maxLot > 0.0 && lot > p.maxLot)
         lot = p.maxLot;

      return ZSX_NormalizeLots(m_symbol, lot);
   }

   // Trailing Stop (0.5x ATR) + Breakeven setelah harga melewati jarak TP1
   void ManageTrailingAfterTp1(CTrade &trade, const ZSXVwapScalpParams &p)
   {
      if(!p.useTrailing) return;

      double atrBuf[1];
      double currAtr = m_lastEntryAtr;
      if(m_atrH != INVALID_HANDLE && CopyBuffer(m_atrH, 0, 1, 1, atrBuf) >= 1 && atrBuf[0] > 0.0)
         currAtr = atrBuf[0];
      if(currAtr <= 0.0) return;

      double bid       = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist   = ZSX_MinStopDistance(m_symbol);
      double pt        = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double trailOff  = MathMax(minDist, currAtr * 0.5);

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

         bool alreadyTrailing = (ptype == POSITION_TYPE_BUY)
                                ? (currSL > 0.0 && currSL >= openPx - pt)
                                : (currSL > 0.0 && currSL <= openPx + pt);

         // Estimasi jarak TP1 dari SL awal (bila MT5 sempat restart)
         double slDistRef = (!alreadyTrailing && currSL > 0.0) ? MathAbs(openPx - currSL) : (p.slAtrMult * currAtr);
         double tp1Trig   = (m_lastTp1Dist > 0.0) ? m_lastTp1Dist : (p.tp1R * slDistRef);
         if(!alreadyTrailing && tp1Trig <= 0.0) continue;

         if(ptype == POSITION_TYPE_BUY)
         {
            double gain = bid - openPx;
            if(alreadyTrailing || gain >= tp1Trig)
            {
               double trailSL = ZSX_NormalizePrice(m_symbol, MathMax(openPx, bid - trailOff));
               if((currSL == 0.0 || trailSL > currSL + 2.0 * pt) && trailSL <= bid - minDist)
                  trade.PositionModify(ticket, trailSL, currTP);
            }
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            double gain = openPx - ask;
            if(alreadyTrailing || gain >= tp1Trig)
            {
               double trailSL = ZSX_NormalizePrice(m_symbol, MathMin(openPx, ask + trailOff));
               if((currSL == 0.0 || trailSL < currSL - 2.0 * pt) && trailSL >= ask + minDist)
                  trade.PositionModify(ticket, trailSL, currTP);
            }
         }
      }
   }

public:
   CModVwapScalp()
      : m_symbol(""), m_magic(0),
        m_emaFastH(INVALID_HANDLE), m_emaSlowH(INVALID_HANDLE),
        m_rsiH(INVALID_HANDLE), m_atrH(INVALID_HANDLE),
        m_htfFastH(INVALID_HANDLE), m_htfSlowH(INVALID_HANDLE),
        m_cachedExecTF(PERIOD_M5), m_cachedHtfTF(PERIOD_H1),
        m_cEmaF(0), m_cEmaS(0), m_cRsi(0), m_cAtr(0), m_cHtfF(0), m_cHtfS(0),
        m_lastEvalBar(0),
        m_hudBias("NETRAL"), m_hudRsi(50.0), m_hudVwapZone("LUAR SESI"),
        m_lastEntryAtr(0.0), m_lastTp1Dist(0.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol      = sym;
      m_magic       = magic;
      m_lastEvalBar = 0;
   }

   void Deinit()
   {
      ReleaseHandles();
   }

   string GetHudLine() const
   {
      return StringFormat("Bias H1: %s | RSI: %.1f | VWAP: %s", m_hudBias, m_hudRsi, m_hudVwapZone);
   }

   void OnTick(CTrade &trade,
               const ZSXVwapScalpParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandles(p))
         return;

      // 1. Selalu kawal Trailing Stop setelah TP1 (baik Normal maupun Mode Aman)
      ManageTrailingAfterTp1(trade, p);

      if(manageOnly || !spreadOk)
         return;

      // Evaluasi sinyal pada close candle M5 (process_orders_on_close = true)
      datetime barTime = iTime(m_symbol, m_cachedExecTF, 0);
      if(barTime == 0 || barTime == m_lastEvalBar)
         return;

      double emaFBuf[1], emaSBuf[1], rsiBuf[2], atrBuf[1], htfFBuf[1], htfSBuf[1];
      if(CopyBuffer(m_emaFastH, 0, 1, 1, emaFBuf) < 1) return;
      if(CopyBuffer(m_emaSlowH, 0, 1, 1, emaSBuf) < 1) return;
      if(CopyBuffer(m_rsiH,     0, 1, 2, rsiBuf)  < 2) return; // rsiBuf[0]=shift2, rsiBuf[1]=shift1
      if(CopyBuffer(m_atrH,     0, 1, 1, atrBuf)  < 1) return;
      if(CopyBuffer(m_htfFastH, 0, 0, 1, htfFBuf) < 1) return;
      if(CopyBuffer(m_htfSlowH, 0, 0, 1, htfSBuf) < 1) return;

      double close1 = iClose(m_symbol, m_cachedExecTF, 1);
      double low1   = iLow(m_symbol,   m_cachedExecTF, 1);
      double high1  = iHigh(m_symbol,  m_cachedExecTF, 1);
      double high3  = iHigh(m_symbol,  m_cachedExecTF, 3);
      double low3   = iLow(m_symbol,   m_cachedExecTF, 3);
      if(close1 <= 0.0 || atrBuf[0] <= 0.0) return;

      // Tandai bar baru sudah dievaluasi
      m_lastEvalBar = barTime;

      // CopyBuffer default (non-series): indeks 0 = bar lebih lama (shift 2), indeks 1 = bar terbaru (shift 1)
      double rsiPrev = rsiBuf[0];
      double rsiCurr = rsiBuf[1];
      double emaF1   = emaFBuf[0];
      double emaS1   = emaSBuf[0];
      double atr1    = atrBuf[0];

      bool htfBull = (htfFBuf[0] > htfSBuf[0]);
      bool htfBear = (htfFBuf[0] < htfSBuf[0]);

      // Hitung VWAP Session Band ±1 SD
      double vwapV = 0.0, vwUp1 = 0.0, vwLo1 = 0.0;
      bool   vwapOk = ComputeSessionVwap(m_cachedExecTF, p.vwapStartHourGMT, p.vwapEndHourGMT, vwapV, vwUp1, vwLo1);

      // Update telemetry HUD live
      m_hudBias = htfBull ? "BULL" : (htfBear ? "BEAR" : "NETRAL");
      m_hudRsi  = rsiCurr;
      if(!vwapOk)            m_hudVwapZone = "LUAR SESI";
      else if(close1 <= vwLo1) m_hudVwapZone = "BAWAH (-1SD)";
      else if(close1 >= vwUp1) m_hudVwapZone = "ATAS (+1SD)";
      else                     m_hudVwapZone = "TENGAH";

      // Pyramiding = 0 -> hanya entry jika belum ada posisi terbuka
      if(ZSX_CountTotalPositions(m_symbol, m_magic) > 0)
         return;

      // Filter Sesi GMT (London + NY: 07:00 - 20:00 GMT)
      if(p.useSessionFilter)
      {
         datetime nowGmt = MQLInfoInteger(MQL_TESTER) ? TimeCurrent() : TimeGMT();
         MqlDateTime dtNow;
         TimeToStruct(nowGmt, dtNow);
         if(!IsHourInSession(dtNow.hour, p.sessStartHourGMT, p.sessEndHourGMT))
            return;
      }

      // Kondisi Sinyal (identik Pine Script Ea_Super_cuan.txt)
      bool rsiCrossUp = (rsiPrev <= p.rsiBuyLevel  && rsiCurr > p.rsiBuyLevel);
      bool rsiCrossDn = (rsiPrev >= p.rsiSellLevel && rsiCurr < p.rsiSellLevel);
      bool emaUp      = (emaF1 > emaS1);
      bool emaDn      = (emaF1 < emaS1);
      bool bullFVG    = (low1 > high3);
      bool bearFVG    = (high1 < low3);

      bool vwapLong  = (!p.useVwapZone) || (vwapOk && htfBull && close1 <= vwLo1);
      bool vwapShort = (!p.useVwapZone) || (vwapOk && htfBear && close1 >= vwUp1);

      bool goLong  = rsiCrossUp && (!p.useEmaFilter || emaUp) && (!p.useHtfBias || htfBull) && vwapLong  && (!p.useFvgFilter || bullFVG);
      bool goShort = rsiCrossDn && (!p.useEmaFilter || emaDn) && (!p.useHtfBias || htfBear) && vwapShort && (!p.useFvgFilter || bearFVG);

      if(!goLong && !goShort)
         return;

      double minDist = ZSX_MinStopDistance(m_symbol);
      double slDist  = MathMax(minDist * 1.5, p.slAtrMult * atr1);
      double tp1Dist = MathMax(minDist,       p.tp1R * slDist);
      double tp2Dist = MathMax(tp1Dist + minDist, p.tp2R * slDist);

      double totalLot = CalculateTotalLot(p, slDist);
      double minLot   = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      if(minLot <= 0.0) minLot = 0.01;

      double lot1 = ZSX_NormalizeLots(m_symbol, totalLot * 0.5);
      double lot2 = ZSX_NormalizeLots(m_symbol, totalLot - lot1);
      bool   canSplit = (totalLot >= minLot * 2.0 && lot1 >= minLot && lot2 >= minLot);

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0) return;

      m_lastEntryAtr = atr1;
      m_lastTp1Dist  = tp1Dist;

      if(goLong)
      {
         double sl  = ZSX_NormalizePrice(m_symbol, ask - slDist);
         double tp1 = ZSX_NormalizePrice(m_symbol, ask + tp1Dist);
         double tp2 = ZSX_NormalizePrice(m_symbol, ask + tp2Dist);
         if(sl > bid - minDist) sl = ZSX_NormalizePrice(m_symbol, bid - minDist);

         if(canSplit)
         {
            bool ok1 = trade.Buy(lot1, m_symbol, 0.0, sl, tp1, "ZSX-VWAP-B1");
            bool ok2 = trade.Buy(lot2, m_symbol, 0.0, sl, tp2, "ZSX-VWAP-B2");
            if(ok1 || ok2)
               PrintFormat("[ZS-X VWAP Scalp] BUY SPLIT (%.2f + %.2f lot) | SL=%.2f | TP1=%.2f (%.1fR) | TP2=%.2f (%.1fR) | RSI=%.1f",
                           lot1, lot2, sl, tp1, p.tp1R, tp2, p.tp2R, rsiCurr);
         }
         else
         {
            if(trade.Buy(totalLot, m_symbol, 0.0, sl, tp2, "ZSX-VWAP-B"))
               PrintFormat("[ZS-X VWAP Scalp] BUY SINGLE (%.2f lot) | SL=%.2f | TP=%.2f (%.1fR) | RSI=%.1f",
                           totalLot, sl, tp2, p.tp2R, rsiCurr);
         }
      }
      else if(goShort)
      {
         double sl  = ZSX_NormalizePrice(m_symbol, bid + slDist);
         double tp1 = ZSX_NormalizePrice(m_symbol, bid - tp1Dist);
         double tp2 = ZSX_NormalizePrice(m_symbol, bid - tp2Dist);
         if(sl < ask + minDist) sl = ZSX_NormalizePrice(m_symbol, ask + minDist);

         if(canSplit)
         {
            bool ok1 = trade.Sell(lot1, m_symbol, 0.0, sl, tp1, "ZSX-VWAP-S1");
            bool ok2 = trade.Sell(lot2, m_symbol, 0.0, sl, tp2, "ZSX-VWAP-S2");
            if(ok1 || ok2)
               PrintFormat("[ZS-X VWAP Scalp] SELL SPLIT (%.2f + %.2f lot) | SL=%.2f | TP1=%.2f (%.1fR) | TP2=%.2f (%.1fR) | RSI=%.1f",
                           lot1, lot2, sl, tp1, p.tp1R, tp2, p.tp2R, rsiCurr);
         }
         else
         {
            if(trade.Sell(totalLot, m_symbol, 0.0, sl, tp2, "ZSX-VWAP-S"))
               PrintFormat("[ZS-X VWAP Scalp] SELL SINGLE (%.2f lot) | SL=%.2f | TP=%.2f (%.1fR) | RSI=%.1f",
                           totalLot, sl, tp2, p.tp2R, rsiCurr);
         }
      }
   }
};

#endif
