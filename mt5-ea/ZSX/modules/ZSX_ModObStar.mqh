//+------------------------------------------------------------------+
//|                                                ZSX_ModObStar.mqh |
//|   ZS-X ORDER BLOCK STAR ENGINE v6.80 (SMC: BOS/CHoCH + FVG)      |
//|  - Deteksi Swing High/Low -> BOS/CHoCH (candle close r[1])       |
//|  - Skor Bintang (1-3): 1 dasar + FVG + Liquidity Sweep           |
//|  - Entry: Buy Limit / Sell Limit di tepi Order Block             |
//|  - TP: Likuiditas terdekat (PDH/PDL/Swing >= minRR), fallback RR |
//|  - Lot: Risiko % Balance (atau Fixed Lot bila > 0)               |
//|  - Auto hapus Limit kedaluwarsa / TP tersentuh (bid/ask tepat)   |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_OB_STAR_MQH__
#define __ZSX_MOD_OB_STAR_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModObStar
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_atrHandle;
   ENUM_TIMEFRAMES m_cTF;
   datetime        m_lastBar;
   MqlRates        m_rates[];
   string          m_hudPhase;
   double          m_buyLimitPrice;
   double          m_sellLimitPrice;
   int             m_lastStars;

   void ReleaseHandle()
   {
      if(m_atrHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_atrHandle);
         m_atrHandle = INVALID_HANDLE;
      }
   }

   bool EnsureHandle(const ZSXObStarParams &p)
   {
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      if(m_atrHandle == INVALID_HANDLE || tf != m_cTF)
      {
         ReleaseHandle();
         m_atrHandle = iATR(m_symbol, tf, 14);
         m_cTF       = tf;
         m_lastBar   = 0;
      }
      return (m_atrHandle != INVALID_HANDLE);
   }

   bool IsSwingHigh(const int i, const int swingLen) const
   {
      for(int k = 1; k <= swingLen; k++)
      {
         if(m_rates[i].high <= m_rates[i + k].high || m_rates[i].high < m_rates[i - k].high)
            return false;
      }
      return true;
   }

   bool IsSwingLow(const int i, const int swingLen) const
   {
      for(int k = 1; k <= swingLen; k++)
      {
         if(m_rates[i].low >= m_rates[i + k].low || m_rates[i].low > m_rates[i - k].low)
            return false;
      }
      return true;
   }

   int FindSwing(const bool high, const int from, const int swingLen) const
   {
      int sz = ArraySize(m_rates);
      int startIdx = MathMax(from, swingLen + 1);
      for(int i = startIdx; i < sz - swingLen; i++)
      {
         if(high ? IsSwingHigh(i, swingLen) : IsSwingLow(i, swingLen))
            return i;
      }
      return -1;
   }

   void RefreshPendingInfo()
   {
      m_buyLimitPrice  = 0.0;
      m_sellLimitPrice = 0.0;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0 || OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
         ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         if(ot == ORDER_TYPE_BUY_LIMIT)
            m_buyLimitPrice = OrderGetDouble(ORDER_PRICE_OPEN);
         else if(ot == ORDER_TYPE_SELL_LIMIT)
            m_sellLimitPrice = OrderGetDouble(ORDER_PRICE_OPEN);
      }
   }

   void CleanPending(CTrade &trade, const ZSXObStarParams &p, const bool removeAll)
   {
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      int expBars = MathMax(1, p.expiryBars);
      int maxSec  = expBars * PeriodSeconds(tf);
      datetime now = TimeCurrent();

      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0 || OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         bool isBuy = (ot == ORDER_TYPE_BUY_LIMIT);
         bool isSel = (ot == ORDER_TYPE_SELL_LIMIT);
         if(!isBuy && !isSel) continue;

         double tp = OrderGetDouble(ORDER_TP);
         datetime setup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         bool expired = (now - setup) >= maxSec;
         bool missed  = (tp > 0.0) && (isBuy ? (bid >= tp) : (ask <= tp));

         if(removeAll || expired || missed)
            trade.OrderDelete(tk);
      }
      RefreshPendingInfo();
   }

   double CalcRiskLot(const bool buy, const double entry, const double sl, const ZSXObStarParams &p) const
   {
      if(p.fixedLot > 0.0)
         return ZSX_NormalizeLots(m_symbol, p.fixedLot);

      if(p.riskPct <= 0.0)
         return 0.0;

      double loss = 0.0;
      ENUM_ORDER_TYPE ot = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(!OrderCalcProfit(ot, m_symbol, 1.0, entry, sl, loss) || loss >= 0.0)
         return 0.0;

      double step = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      double minL = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double maxL = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      if(step <= 0.0) step = 0.01;

      double rawLot = AccountInfoDouble(ACCOUNT_BALANCE) * (p.riskPct / 100.0) / MathAbs(loss);
      double lot    = MathFloor(rawLot / step) * step;
      if(lot < minL) return 0.0;
      return MathMin(lot, maxL);
   }

   double FindTarget(const bool buy, const double entry, const double risk, const ZSXObStarParams &p) const
   {
      double best    = 0.0;
      double minDist = risk * MathMax(0.5, p.minRR);
      double pd      = buy ? iHigh(m_symbol, PERIOD_D1, 1) : iLow(m_symbol, PERIOD_D1, 1);
      if(pd > 0.0 && (buy ? (pd - entry) : (entry - pd)) >= minDist)
         best = pd;

      int sz = ArraySize(m_rates);
      int sw = MathMax(1, p.swingLen);
      for(int i = sw + 1; i < sz - sw; i++)
      {
         if(!(buy ? IsSwingHigh(i, sw) : IsSwingLow(i, sw))) continue;
         double lvl = buy ? m_rates[i].high : m_rates[i].low;
         if((buy ? (lvl - entry) : (entry - lvl)) < minDist) continue;
         if(best == 0.0 || MathAbs(lvl - entry) < MathAbs(best - entry))
            best = lvl;
      }

      // Fallback RR saat ATH / tidak ada likuiditas terdekat (opsional via rrFallback)
      if(best == 0.0 && p.rrFallback)
         best = buy ? (entry + minDist) : (entry - minDist);

      return best;
   }

   void ManageOpenBreakeven(CTrade &trade, const ZSXObStarParams &p)
   {
      if(p.beAtRR <= 0.0)
         return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0 || !PositionSelectByTicket(tk)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double entry = PositionGetDouble(POSITION_PRICE_OPEN);
         double sl    = PositionGetDouble(POSITION_SL);
         double tp    = PositionGetDouble(POSITION_TP);
         if(sl <= 0.0) continue;

         double initRisk = (side == POSITION_TYPE_BUY) ? (entry - sl) : (sl - entry);
         if(initRisk <= 0.0) continue; // Sudah BE atau profit

         double targetDist = initRisk * p.beAtRR;
         double gain = (side == POSITION_TYPE_BUY) ? (bid - entry) : (entry - ask);
         if(gain < targetDist) continue;

         double lockOff = MathMax(2.0 * pt, initRisk * 0.05);
         double newSL   = (side == POSITION_TYPE_BUY) ? (entry + lockOff) : (entry - lockOff);
         newSL = ZSX_NormalizePrice(m_symbol, newSL);

         bool valid = (side == POSITION_TYPE_BUY) ? (newSL <= bid - minDist) : (newSL >= ask + minDist);
         if(valid)
            trade.PositionModify(tk, newSL, tp);
      }
   }

   bool CheckSignal(CTrade &trade, const ZSXObStarParams &p, const bool buy)
   {
      int swLen = MathMax(1, p.swingLen);
      int sw    = FindSwing(buy, swLen + 1, swLen);
      if(sw < 0) return false;

      double level = buy ? m_rates[sw].high : m_rates[sw].low;
      // BOS/CHoCH: candle tertutup pertama (r[1]) menembus swing level
      bool bos = buy
                 ? (m_rates[1].close > level && m_rates[2].close <= level)
                 : (m_rates[1].close < level && m_rates[2].close >= level);
      if(!bos) return false;

      // Cari titik ekstrem sebelum impuls, lalu candle berlawanan terakhir (OB)
      int ext = 1;
      for(int i = 2; i <= sw; i++)
      {
         if(buy ? (m_rates[i].low < m_rates[ext].low) : (m_rates[i].high > m_rates[ext].high))
            ext = i;
      }

      int sz = ArraySize(m_rates);
      int ob = -1;
      for(int i = ext; i <= MathMin(ext + 5, sz - 1); i++)
      {
         if(buy ? (m_rates[i].close < m_rates[i].open) : (m_rates[i].close > m_rates[i].open))
         {
            ob = i;
            break;
         }
      }
      if(ob < 2) return false;

      // Skor bintang (1-3): 1 dasar + FVG + Liquidity Sweep
      int stars = 1;
      for(int j = ob - 1; j >= 2; j--)
      {
         if(buy ? (m_rates[j - 1].low > m_rates[j + 1].high) : (m_rates[j - 1].high < m_rates[j + 1].low))
         {
            stars++;
            break;
         }
      }
      int prevOpp = FindSwing(!buy, ob + 1, swLen);
      if(prevOpp > 0 && (buy ? (m_rates[ext].low < m_rates[prevOpp].low) : (m_rates[ext].high > m_rates[prevOpp].high)))
         stars++;

      if(stars < MathMax(1, MathMin(3, p.minStars)))
         return false;

      double atr[1];
      if(CopyBuffer(m_atrHandle, 0, 1, 1, atr) != 1)
         return false;

      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double entry = ZSX_NormalizePrice(m_symbol, buy ? m_rates[ob].high : m_rates[ob].low);
      double far   = buy ? MathMin(m_rates[ob].low, m_rates[ext].low) : MathMax(m_rates[ob].high, m_rates[ext].high);
      double slRaw = buy ? (far - atr[0] * MathMax(0.0, p.slBufferATR))
                         : (far + atr[0] * MathMax(0.0, p.slBufferATR) + (ask - bid));
      double sl    = ZSX_NormalizePrice(m_symbol, slRaw);

      double minStop = ZSX_MinStopDistance(m_symbol);
      if(buy ? (entry >= ask - minStop) : (entry <= bid + minStop))
         return false;

      double risk = MathAbs(entry - sl);
      if(risk <= 0.0) return false;

      double tpRaw = FindTarget(buy, entry, risk, p);
      if(tpRaw <= 0.0) return false;
      double tp = ZSX_NormalizePrice(m_symbol, tpRaw);

      double lot = CalcRiskLot(buy, entry, sl, p);
      if(lot <= 0.0)
      {
         m_hudPhase = "LOT < MIN (SKIP)";
         Print("[ZS-X OB STAR] Lot di bawah minimum broker, sinyal dilewati.");
         return false;
      }

      CleanPending(trade, p, true);
      string cm = StringFormat("ZSX-OB-%s*%d", buy ? "B" : "S", stars);
      bool ok = buy
                ? trade.BuyLimit(lot, entry, m_symbol, sl, tp, ORDER_TIME_GTC, 0, cm)
                : trade.SellLimit(lot, entry, m_symbol, sl, tp, ORDER_TIME_GTC, 0, cm);
      if(!ok)
      {
         PrintFormat("[ZS-X OB STAR] Order gagal: %s", trade.ResultRetcodeDescription());
         return false;
      }

      m_lastStars = stars;
      RefreshPendingInfo();
      m_hudPhase = StringFormat("%s LIMIT *%d (%.2fL)", buy ? "BUY" : "SELL", stars, lot);
      PrintFormat("[ZS-X OB STAR] %s LIMIT *%d @ %.2f | SL %.2f | TP %.2f | Lot %.2f",
                  buy ? "BUY" : "SELL", stars, entry, sl, tp, lot);

      if(!(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)))
      {
         ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
         string objName = "ZSX_OB_" + TimeToString(m_rates[ob].time);
         if(ObjectCreate(0, objName, OBJ_RECTANGLE, 0, m_rates[ob].time, m_rates[ob].high,
                         m_rates[0].time + MathMax(1, p.expiryBars) * PeriodSeconds(tf), m_rates[ob].low))
         {
            ObjectSetInteger(0, objName, OBJPROP_COLOR, buy ? clrDodgerBlue : clrCrimson);
            ObjectSetInteger(0, objName, OBJPROP_BACK, true);
         }
      }
      return true;
   }

