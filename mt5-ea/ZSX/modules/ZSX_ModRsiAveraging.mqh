//+------------------------------------------------------------------+
//|                                        ZSX_ModRsiAveraging.mqh   |
//|      Modul 2: RSI + EMA Filter + Dynamic ATR + Basket TP         |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODRSIAVERAGING_MQH__
#define __ZSX_MODRSIAVERAGING_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModRsiAveraging
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiHandle;
   int             m_emaHandle;
   int             m_atrHandle;

   // Cache konfigurasi indikator untuk deteksi perubahan live via TUNE
   ENUM_TIMEFRAMES m_cachedTF;
   int             m_cachedRsiPeriod;
   int             m_cachedEmaPeriod;
   int             m_cachedAtrPeriod;

   datetime        m_lastBuyBarTime;
   datetime        m_lastSellBarTime;
   datetime        m_lastBuyOrderTime;
   datetime        m_lastSellOrderTime;

   void ReleaseHandles()
   {
      if(m_rsiHandle != INVALID_HANDLE) { IndicatorRelease(m_rsiHandle); m_rsiHandle = INVALID_HANDLE; }
      if(m_emaHandle != INVALID_HANDLE) { IndicatorRelease(m_emaHandle); m_emaHandle = INVALID_HANDLE; }
      if(m_atrHandle != INVALID_HANDLE) { IndicatorRelease(m_atrHandle); m_atrHandle = INVALID_HANDLE; }
   }

   bool EnsureHandles(const ZSXRsiParams &p)
   {
      ENUM_TIMEFRAMES tf = MinutesToTimeframe(p.timeframeMinutes);
      int rsiP = MathMax(2, p.rsiPeriod);
      int emaP = MathMax(5, p.emaPeriod);
      int atrP = MathMax(2, p.atrPeriod);

      bool needRecreate = (m_rsiHandle == INVALID_HANDLE ||
                           m_emaHandle == INVALID_HANDLE ||
                           m_atrHandle == INVALID_HANDLE ||
                           tf   != m_cachedTF ||
                           rsiP != m_cachedRsiPeriod ||
                           emaP != m_cachedEmaPeriod ||
                           atrP != m_cachedAtrPeriod);

      if(needRecreate)
      {
         ReleaseHandles();
         m_rsiHandle = iRSI(m_symbol, tf, rsiP, PRICE_CLOSE);
         m_emaHandle = iMA(m_symbol, tf, emaP, 0, MODE_EMA, PRICE_CLOSE);
         m_atrHandle = iATR(m_symbol, tf, atrP);

         m_cachedTF        = tf;
         m_cachedRsiPeriod = rsiP;
         m_cachedEmaPeriod = emaP;
         m_cachedAtrPeriod = atrP;
      }

      return (m_rsiHandle != INVALID_HANDLE &&
              m_emaHandle != INVALID_HANDLE &&
              m_atrHandle != INVALID_HANDLE);
   }

   void InspectSideBasket(ENUM_POSITION_TYPE side,
                          int &count,
                          double &totalLots,
                          double &weightedAvgPrice,
                          double &extremePrice,
                          double &sideProfit)
   {
      count            = 0;
      totalLots        = 0.0;
      weightedAvgPrice = 0.0;
      extremePrice     = 0.0;
      sideProfit       = 0.0;
      double sumPxVol  = 0.0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double vol = PositionGetDouble(POSITION_VOLUME);
         double px  = PositionGetDouble(POSITION_PRICE_OPEN);
         double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

         count++;
         totalLots  += vol;
         sumPxVol   += px * vol;
         sideProfit += pl;

         if(count == 1)
            extremePrice = px;
         else if(side == POSITION_TYPE_BUY && px < extremePrice)
            extremePrice = px; // BUY terendah
         else if(side == POSITION_TYPE_SELL && px > extremePrice)
            extremePrice = px; // SELL tertinggi
      }

      if(totalLots > 0.0)
         weightedAvgPrice = sumPxVol / totalLots;
   }

   void ManageBasketTP(CTrade &trade,
                       ENUM_POSITION_TYPE side,
                       const ZSXRsiParams &p,
                       int count,
                       double avgPrice,
                       double sideProfit)
   {
      if(count <= 0) return;

      // 1. Jika Basket TP nominal USC aktif dan sudah tercapai, close seluruh sisi
      if(p.basketTpUSC > 0.0 && sideProfit >= p.basketTpUSC)
      {
         ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         return;
      }

      // 2. Sinkronisasi garis TP bersama di server broker berdasarkan harga rata-rata basket
      if(p.basketTpUSD <= 0.0 || avgPrice <= 0.0) return;

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);

      double targetTP = (side == POSITION_TYPE_BUY)
                        ? ZSX_NormalizePrice(m_symbol, avgPrice + p.basketTpUSD)
                        : ZSX_NormalizePrice(m_symbol, avgPrice - p.basketTpUSD);

      if(side == POSITION_TYPE_BUY && targetTP < ask + minDist) return;
      if(side == POSITION_TYPE_SELL && targetTP > bid - minDist) return;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currTP = PositionGetDouble(POSITION_TP);
         double currSL = PositionGetDouble(POSITION_SL);

         if(MathAbs(currTP - targetTP) > 3.0 * pt)
            trade.PositionModify(ticket, currSL, targetTP);
      }
   }

   double ComputeNextLayerLot(const ZSXRsiParams &p, int existingLayers)
   {
      double mult = MathMax(1.0, p.lotMultiplier);
      double raw  = p.baseLot * MathPow(mult, existingLayers);
      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;
      return ZSX_NormalizeLots(m_symbol, raw);
   }

