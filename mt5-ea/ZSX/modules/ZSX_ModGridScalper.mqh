//+------------------------------------------------------------------+
//|                                          ZSX_ModGridScalper.mqh  |
//|  Modul 01: Dual-Side Buy Stop & Sell Stop 4-Layer + Auto-Clear   |
//|  - Pasang Buy Stop & Sell Stop bersamaan (default 4 layer)       |
//|  - Lot bertingkat menurun: 0.04, 0.03, 0.02, 0.01 (bisa diatur)  |
//|  - TP = 5 pips setelah melewati layer terakhir (bisa diatur)     |
//|  - SL = 10 pips di belakang Layer 1 / harga awal (bisa diatur)   |
//|  - Kena TP atau SL -> hapus semua sisa pending & tutup semua     |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODGRIDSCALPER_MQH__
#define __ZSX_MODGRIDSCALPER_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

class CModGridScalper
{
private:
   string   m_symbol;
   long     m_magic;

   bool     m_cycleArmed;
   bool     m_cycleHadOpen;
   bool     m_cycleCloseHit;
   string   m_lastCloseReason;
   int      m_placedPendingCount;
   int      m_prevOpenCount;
   datetime m_cooldownUntil;

   // Cache parameter untuk deteksi perubahan live lewat tombol TUNE
   double   m_lastLot;
   double   m_lastLotStep;
   int      m_lastLayers;
   double   m_lastStepPips;
   double   m_lastTpPips;
   double   m_lastSlPips;

   bool HasObsoleteLimitOrders()
   {
      int total = OrdersTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0 || !OrderSelect(ticket)) continue;
         if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
         if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;

         ENUM_ORDER_TYPE otype = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         if(otype == ORDER_TYPE_BUY_LIMIT || otype == ORDER_TYPE_SELL_LIMIT)
            return true;
      }
      return false;
   }

   double ComputeLayerLot(const ZSXGridParams &p, const int layerIndex)
   {
      double minLot = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      if(minLot <= 0.0) minLot = 0.01;

      double rawLot = p.baseLot + (double)layerIndex * p.lotStep;
      if(rawLot < minLot) rawLot = minLot;
      return ZSX_NormalizeLots(m_symbol, rawLot);
   }

   void CleanupCycle(CTrade &trade, const int cooldownSec, const string reasonText)
   {
      m_cycleArmed         = false;
      m_cycleHadOpen       = false;
      m_cycleCloseHit      = false;
      m_lastCloseReason    = "";
      m_placedPendingCount = 0;
      m_prevOpenCount      = 0;
      m_cooldownUntil      = TimeCurrent() + MathMax(0, cooldownSec);

      int delOrd = ZSX_DeleteAllPending(trade, m_symbol, m_magic);
      int clsPos = ZSX_CloseAllPositions(trade, m_symbol, m_magic);

      PrintFormat("[ZS-X Grid Stop] Siklus selesai (%s) -> %d pending dihapus, %d sisa layer ditutup. Cooldown %ds.",
                  reasonText, delOrd, clsPos, MathMax(0, cooldownSec));
   }

   void ArmDualStopCycle(CTrade &trade, const ZSXGridParams &p)
   {
      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double minDist = ZSX_MinStopDistance(m_symbol);
      if(bid <= 0.0 || ask <= 0.0) return;

      int    layers  = MathMax(1, MathMin(10, p.layersPerSide));
      double step    = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.stepPips));
      double tpExtra = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.tpAfterLastPips));
      double slDist  = (p.slPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.slPips) : 0.0;

      if(step < minDist) step = minDist;
      if(tpExtra < minDist) tpExtra = minDist;

      // --- BUY STOP Ladder (di atas Ask saat ini) ---
      double buyAnchor = ask;
      double buyL1     = ZSX_NormalizePrice(m_symbol, buyAnchor + step);
      double buyLast   = ZSX_NormalizePrice(m_symbol, buyAnchor + layers * step);
      double buyTP     = ZSX_NormalizePrice(m_symbol, buyLast + tpExtra);
      double buySL     = 0.0;
      if(slDist > 0.0)
      {
         buySL = ZSX_NormalizePrice(m_symbol, buyL1 - slDist);
         if(buySL > buyL1 - minDist)
            buySL = ZSX_NormalizePrice(m_symbol, buyL1 - minDist);
      }

      // --- SELL STOP Ladder (di bawah Bid saat ini) ---
      double sellAnchor = bid;
      double sellL1     = ZSX_NormalizePrice(m_symbol, sellAnchor - step);
      double sellLast   = ZSX_NormalizePrice(m_symbol, sellAnchor - layers * step);
      double sellTP     = ZSX_NormalizePrice(m_symbol, sellLast - tpExtra);
      double sellSL     = 0.0;
      if(slDist > 0.0)
      {
         sellSL = ZSX_NormalizePrice(m_symbol, sellL1 + slDist);
         if(sellSL < sellL1 + minDist)
            sellSL = ZSX_NormalizePrice(m_symbol, sellL1 + minDist);
      }

      int placed = 0;

      // Pasang N layer BUY STOP bersamaan (default 0.04, 0.03, 0.02, 0.01)
      for(int i = 0; i < layers; i++)
      {
         double entry = ZSX_NormalizePrice(m_symbol, buyAnchor + (i + 1) * step);
         if(entry < ask + minDist) continue;

         double lot = ComputeLayerLot(p, i);
         string cmt = StringFormat("ZSX-GSTOP-B%d", i + 1);

         if(trade.BuyStop(lot, entry, m_symbol, buySL, buyTP, ORDER_TIME_GTC, 0, cmt))
            placed++;
      }

      // Pasang N layer SELL STOP bersamaan (default 0.04, 0.03, 0.02, 0.01)
      for(int i = 0; i < layers; i++)
      {
         double entry = ZSX_NormalizePrice(m_symbol, sellAnchor - (i + 1) * step);
         if(entry > bid - minDist) continue;

         double lot = ComputeLayerLot(p, i);
         string cmt = StringFormat("ZSX-GSTOP-S%d", i + 1);

         if(trade.SellStop(lot, entry, m_symbol, sellSL, sellTP, ORDER_TIME_GTC, 0, cmt))
            placed++;
      }

      if(placed > 0)
      {
         m_cycleArmed         = true;
         m_cycleHadOpen       = false;
         m_cycleCloseHit      = false;
         m_lastCloseReason    = "";
         m_placedPendingCount = placed;
         m_prevOpenCount      = 0;

         int digits = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
         PrintFormat("[ZS-X Grid Stop] Trap %d+%d layer (Lot %.2f..%.2f) terpasang | BUY L1=%s..L%d=%s TP=%s SL=%s | SELL L1=%s..L%d=%s TP=%s SL=%s",
                     layers, layers, ComputeLayerLot(p, 0), ComputeLayerLot(p, layers - 1),
                     DoubleToString(buyL1, digits), layers, DoubleToString(buyLast, digits),
                     DoubleToString(buyTP, digits), DoubleToString(buySL, digits),
                     DoubleToString(sellL1, digits), layers, DoubleToString(sellLast, digits),
                     DoubleToString(sellTP, digits), DoubleToString(sellSL, digits));
      }
      else
      {
         // Gagal pasang (misal market tutup / margin kurang) -> jeda agar tidak spam
         m_cooldownUntil = TimeCurrent() + MathMax(5, p.cooldownSec);
      }
   }