public:
   CModObStar()
      : m_symbol(""), m_magic(0), m_atrHandle(INVALID_HANDLE), m_cTF(PERIOD_M15),
        m_lastBar(0), m_hudPhase("STANDBY"), m_buyLimitPrice(0.0), m_sellLimitPrice(0.0), m_lastStars(0)
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol         = sym;
      m_magic          = magic;
      m_lastBar        = 0;
      m_hudPhase       = "READY";
      m_buyLimitPrice  = 0.0;
      m_sellLimitPrice = 0.0;
      m_lastStars      = 0;
      ArraySetAsSeries(m_rates, true);
   }

   void Deinit()
   {
      ReleaseHandle();
      ObjectsDeleteAll(0, "ZSX_OB_");
   }

   void ResetState()
   {
      m_lastBar        = 0;
      m_buyLimitPrice  = 0.0;
      m_sellLimitPrice = 0.0;
      m_hudPhase       = "RESET";
   }

   void OnDealClosed()
   {
      m_lastBar = 0;
   }

   double GetBuyLimitPrice() const  { return m_buyLimitPrice; }
   double GetSellLimitPrice() const { return m_sellLimitPrice; }

   string GetHudLine() const
   {
      return StringFormat("OB STAR | %s", m_hudPhase);
   }

   void OnTick(CTrade &trade,
               const ZSXObStarParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandle(p))
         return;

      RefreshPendingInfo();
      ManageOpenBreakeven(trade, p);
      CleanPending(trade, p, false);

      int openPos = ZSX_CountTotalPositions(m_symbol, m_magic);
      if(openPos > 0)
      {
         m_hudPhase = StringFormat("POSISI AKTIF (%dL)", openPos);
         return;
      }

      if(manageOnly)
      {
         m_hudPhase = "MODE AMAN";
         return;
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI";
         return;
      }

      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      datetime barTime = iTime(m_symbol, tf, 0);
      if(barTime == 0 || barTime == m_lastBar)
         return;

      int lookback = MathMax(50, MathMin(500, p.lookbackBars));
      if(CopyRates(m_symbol, tf, 0, lookback, m_rates) < lookback)
         return;
      m_lastBar = barTime;

      if(!CheckSignal(trade, p, true))
      {
         if(!CheckSignal(trade, p, false) && m_buyLimitPrice <= 0.0 && m_sellLimitPrice <= 0.0)
            m_hudPhase = StringFormat("SCAN BOS M%d (*>=%d)", p.timeframeMinutes, p.minStars);
      }
   }
};

#endif
