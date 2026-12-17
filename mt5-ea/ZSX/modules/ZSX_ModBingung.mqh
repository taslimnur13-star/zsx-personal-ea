//+------------------------------------------------------------------+
//|                                              ZSX_ModBingung.mqh  |
//|  Modul 09: ZS-X BINGUNG (Hedging & Zone Recovery Engine)         |
//|  - Cocok untuk market galau / bolak-balik (whipsaw)              |
//|  - Buka Step 1 searah EMA M5 -> jika langsung profit TP cepat    |
//|  - Jika berbalik sejauh Zone Pips -> buka posisi LAWAN (Hedge)   |
//|    dengan lot terukur sehingga net lot selalu berbalik unggul    |
//|  - Tutup SEMUA kaki serentak begitu Net Profit >= Target Uang    |
//|  - Dilengkapi batas Max Recovery Steps & Cut Loss Siklus aman    |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODBINGUNG_MQH__
#define __ZSX_MODBINGUNG_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXRecoveryState
{
   int                totalSteps;
   int                buyCount;
   int                sellCount;
   double             buyLots;
   double             sellLots;
   double             totalPL;
   ENUM_POSITION_TYPE firstType;
   double             firstOpen;
   ENUM_POSITION_TYPE lastType;
   double             lastLot;
};

class CModBingung
{
private:
   string   m_symbol;
   long     m_magic;
   int      m_emaHandle;
   int      m_cachedEmaPeriod;
   datetime m_cooldownUntil;
   datetime m_failCooldownUntil;
   double   m_hudZoneHigh;
   double   m_hudZoneLow;
   int      m_hudStep;

   void ReleaseHandle()
   {
      if(m_emaHandle != INVALID_HANDLE)
      {
         IndicatorRelease(m_emaHandle);
         m_emaHandle = INVALID_HANDLE;
      }
   }

   bool EnsureEmaHandle(const int period)
   {
      int per = MathMax(2, period);
      if(m_emaHandle == INVALID_HANDLE || per != m_cachedEmaPeriod)
      {
         ReleaseHandle();
         m_emaHandle       = iMA(m_symbol, PERIOD_M5, per, 0, MODE_EMA, PRICE_CLOSE);
         m_cachedEmaPeriod = per;
      }
      return (m_emaHandle != INVALID_HANDLE);
   }

   // Scan seluruh posisi siklus (restart-safe: rekonstruksi zona dari posisi paling tua & terbaru)
   void ScanCycle(ZSXRecoveryState &st)
   {
      st.totalSteps = 0;
      st.buyCount   = 0;
      st.sellCount  = 0;
      st.buyLots    = 0.0;
      st.sellLots   = 0.0;
      st.totalPL    = 0.0;
      st.firstType  = POSITION_TYPE_BUY;
      st.firstOpen  = 0.0;
      st.lastType   = POSITION_TYPE_BUY;
      st.lastLot    = 0.0;

      long oldestMsc = 0;
      long newestMsc = -1;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         ENUM_POSITION_TYPE ptype  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         double             openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double             vol    = PositionGetDouble(POSITION_VOLUME);
         double             pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         long               tMsc   = PositionGetInteger(POSITION_TIME_MSC);
         if(tMsc <= 0)      tMsc   = PositionGetInteger(POSITION_TIME) * 1000;

         if(st.totalSteps == 0 || tMsc < oldestMsc)
         {
            oldestMsc    = tMsc;
            st.firstType = ptype;
            st.firstOpen = openPx;
         }
         if(tMsc >= newestMsc)
         {
            newestMsc   = tMsc;
            st.lastType = ptype;
            st.lastLot  = vol;
         }

         if(ptype == POSITION_TYPE_BUY)
         {
            st.buyCount++;
            st.buyLots += vol;
         }
         else if(ptype == POSITION_TYPE_SELL)
         {
            st.sellCount++;
            st.sellLots += vol;
         }
         st.totalPL += pl;
         st.totalSteps++;
      }
   }

   int CloseAllGuaranteed(CTrade &trade)
   {
      int closed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         closed += ZSX_CloseAllPositions(trade, m_symbol, m_magic);
         if(ZSX_CountTotalPositions(m_symbol, m_magic) == 0)
            break;
      }
      return closed;
   }

   // Hitung lot recovery berikutnya: pastikan eksposur net SELALU berbalik unggul ke sisi baru
   double ComputeRecoveryLot(const ZSXBingungParams &p,
                             const double lastLot,
                             const double sameSideLots,
                             const double oppSideLots)
   {
      double base    = MathMax(0.01, p.baseLot);
      double mult    = MathMax(1.1, MathMin(3.0, p.recoveryMult));
      double lotStep = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      if(lotStep <= 0.0) lotStep = 0.01;

      double byMult  = lastLot * mult;
      double minFlip = (oppSideLots - sameSideLots) + MathMax(base, lotStep);
      double raw     = MathMax(byMult, minFlip);

      if(p.maxLot > 0.0 && raw > p.maxLot)
         raw = p.maxLot;

      return ZSX_NormalizeLotsNearest(m_symbol, raw);
   }