public:
   CModGridScalper()
      : m_symbol(""), m_magic(0),
        m_cycleArmed(false), m_cycleHadOpen(false), m_cycleCloseHit(false),
        m_lastCloseReason(""), m_placedPendingCount(0), m_prevOpenCount(0),
        m_cooldownUntil(0),
        m_lastLot(0.0), m_lastLotStep(0.0), m_lastLayers(0),
        m_lastStepPips(0.0), m_lastTpPips(0.0), m_lastSlPips(0.0) {}

   void Init(const string sym, const long magic)
   {
      m_symbol       = sym;
      m_magic        = magic;
      ResetCycle();
      m_lastLot      = 0.0;
      m_lastLotStep  = 0.0;
      m_lastLayers   = 0;
      m_lastStepPips = 0.0;
      m_lastTpPips   = 0.0;
      m_lastSlPips   = 0.0;
   }

   void ResetCycle()
   {
      m_cycleArmed         = false;
      m_cycleHadOpen       = false;
      m_cycleCloseHit      = false;
      m_lastCloseReason    = "";
      m_placedPendingCount = 0;
      m_prevOpenCount      = 0;
      m_cooldownUntil      = 0;
   }

   // Dipanggil dari OnTradeTransaction saat ada posisi Modul 01 yang close (TP/SL/manual)
   void NotifyDealClosed(const ENUM_DEAL_REASON reason)
   {
      if(!m_cycleArmed && !m_cycleHadOpen)
         return;

      m_cycleCloseHit = true;
      if(reason == DEAL_REASON_TP)      m_lastCloseReason = "KENA TP";
      else if(reason == DEAL_REASON_SL) m_lastCloseReason = "KENA SL";
      else                              m_lastCloseReason = "POSISI TUTUP";
   }

   void OnTick(CTrade &trade,
               const ZSXGridParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      int    bCnt = 0, sCnt = 0, pendingCount = 0;
      double bLots = 0.0, sLots = 0.0, fltPL = 0.0;
      ZSX_CountExposure(m_symbol, m_magic, bCnt, sCnt, bLots, sLots, fltPL, pendingCount);
      int openPos = bCnt + sCnt;

      // 1. Jika ada posisi siklus yang baru kena TP atau SL -> HAPUS SEMUA SISA PENDING & TUTUP LAYER
      if(m_cycleCloseHit)
      {
         CleanupCycle(trade, p.cooldownSec, (m_lastCloseReason != "") ? m_lastCloseReason : "KENA TP/SL");
         return;
      }

      // Backup deteksi jika posisi berkurang antar tick (misal MT5 sempat terputus saat kena TP/SL)
      if(m_cycleHadOpen && openPos < m_prevOpenCount)
      {
         CleanupCycle(trade, p.cooldownSec, "KENA TP/SL (SYNC)");
         return;
      }

      // Backup deteksi jika pending sebagian sudah ter-trigger & langsung tutup menyisakan pending yatim
      if(openPos == 0 && pendingCount > 0)
      {
         if(m_cycleHadOpen || (m_placedPendingCount > 0 && pendingCount < m_placedPendingCount))
         {
            CleanupCycle(trade, p.cooldownSec, "SISA PENDING DIBERSIHKAN");
            return;
         }
      }

      // 2. Jika Mode Aman / Graceful Switch -> jangan pasang siklus baru
      if(manageOnly)
      {
         if(openPos > 0)
         {
            m_cycleArmed    = true;
            m_cycleHadOpen  = true;
            m_prevOpenCount = openPos;
         }
         else if(pendingCount == 0)
         {
            m_cycleArmed         = false;
            m_cycleHadOpen       = false;
            m_placedPendingCount = 0;
            m_prevOpenCount      = 0;
         }
         return;
      }

      // Deteksi perubahan parameter live dari tombol TUNE di Web Dashboard
      bool tuned = (m_lastLayers > 0 && (MathAbs(p.baseLot         - m_lastLot)      > 1e-6 ||
                                         MathAbs(p.lotStep         - m_lastLotStep)  > 1e-6 ||
                                         p.layersPerSide          != m_lastLayers          ||
                                         MathAbs(p.stepPips        - m_lastStepPips) > 1e-6 ||
                                         MathAbs(p.tpAfterLastPips - m_lastTpPips)   > 1e-6 ||
                                         MathAbs(p.slPips          - m_lastSlPips)   > 1e-6));
      m_lastLot      = p.baseLot;
      m_lastLotStep  = p.lotStep;
      m_lastLayers   = p.layersPerSide;
      m_lastStepPips = p.stepPips;
      m_lastTpPips   = p.tpAfterLastPips;
      m_lastSlPips   = p.slPips;

      // 3. Jika sedang ada posisi aktif -> biarkan berjalan hingga kena TP atau SL
      if(openPos > 0)
      {
         m_cycleArmed    = true;
         m_cycleHadOpen  = true;
         m_prevOpenCount = openPos;
         return;
      }

      // 4. Jika 0 posisi aktif tapi ada pending order
      if(pendingCount > 0)
      {
         // Bersihkan sisa BUY LIMIT / SELL LIMIT lama jika baru upgrade
         if(HasObsoleteLimitOrders())
         {
            ZSX_DeleteAllPending(trade, m_symbol, m_magic);
            ResetCycle();
            return;
         }

         // Jika user mengubah TUNE saat belum ada posisi terbuka, susun ulang Stop Grid
         if(tuned)
         {
            ZSX_DeleteAllPending(trade, m_symbol, m_magic);
            ResetCycle();
            if(spreadOk)
               ArmDualStopCycle(trade, p);
            return;
         }

         // Pulihkan status armed (jika MT5 baru restart saat trap sedang menunggu)
         m_cycleArmed = true;
         if(m_placedPendingCount == 0)
            m_placedPendingCount = pendingCount;
         return;
      }

      // 5. Tidak ada posisi aktif dan tidak ada pending -> cek cooldown lalu pasang siklus baru
      if(!spreadOk)
         return;

      if(m_cycleHadOpen)
      {
         m_cycleArmed         = false;
         m_cycleHadOpen       = false;
         m_placedPendingCount = 0;
         m_prevOpenCount      = 0;
         m_cooldownUntil      = TimeCurrent() + MathMax(0, p.cooldownSec);
         return;
      }

      if(TimeCurrent() < m_cooldownUntil)
         return;

      ArmDualStopCycle(trade, p);
   }
};

#endif