public:
   CModRsiAveraging()
      : m_symbol(""), m_magic(0),
        m_rsiHandle(INVALID_HANDLE), m_emaHandle(INVALID_HANDLE), m_atrHandle(INVALID_HANDLE),
        m_cachedTF(PERIOD_M5), m_cachedRsiPeriod(0), m_cachedEmaPeriod(0), m_cachedAtrPeriod(0),
        m_lastBuyBarTime(0), m_lastSellBarTime(0), m_lastBuyOrderTime(0), m_lastSellOrderTime(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol = sym;
      m_magic  = magic;
   }

   void Deinit()
   {
      ReleaseHandles();
   }

   void OnTick(CTrade &trade,
               const ZSXRsiParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandles(p)) return;

      int    buyCount = 0, sellCount = 0;
      double buyLots = 0.0, sellLots = 0.0;
      double buyAvg = 0.0, sellAvg = 0.0;
      double buyLowest = 0.0, sellHighest = 0.0;
      double buyPL = 0.0, sellPL = 0.0;

      InspectSideBasket(POSITION_TYPE_BUY,  buyCount,  buyLots,  buyAvg,  buyLowest,   buyPL);
      InspectSideBasket(POSITION_TYPE_SELL, sellCount, sellLots, sellAvg, sellHighest, sellPL);

      // 1. Selalu kawal Basket TP (baik Normal maupun Mode Aman / Graceful Switch)
      ManageBasketTP(trade, POSITION_TYPE_BUY,  p, buyCount,  buyAvg,  buyPL);
      ManageBasketTP(trade, POSITION_TYPE_SELL, p, sellCount, sellAvg, sellPL);

      if(!spreadOk) return;

      // Baca nilai indikator dari candle tertutup [1]
      double rsiBuf[1], emaBuf[1], atrBuf[1];
      if(CopyBuffer(m_rsiHandle, 0, 1, 1, rsiBuf) < 1) return;
      if(CopyBuffer(m_emaHandle, 0, 1, 1, emaBuf) < 1) return;
      if(CopyBuffer(m_atrHandle, 0, 1, 1, atrBuf) < 1) return;

      double rsiClosed = rsiBuf[0];
      double emaClosed = emaBuf[0];
      double atrClosed = atrBuf[0];

      double close1 = iClose(m_symbol, m_cachedTF, 1);
      datetime barTime = iTime(m_symbol, m_cachedTF, 0);
      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      datetime now = TimeCurrent();

      double dynStep = MathMax(p.minStepUSD, atrClosed * MathMax(0.5, p.atrMultiplier));

      // 2. Entry Layer 1 (HANYA saat mode Normal, dilarang saat Mode Aman / Graceful Switch)
      if(!manageOnly)
      {
         bool emaAllowsBuy  = (!p.useEmaFilter || close1 >= emaClosed);
         bool emaAllowsSell = (!p.useEmaFilter || close1 <= emaClosed);

         double minDist = ZSX_MinStopDistance(m_symbol);

         // Sinyal BUY: RSI jenuh jual
         if(buyCount == 0 && barTime != m_lastBuyBarTime && rsiClosed <= p.rsiOversold && emaAllowsBuy)
         {
            double lot = ComputeNextLayerLot(p, 0);
            double tp  = (p.basketTpUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, ask + p.basketTpUSD) : 0.0;
            if(tp > 0.0 && tp < ask + minDist) tp = 0.0;
            if(trade.Buy(lot, m_symbol, 0.0, 0.0, tp, "ZSX-RSI-B1"))
            {
               m_lastBuyBarTime   = barTime;
               m_lastBuyOrderTime = now;
            }
         }

         // Sinyal SELL: RSI jenuh beli
         if(sellCount == 0 && barTime != m_lastSellBarTime && rsiClosed >= p.rsiOverbought && emaAllowsSell)
         {
            double lot = ComputeNextLayerLot(p, 0);
            double tp  = (p.basketTpUSD > 0.0) ? ZSX_NormalizePrice(m_symbol, bid - p.basketTpUSD) : 0.0;
            if(tp > 0.0 && tp > bid - minDist) tp = 0.0;
            if(trade.Sell(lot, m_symbol, 0.0, 0.0, tp, "ZSX-RSI-S1"))
            {
               m_lastSellBarTime   = barTime;
               m_lastSellOrderTime = now;
            }
         }
      }

      // 3. Averaging Layer Lanjutan (Dynamic ATR Step)
      bool allowAveraging = (!manageOnly || p.allowRecoveryInSafe);
      if(!allowAveraging) return;

      if(buyCount > 0 && buyCount < p.maxLayersPerSide && (now - m_lastBuyOrderTime) >= 5)
      {
         if(ask <= buyLowest - dynStep)
         {
            double lot = ComputeNextLayerLot(p, buyCount);
            if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-RSI-B" + IntegerToString(buyCount + 1)))
               m_lastBuyOrderTime = now;
         }
      }

      if(sellCount > 0 && sellCount < p.maxLayersPerSide && (now - m_lastSellOrderTime) >= 5)
      {
         if(bid >= sellHighest + dynStep)
         {
            double lot = ComputeNextLayerLot(p, sellCount);
            if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-RSI-S" + IntegerToString(sellCount + 1)))
               m_lastSellOrderTime = now;
         }
      }
   }
};

#endif