public:
   CModBingung()
      : m_symbol(""), m_magic(0), m_emaHandle(INVALID_HANDLE),
        m_cachedEmaPeriod(0), m_cooldownUntil(0), m_failCooldownUntil(0),
        m_hudZoneHigh(0.0), m_hudZoneLow(0.0), m_hudStep(0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_cooldownUntil     = 0;
      m_failCooldownUntil = 0;
      m_hudZoneHigh       = 0.0;
      m_hudZoneLow        = 0.0;
      m_hudStep           = 0;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   string GetHudLine() const
   {
      if(m_hudStep == 0)
         return "Siap buka Step 1 (Zona belum aktif)";
      return StringFormat("Step %d | Zona: %.2f - %.2f", m_hudStep, m_hudZoneLow, m_hudZoneHigh);
   }

   void OnTick(CTrade &trade,
               const ZSXBingungParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      ZSXRecoveryState st;
      ScanCycle(st);

      datetime now      = TimeCurrent();
      int      cdSec    = MathMax(0, p.cooldownSec);
      double   bid      = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double   ask      = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double   zoneDist = ZSX_PipsToPrice(m_symbol, MathMax(2.0, p.zonePips));
      double   tpDist   = (p.tpPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.tpPips) : 0.0;

      m_hudStep = st.totalSteps;

      if(st.totalSteps > 0)
      {
         double zoneHigh = (st.firstType == POSITION_TYPE_BUY) ? st.firstOpen : (st.firstOpen + zoneDist);
         double zoneLow  = (st.firstType == POSITION_TYPE_BUY) ? (st.firstOpen - zoneDist) : st.firstOpen;
         m_hudZoneHigh   = zoneHigh;
         m_hudZoneLow    = zoneLow;

         // 1. CUT LOSS SIKLUS (pengaman maksimal agar akun tidak jebol saat whipsaw panjang)
         if(p.maxCycleLossMoney > 0.0 && st.totalPL <= -p.maxCycleLossMoney)
         {
            int cls = CloseAllGuaranteed(trade);
            m_cooldownUntil = now + MathMax(15, cdSec);
            PrintFormat("[ZS-X BINGUNG] CUT LOSS SIKLUS! %d posisi ditutup | Floating %.2f <= -%.2f",
                        cls, st.totalPL, p.maxCycleLossMoney);
            return;
         }

         // 2. TARGET PROFIT SIKLUS:
         // - Step 1: jika tpPips > 0, tutup saat capai jarak tpPips (dan profit > 0)
         // - Step >= 2 (Recovery): tutup SEMUA kaki serentak begitu net profit >= targetMoney
         bool hitSingleTp = false;
         if(st.totalSteps == 1 && tpDist > 0.0 && bid > 0.0 && ask > 0.0)
         {
            if(st.firstType == POSITION_TYPE_BUY && bid >= st.firstOpen + tpDist && st.totalPL > 0.0)
               hitSingleTp = true;
            else if(st.firstType == POSITION_TYPE_SELL && ask <= st.firstOpen - tpDist && st.totalPL > 0.0)
               hitSingleTp = true;
         }

         double targetMoney = MathMax(0.10, p.targetMoney);
         bool   hitBasketTp = (st.totalSteps >= 2 && st.totalPL >= targetMoney) ||
                              (st.totalSteps == 1 && tpDist <= 0.0 && st.totalPL >= targetMoney);

         if(hitSingleTp || hitBasketTp)
         {
            int cls = CloseAllGuaranteed(trade);
            m_cooldownUntil = now + cdSec;
            PrintFormat("[ZS-X BINGUNG] SIKLUS TP! Step=%d | %d posisi ditutup serentak | Net +%.2f",
                        st.totalSteps, cls, st.totalPL);
            return;
         }

         // 3. ZONE RECOVERY (Tetap boleh pasang kaki hedge jika harga menembus zona lawan, kecuali saat spread ekstrem)
         //    Catatan: saat manageOnly (Mode Aman / Switch), kita tetap kawal sampai batas recovery agar posisi tidak nyangkut telanjang
         int maxSteps = MathMax(2, MathMin(12, p.maxRecoverySteps));
         if(spreadOk && now >= m_failCooldownUntil && st.totalSteps < maxSteps && bid > 0.0 && ask > 0.0)
         {
            if(st.lastType == POSITION_TYPE_BUY && bid <= zoneLow)
            {
               double nextLot = ComputeRecoveryLot(p, st.lastLot, st.sellLots, st.buyLots);
               string cmt     = StringFormat("ZSX-BNG-S%d", st.totalSteps + 1);
               if(trade.Sell(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
                  PrintFormat("[ZS-X BINGUNG] HEDGE SELL Step %d (%.2f lot) di %.2f (Zona Low=%.2f)",
                              st.totalSteps + 1, nextLot, bid, zoneLow);
               else
                  m_failCooldownUntil = now + 5;
            }
            else if(st.lastType == POSITION_TYPE_SELL && ask >= zoneHigh)
            {
               double nextLot = ComputeRecoveryLot(p, st.lastLot, st.buyLots, st.sellLots);
               string cmt     = StringFormat("ZSX-BNG-B%d", st.totalSteps + 1);
               if(trade.Buy(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
                  PrintFormat("[ZS-X BINGUNG] HEDGE BUY Step %d (%.2f lot) di %.2f (Zona High=%.2f)",
                              st.totalSteps + 1, nextLot, ask, zoneHigh);
               else
                  m_failCooldownUntil = now + 5;
            }
         }
         return;
      }

      // 4. BUKA SIKLUS BARU (Step 1) — hanya saat mode Normal, spread OK, dan lepas cooldown
      m_hudZoneHigh = 0.0;
      m_hudZoneLow  = 0.0;
      if(manageOnly || !spreadOk || now < m_cooldownUntil || now < m_failCooldownUntil)
         return;

      if(bid <= 0.0 || ask <= 0.0)
         return;

      if(!EnsureEmaHandle(p.emaPeriod))
         return;

      double emaBuf[1];
      if(CopyBuffer(m_emaHandle, 0, 0, 1, emaBuf) < 1)
         return;

      double mid = (bid + ask) * 0.5;
      double lot = ZSX_NormalizeLots(m_symbol, MathMax(0.01, p.baseLot));

      if(mid >= emaBuf[0])
      {
         if(trade.Buy(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-BNG-B1"))
            PrintFormat("[ZS-X BINGUNG] Siklus Baru BUY Step 1 (%.2f lot) di %.2f | Zona Hedge SELL di %.2f",
                        lot, ask, ask - zoneDist);
         else
            m_failCooldownUntil = now + 5;
      }
      else
      {
         if(trade.Sell(lot, m_symbol, 0.0, 0.0, 0.0, "ZSX-BNG-S1"))
            PrintFormat("[ZS-X BINGUNG] Siklus Baru SELL Step 1 (%.2f lot) di %.2f | Zona Hedge BUY di %.2f",
                        lot, bid, bid + zoneDist);
         else
            m_failCooldownUntil = now + 5;
      }
   }
};

#endif
