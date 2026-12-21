//+------------------------------------------------------------------+
//|                                     ZSX_ModGilinganRecovery.mqh  |
//|     ZS-X GILINGAN RECOVERY v5.20 — Split Layer (15 Params)       |
//|  - Entry RSI Periode 3: >= 51 BUY, <= 49 SELL (tanpa TP/SL awal) |
//|  - Normal: baseLot x maxLayers (jarak layerStepUSD)              |
//|  - Cut Loss: Tutup semua layer -> total lot dibagi rata maxLayers|
//|    saat Recovery (jarak recoveryLayerStepUSD lebih lebar)        |
//|  - Reset ke baseLot jika lewat maxLot. TP/SL+ muncul stlh BEP+tr |
//+------------------------------------------------------------------+
#ifndef __ZSX_MOD_GILINGAN_RECOVERY_MQH__
#define __ZSX_MOD_GILINGAN_RECOVERY_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"
#include "ZSX_TradeUtils.mqh"

struct ZSXGilingRecSide
{
   int    count;
   double totalLots;
   double totalPL;
   double lowestOpen;
   double highestOpen;
   double lastLot;
   double avgPrice;
};

class CModGilinganRecovery
{
private:
   string          m_symbol;
   long            m_magic;
   int             m_rsiH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cRsiPer;

   string          m_gvDebtKey;
   string          m_gvLotKey;
   string          m_gvRecLotKey;

   double          m_recoveryDebt;     // Akumulasi rugi Cut Loss yang wajib ditutup dulu
   double          m_recoveryLot;      // Total lot target recovery aktif (dibagi rata maxLayers per layer!)
   double          m_pendingReopenLot; // Penanda reopen recovery instan tepat setelah Cut Loss
   bool            m_inRecoveryCycle;  // True saat basket terbuka sedang berjalan dalam mode Recovery (split + step lebar)
   bool            m_tpSlActive;       // True saat fase recovery 100% lunas & TP/SL+ sudah muncul

   // Kolektor khusus Cut Loss yang dipicu EA (anti tertimpa lot 1 deal saat 5 layer tutup serentak!)
   bool            m_eaCutPending;
   int             m_eaCutExpected;
   int             m_eaCutSeen;
   double          m_eaCutPresetLot;
   double          m_eaCutNetPL;
   datetime        m_eaCutDeadline;

   // Kolektor khusus Panen TP instan yang dipicu EA
   bool            m_eaTpPending;
   int             m_eaTpExpected;
   int             m_eaTpSeen;
   double          m_eaTpNetPL;
   datetime        m_eaTpDeadline;

   // Kolektor burst 1 detik untuk close eksternal (TP/SL+ broker atau close manual)
   bool            m_extActive;
   bool            m_extAllowReopen;
   double          m_extClosedLots;
   double          m_extLastLot;
   double          m_extNetPL;
   datetime        m_extFlushAt;

   datetime        m_lastEntryTime;
   datetime        m_lastProfitClose;

   // Info live untuk HUD MT5
   double          m_hudRsi;
   string          m_hudPhase;

   void ReleaseHandle()
   {
      if(m_rsiH != INVALID_HANDLE) { IndicatorRelease(m_rsiH); m_rsiH = INVALID_HANDLE; }
   }

   bool EnsureHandle(const ZSXGilingRecParams &p)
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

   void PersistState()
   {
      if(MQLInfoInteger(MQL_TESTER))
         return;
      if(m_gvDebtKey != "")
      {
         if(m_recoveryDebt > 0.0001) GlobalVariableSet(m_gvDebtKey, m_recoveryDebt);
         else                        GlobalVariableDel(m_gvDebtKey);
      }
      if(m_gvLotKey != "")
      {
         if(m_pendingReopenLot > 0.0001) GlobalVariableSet(m_gvLotKey, m_pendingReopenLot);
         else                            GlobalVariableDel(m_gvLotKey);
      }
      if(m_gvRecLotKey != "")
      {
         if(m_recoveryLot > 0.0001) GlobalVariableSet(m_gvRecLotKey, m_recoveryLot);
         else                       GlobalVariableDel(m_gvRecLotKey);
      }
   }

   void ResetSide(ZSXGilingRecSide &s)
   {
      s.count       = 0;
      s.totalLots   = 0.0;
      s.totalPL     = 0.0;
      s.lowestOpen  = 0.0;
      s.highestOpen = 0.0;
      s.lastLot     = 0.0;
      s.avgPrice    = 0.0;
   }

   void ScanSide(const ENUM_POSITION_TYPE side, ZSXGilingRecSide &s)
   {
      ResetSide(s);
      double   weightedSum = 0.0;
      datetime newestTime  = 0;

      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double   openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double   vol    = PositionGetDouble(POSITION_VOLUME);
         double   pl     = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         datetime pTime  = (datetime)PositionGetInteger(POSITION_TIME);

         if(s.count == 0)
         {
            s.lowestOpen  = openPx;
            s.highestOpen = openPx;
            s.lastLot     = vol;
            newestTime    = pTime;
         }
         else
         {
            if(openPx < s.lowestOpen)  s.lowestOpen  = openPx;
            if(openPx > s.highestOpen) s.highestOpen = openPx;
            if(pTime >= newestTime)    { newestTime = pTime; s.lastLot = vol; }
         }

         s.count++;
         s.totalLots += vol;
         s.totalPL   += pl;
         weightedSum += openPx * vol;
      }

      if(s.totalLots > 0.0)
         s.avgPrice = weightedSum / s.totalLots;
   }

   // Nilai mata uang akun per pergerakan 1.00 harga chart untuk total lot tertentu
   double ValuePerPriceUnit(const double totalLots) const
   {
      double tickVal  = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickVal <= 0.0 || tickSize <= 0.0 || totalLots <= 0.0)
         return 0.0;
      return (tickVal / tickSize) * totalLots;
   }

   // Bersihkan TP/SL lama saat layer baru ditambahkan (kembali ke mode menggiling recovery)
   void ClearSideStops(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int total = PositionsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != m_symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != m_magic) continue;
         if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

         double currSL = PositionGetDouble(POSITION_SL);
         double currTP = PositionGetDouble(POSITION_TP);
         if(currSL != 0.0 || currTP != 0.0)
            trade.PositionModify(ticket, 0.0, 0.0);
      }
      m_tpSlActive = false;
   }

   // Terapkan SL+ (hanya geser searah profit, tidak pernah mundur) & TP ke semua layer sisi aktif
   void ApplySideStops(CTrade &trade,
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
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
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

         if(targetTP == 0.0 && currTP != 0.0)
            newTP = 0.0;

         if(newSL != currSL || newTP != currTP)
            trade.PositionModify(ticket, newSL, newTP);
      }
   }

   int CloseSideGuaranteed(CTrade &trade, const ENUM_POSITION_TYPE side)
   {
      int closed = 0;
      for(int pass = 0; pass < 3; pass++)
      {
         closed += ZSX_CloseSidePositions(trade, m_symbol, m_magic, side);
         ZSXGilingRecSide chk;
         ScanSide(side, chk);
         if(chk.count == 0)
            break;
      }
      return closed;
   }

   // Recovery lunas dulu (BEP + Hutang + Trigger) -> baru muncul TP Trailing & SL+ Trailing!
   // Saat profit lanjut: BUY -> TP & SL+ terus geser ke ATAS | SELL -> TP & SL+ terus geser ke BAWAH
   bool ManageRecoveryTpAndSlPlus(CTrade &trade,
                                  const ZSXGilingRecParams &p,
                                  const ENUM_POSITION_TYPE side,
                                  const ZSXGilingRecSide &s)
   {
      if(s.count == 0 || s.totalLots <= 0.0)
      {
         m_tpSlActive = false;
         return false;
      }

      double bid     = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask     = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      double pt      = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      double minDist = ZSX_MinStopDistance(m_symbol);
      double vpp     = ValuePerPriceUnit(s.totalLots);
      if(bid <= 0.0 || ask <= 0.0 || vpp <= 0.0)
         return false;

      // Hitung harga BEP Recovery sebenarnya (termasuk seluruh m_recoveryDebt + swap)
      double debtNeed   = MathMax(0.0, m_recoveryDebt);
      double remMoney   = debtNeed - s.totalPL; // <= 0 artinya seluruh hutang recovery sudah tertutup!
      double recBepPx   = (side == POSITION_TYPE_BUY)
                          ? (bid + remMoney / vpp)
                          : (ask - remMoney / vpp);

      double trigDist   = ZSX_PipsToPrice(m_symbol, MathMax(1.0, p.recoveryTriggerPips));
      double lockDist   = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.slPlusLockPips));
      double trailDist  = (p.slPlusTrailPips > 0.0) ? ZSX_PipsToPrice(m_symbol, p.slPlusTrailPips) : 0.0;
      double tpDist     = (p.tpPips > 0.0)          ? ZSX_PipsToPrice(m_symbol, p.tpPips)          : 0.0;

      if(tpDist > 0.0 && tpDist <= lockDist + minDist)
         tpDist = lockDist + minDist + ZSX_PipsToPrice(m_symbol, 2.0);

      double gainAboveRec = (side == POSITION_TYPE_BUY) ? (bid - recBepPx) : (recBepPx - ask);

      // Belum melewati fase recovery + trigger -> tahan dulu, JANGAN pasang TP/SL+!
      if(!m_tpSlActive && gainAboveRec < trigDist)
      {
         if(debtNeed > 0.01)
            m_hudPhase = StringFormat("RECOVERY HUTANG (%.1f/%.1f)", s.totalPL, debtNeed);
         else if(s.count >= 2)
            m_hudPhase = StringFormat("GILING %d LAYER -> TUNGGU REC", s.count);
         else
            m_hudPhase = "TUNGGU RECOVERY -> TP/SL+";
         return false;
      }

      // Close instan hanya jika Trailing SL+ dimatikan (slPlusTrailPips == 0)
      datetime now = TimeCurrent();
      if(trailDist <= 0.0 && tpDist > 0.0 && gainAboveRec >= tpDist && s.totalPL > debtNeed)
      {
         m_tpSlActive   = false;
         m_eaTpPending  = true;
         m_eaTpExpected = s.count;
         m_eaTpSeen     = 0;
         m_eaTpNetPL    = 0.0;
         m_eaTpDeadline = now + 2;
         int cls = CloseSideGuaranteed(trade, side);
         if(cls <= 0) m_eaTpPending = false;
         else if(m_eaTpPending)
         {
            m_eaTpExpected = cls;
            if(m_eaTpSeen >= m_eaTpExpected) FlushEaTp();
         }
         PrintFormat("[ZS-X Gilingan Rec] TARGET TP RECOVERY TERCAPAI! Tutup %d layer | Net +%.2f (Hutang %.2f)",
                     cls, s.totalPL, debtNeed);
         m_lastProfitClose = now;
         m_hudPhase        = "TP PROFIT TERCAPAI!";
         return true;
      }

      // FASE RECOVERY LULUS -> TP & SL+ IKUT BERGERAK SEARAH PROFIT!
      // BUY  -> TP geser ke ATAS mengikuti Bid | SL+ ikut naik mengunci profit
      // SELL -> TP geser ke BAWAH mengikuti Ask | SL+ ikut turun mengunci profit
      m_tpSlActive = true;
      m_hudPhase   = (side == POSITION_TYPE_BUY) ? "TRAIL TP & SL+ NAIK (BUY)" : "TRAIL TP & SL+ TURUN (SELL)";

      double targetTP = 0.0;
      double candSL   = 0.0;

      if(side == POSITION_TYPE_BUY)
      {
         double floorSL = recBepPx + lockDist;
         candSL = floorSL;
         if(trailDist > 0.0)
         {
            double trSL = bid - trailDist;
            if(trSL > candSL) candSL = trSL;
         }
         if(candSL > bid - minDist)
            candSL = bid - minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         if(tpDist > 0.0)
         {
            double baseTP = recBepPx + tpDist;
            double dynTP  = bid + tpDist;
            targetTP = (trailDist > 0.0) ? MathMax(baseTP, dynTP) : baseTP;
            if(targetTP < bid + minDist) targetTP = bid + minDist;
            targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         }
      }
      else
      {
         double floorSL = recBepPx - lockDist;
         candSL = floorSL;
         if(trailDist > 0.0)
         {
            double trSL = ask + trailDist;
            if(trSL < candSL) candSL = trSL;
         }
         if(candSL < ask + minDist)
            candSL = ask + minDist;
         candSL = ZSX_NormalizePrice(m_symbol, candSL);

         if(tpDist > 0.0)
         {
            double baseTP = recBepPx - tpDist;
            double dynTP  = ask - tpDist;
            targetTP = (trailDist > 0.0) ? MathMin(baseTP, dynTP) : baseTP;
            if(targetTP > ask - minDist) targetTP = ask - minDist;
            targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         }
      }

      ApplySideStops(trade, side, bid, ask, pt, minDist, candSL, targetTP);
      return false;
   }

   // Hitung lot per layer saat mode Recovery: total lot recovery dibagi rata maxLayers
   double CalcRecoveryLayerLot(const double totalRecLot, const int maxLay, const double baseLot, const double maxLotCap) const
   {
      double minLot = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      if(minLot <= 0.0) minLot = 0.01;
      double raw = totalRecLot / (double)MathMax(1, maxLay);
      if(raw < minLot) raw = minLot;
      double cap = MathMax(baseLot, maxLotCap);
      if(raw > cap) raw = cap;
      return ZSX_NormalizeLots(m_symbol, raw);
   }

   void FlushEaCutLoss()
   {
      if(!m_eaCutPending)
         return;

      if(m_eaCutNetPL < 0.0)
         m_recoveryDebt += MathAbs(m_eaCutNetPL);
      else if(m_eaCutNetPL > 0.0)
         m_recoveryDebt = MathMax(0.0, m_recoveryDebt - m_eaCutNetPL);

      if(m_eaCutPresetLot > 0.0001)
      {
         m_recoveryLot      = m_eaCutPresetLot;
         m_pendingReopenLot = m_eaCutPresetLot;
      }

      PrintFormat("[ZS-X Gilingan Rec] CUT LOSS EA selesai (%d/%d deal | Net %.2f) | Hutang: %.2f | Target Total Rec: %.2f",
                  m_eaCutSeen, m_eaCutExpected, m_eaCutNetPL, m_recoveryDebt, m_recoveryLot);

      m_eaCutPending   = false;
      m_eaCutExpected  = 0;
      m_eaCutSeen      = 0;
      m_eaCutPresetLot = 0.0;
      m_eaCutNetPL     = 0.0;
      m_eaCutDeadline  = 0;
      m_tpSlActive     = false;
      PersistState();
   }

   void FlushEaTp()
   {
      if(!m_eaTpPending)
         return;

      double closedPL   = m_eaTpNetPL;
      m_recoveryDebt    = MathMax(0.0, m_recoveryDebt - closedPL);
      m_lastProfitClose = TimeCurrent();

      if(m_recoveryDebt <= 0.01)
      {
         m_recoveryDebt     = 0.0;
         m_recoveryLot      = 0.0;
         m_pendingReopenLot = 0.0;
         m_inRecoveryCycle  = false;
         PrintFormat("[ZS-X Gilingan Rec] RECOVERY LUNAS + TP (+%.2f)! Lot kembali normal ke Base Lot.", closedPL);
      }
      else
      {
         PrintFormat("[ZS-X Gilingan Rec] TP parsial (+%.2f) | Sisa Hutang: %.2f | Target Total Rec: %.2f",
                     closedPL, m_recoveryDebt, m_recoveryLot);
      }

      m_eaTpPending  = false;
      m_eaTpExpected = 0;
      m_eaTpSeen     = 0;
      m_eaTpNetPL    = 0.0;
      m_eaTpDeadline = 0;
      m_tpSlActive   = false;
      PersistState();
   }

   void FlushExternalBatch(const ZSXGilingRecParams &p)
   {
      if(!m_extActive)
         return;

      double closedLots  = m_extClosedLots;
      double batchPL     = m_extNetPL;
      bool   allowReopen = m_extAllowReopen;

      m_extActive      = false;
      m_extAllowReopen = true;
      m_extClosedLots  = 0.0;
      m_extLastLot     = 0.0;
      m_extNetPL       = 0.0;
      m_extFlushAt     = 0;
      m_tpSlActive     = false;

      if(batchPL < 0.0)
      {
         m_recoveryDebt += MathAbs(batchPL);
         if(allowReopen && closedLots > 0.0)
         {
            double maxL = MathMax(p.baseLot, p.maxLot);
            if(closedLots > maxL + 1e-6)
            {
               // Melewati batas maxLot -> reset kembali ke baseLot awal
               m_recoveryLot      = 0.0;
               m_pendingReopenLot = 0.0;
               m_inRecoveryCycle  = false;
               PrintFormat("[ZS-X Gilingan Rec] CLOSE RUGI melewati MaxLot (%.2f > %.2f) -> RESET ke Base Lot %.2f",
                           closedLots, maxL, p.baseLot);
            }
            else
            {
               m_recoveryLot      = ZSX_NormalizeLots(m_symbol, closedLots);
               m_pendingReopenLot = m_recoveryLot;
               int maxLay         = MathMax(1, MathMin(30, p.maxLayers));
               double perLay      = CalcRecoveryLayerLot(m_recoveryLot, maxLay, p.baseLot, maxL);
               PrintFormat("[ZS-X Gilingan Rec] CLOSE RUGI selesai (Total %.2f | Net %.2f) | Hutang: %.2f | Rec Split: %.2f / %d = %.2f/layer",
                           closedLots, batchPL, m_recoveryDebt, m_recoveryLot, maxLay, perLay);
            }
         }
      }
      else
      {
         m_recoveryDebt    = MathMax(0.0, m_recoveryDebt - batchPL);
         m_lastProfitClose = TimeCurrent();
         if(m_recoveryDebt <= 0.01)
         {
            m_recoveryDebt     = 0.0;
            m_recoveryLot      = 0.0;
            m_pendingReopenLot = 0.0;
            m_inRecoveryCycle  = false;
            PrintFormat("[ZS-X Gilingan Rec] RECOVERY LUNAS + PROFIT (+%.2f)! Kembali ke Base Lot normal.", batchPL);
         }
         else
         {
            PrintFormat("[ZS-X Gilingan Rec] Profit parsial (+%.2f) | Sisa Hutang: %.2f | Target Total Rec: %.2f",
                        batchPL, m_recoveryDebt, m_recoveryLot);
         }
      }
      PersistState();
   }

public:
   CModGilinganRecovery()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_cTF(PERIOD_M1), m_cRsiPer(0),
        m_gvDebtKey(""), m_gvLotKey(""), m_gvRecLotKey(""),
        m_recoveryDebt(0.0), m_recoveryLot(0.0), m_pendingReopenLot(0.0), m_inRecoveryCycle(false), m_tpSlActive(false),
        m_eaCutPending(false), m_eaCutExpected(0), m_eaCutSeen(0), m_eaCutPresetLot(0.0), m_eaCutNetPL(0.0), m_eaCutDeadline(0),
        m_eaTpPending(false), m_eaTpExpected(0), m_eaTpSeen(0), m_eaTpNetPL(0.0), m_eaTpDeadline(0),
        m_extActive(false), m_extAllowReopen(true), m_extClosedLots(0.0), m_extLastLot(0.0), m_extNetPL(0.0), m_extFlushAt(0),
        m_lastEntryTime(0), m_lastProfitClose(0),
        m_hudRsi(50.0), m_hudPhase("STANDBY RSI(3)")
   {
   }

   void Init(const string sym, const long magic)
   {
      m_symbol          = sym;
      m_magic           = magic;
      m_tpSlActive      = false;
      m_inRecoveryCycle = false;
      m_eaCutPending    = false; m_eaCutExpected = 0; m_eaCutSeen = 0; m_eaCutPresetLot = 0.0; m_eaCutNetPL = 0.0; m_eaCutDeadline = 0;
      m_eaTpPending     = false; m_eaTpExpected  = 0; m_eaTpSeen  = 0; m_eaTpNetPL  = 0.0; m_eaTpDeadline  = 0;
      m_extActive       = false; m_extAllowReopen = true; m_extClosedLots = 0.0; m_extLastLot = 0.0; m_extNetPL = 0.0; m_extFlushAt = 0;
      m_lastEntryTime   = 0;
      m_lastProfitClose = 0;

      string pref   = StringFormat("ZSX_GR_%I64d_%s_%I64d",
                                   AccountInfoInteger(ACCOUNT_LOGIN), sym, magic);
      m_gvDebtKey   = pref + "_DEBT";
      m_gvLotKey    = pref + "_LOT";
      m_gvRecLotKey = pref + "_RLOT";

      m_recoveryDebt     = 0.0;
      m_pendingReopenLot = 0.0;
      m_recoveryLot      = 0.0;
      if(!MQLInfoInteger(MQL_TESTER))
      {
         if(GlobalVariableCheck(m_gvDebtKey))   m_recoveryDebt     = MathMax(0.0, GlobalVariableGet(m_gvDebtKey));
         if(GlobalVariableCheck(m_gvLotKey))    m_pendingReopenLot = MathMax(0.0, GlobalVariableGet(m_gvLotKey));
         if(GlobalVariableCheck(m_gvRecLotKey)) m_recoveryLot      = MathMax(0.0, GlobalVariableGet(m_gvRecLotKey));
      }
      if(m_recoveryDebt > 0.01 || m_recoveryLot > 0.0001)
         m_inRecoveryCycle = true;
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   // Dipanggil saat Emergency CLOSE_ALL / Equity Guard / Daily Target agar tidak auto-reopen
   void ResetRecoveryState()
   {
      m_recoveryDebt     = 0.0;
      m_recoveryLot      = 0.0;
      m_pendingReopenLot = 0.0;
      m_inRecoveryCycle  = false;
      m_tpSlActive       = false;
      m_eaCutPending     = false; m_eaCutExpected = 0; m_eaCutSeen = 0; m_eaCutPresetLot = 0.0; m_eaCutNetPL = 0.0; m_eaCutDeadline = 0;
      m_eaTpPending      = false; m_eaTpExpected  = 0; m_eaTpSeen  = 0; m_eaTpNetPL  = 0.0; m_eaTpDeadline  = 0;
      m_extActive        = false; m_extAllowReopen = true; m_extClosedLots = 0.0; m_extLastLot = 0.0; m_extNetPL = 0.0; m_extFlushAt = 0;
      PersistState();
   }

   // Dipanggil dari OnTradeTransaction: pisahkan Cut Loss EA, TP EA, dan Close Eksternal (anti salah timpa lot 5 layer!)
   void OnDealClosed(const double netProfit,
                     const double dealVol,
                     const int remainingOpen,
                     const ZSXGilingRecParams &p,
                     const bool allowAutoReopen)
   {
      if(m_eaCutPending)
      {
         m_eaCutNetPL += netProfit;
         m_eaCutSeen++;
         if(m_eaCutSeen >= m_eaCutExpected)
            FlushEaCutLoss();
         return;
      }

      if(m_eaTpPending)
      {
         m_eaTpNetPL += netProfit;
         m_eaTpSeen++;
         if(m_eaTpSeen >= m_eaTpExpected)
            FlushEaTp();
         return;
      }

      m_extActive       = true;
      m_extAllowReopen  = allowAutoReopen;
      m_extClosedLots  += dealVol;
      m_extLastLot      = dealVol;
      m_extNetPL       += netProfit;
      m_extFlushAt      = (remainingOpen == 0) ? (TimeCurrent() + 1) : (TimeCurrent() + 5);
   }

   string GetHudLine() const
   {
      double showLot = (m_pendingReopenLot > 0.0001) ? m_pendingReopenLot : m_recoveryLot;
      int    rsiShow = (m_cRsiPer > 0) ? m_cRsiPer : 3;
      string modeTag = (m_inRecoveryCycle || m_recoveryDebt > 0.01) ? "REC-SPLIT" : "NORMAL";
      return StringFormat("[%s] RSI(%d): %.1f | %s | Hutang: %.2f | RecTot: %.2f",
                          modeTag, rsiShow, m_hudRsi, m_hudPhase, m_recoveryDebt, showLot);
   }

   void OnTick(CTrade &trade,
               const ZSXGilingRecParams &p,
               const bool manageOnly,
               const bool spreadOk)
   {
      if(!EnsureHandle(p))
         return;

      double rsiBuf[1];
      if(CopyBuffer(m_rsiH, 0, 0, 1, rsiBuf) < 1)
         return;
      double rsiVal = rsiBuf[0];
      m_hudRsi = rsiVal;

      ZSXGilingRecSide buyS, sellS;
      ScanSide(POSITION_TYPE_BUY,  buyS);
      ScanSide(POSITION_TYPE_SELL, sellS);

      datetime now = TimeCurrent();

      // Selesaikan burst kolektor deal jika sudah melewati batas waktu / posisi sudah 0
      if(m_eaCutPending && now >= m_eaCutDeadline)
         FlushEaCutLoss();
      if(m_eaTpPending && now >= m_eaTpDeadline)
         FlushEaTp();
      if(m_extActive && buyS.count == 0 && sellS.count == 0 && now >= m_extFlushAt)
         FlushExternalBatch(p);

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      if(buyS.count == 0 && sellS.count == 0)
         m_tpSlActive = false;

      // 1. Selalu kawal TP & SL+ Post-Recovery (termasuk saat Mode Aman)
      if(buyS.count > 0)
      {
         if(ManageRecoveryTpAndSlPlus(trade, p, POSITION_TYPE_BUY, buyS))
            return;
      }
      if(sellS.count > 0)
      {
         if(ManageRecoveryTpAndSlPlus(trade, p, POSITION_TYPE_SELL, sellS))
            return;
      }

      if(manageOnly)
         return;

      int    maxLay     = MathMax(1, MathMin(30, p.maxLayers));
      double normStep   = MathMax(0.05, p.layerStepUSD);
      double recStep    = (p.recoveryLayerStepUSD > 0.0) ? MathMax(0.05, p.recoveryLayerStepUSD) : normStep;
      double cutDist    = MathMax(0.0, p.cutLossStepUSD);
      double maxLotCap  = MathMax(p.baseLot, p.maxLot);
      bool   isRecMode  = (m_inRecoveryCycle || m_recoveryDebt > 0.01 || m_recoveryLot > 0.0001);
      double activeStep = isRecMode ? recStep : normStep;

      // 2. CEK CUT LOSS OTOMATIS -> Tutup semua layer & kunci total lot untuk dibagi rata saat Recovery (reset bila > maxLot)
      if(buyS.count > 0)
      {
         bool hitDistCut = (cutDist > 0.0 && buyS.count >= maxLay && bid <= buyS.lowestOpen - cutDist);
         if(hitDistCut)
         {
            double cutLotSum  = buyS.totalLots;
            bool   overMaxCap = (cutLotSum > maxLotCap + 1e-6);
            double lockedLot  = overMaxCap ? 0.0 : ZSX_NormalizeLots(m_symbol, cutLotSum);
            double perRecLay  = overMaxCap ? p.baseLot : CalcRecoveryLayerLot(lockedLot, maxLay, p.baseLot, maxLotCap);
            m_tpSlActive       = false;
            m_eaCutPending     = true;
            m_eaCutExpected    = buyS.count;
            m_eaCutSeen        = 0;
            m_eaCutPresetLot   = lockedLot;
            m_eaCutNetPL       = 0.0;
            m_eaCutDeadline    = now + 2;
            m_recoveryLot      = lockedLot;
            m_pendingReopenLot = lockedLot;
            m_inRecoveryCycle  = !overMaxCap;
            PersistState();
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            if(cls <= 0) m_eaCutPending = false;
            else if(m_eaCutPending)
            {
               m_eaCutExpected = cls;
               if(m_eaCutSeen >= m_eaCutExpected) FlushEaCutLoss();
            }
            if(overMaxCap)
               PrintFormat("[ZS-X Gilingan Rec] CUT LOSS BUY (%dL | Total %.2f > MaxLot %.2f) -> RESET ke Base Lot %.2f!",
                           cls, cutLotSum, maxLotCap, p.baseLot);
            else
               PrintFormat("[ZS-X Gilingan Rec] CUT LOSS BUY (%dL | Total %.2f | PL %.2f) -> Recovery Split %.2f/%d = %.2f/layer!",
                           cls, cutLotSum, buyS.totalPL, lockedLot, maxLay, perRecLay);
            return;
         }
      }

      if(sellS.count > 0)
      {
         bool hitDistCut = (cutDist > 0.0 && sellS.count >= maxLay && ask >= sellS.highestOpen + cutDist);
         if(hitDistCut)
         {
            double cutLotSum  = sellS.totalLots;
            bool   overMaxCap = (cutLotSum > maxLotCap + 1e-6);
            double lockedLot  = overMaxCap ? 0.0 : ZSX_NormalizeLots(m_symbol, cutLotSum);
            double perRecLay  = overMaxCap ? p.baseLot : CalcRecoveryLayerLot(lockedLot, maxLay, p.baseLot, maxLotCap);
            m_tpSlActive       = false;
            m_eaCutPending     = true;
            m_eaCutExpected    = sellS.count;
            m_eaCutSeen        = 0;
            m_eaCutPresetLot   = lockedLot;
            m_eaCutNetPL       = 0.0;
            m_eaCutDeadline    = now + 2;
            m_recoveryLot      = lockedLot;
            m_pendingReopenLot = lockedLot;
            m_inRecoveryCycle  = !overMaxCap;
            PersistState();
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            if(cls <= 0) m_eaCutPending = false;
            else if(m_eaCutPending)
            {
               m_eaCutExpected = cls;
               if(m_eaCutSeen >= m_eaCutExpected) FlushEaCutLoss();
            }
            if(overMaxCap)
               PrintFormat("[ZS-X Gilingan Rec] CUT LOSS SELL (%dL | Total %.2f > MaxLot %.2f) -> RESET ke Base Lot %.2f!",
                           cls, cutLotSum, maxLotCap, p.baseLot);
            else
               PrintFormat("[ZS-X Gilingan Rec] CUT LOSS SELL (%dL | Total %.2f | PL %.2f) -> Recovery Split %.2f/%d = %.2f/layer!",
                           cls, cutLotSum, sellS.totalPL, lockedLot, maxLay, perRecLay);
            return;
         }
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI (TAHAN)";
         return;
      }

      // 3. SISTEM MENGGILING (NORMAL: baseLot & normStep | RECOVERY: totalRec/maxLayers & recStep lebih lebar)
      if(buyS.count > 0 && buyS.count < maxLay && !m_tpSlActive)
      {
         if(ask <= buyS.lowestOpen - activeStep && now >= m_lastEntryTime + 1)
         {
            double nextLot = (isRecMode && m_recoveryLot > 0.0001)
                             ? CalcRecoveryLayerLot(m_recoveryLot, maxLay, p.baseLot, maxLotCap)
                             : ZSX_NormalizeLotsNearest(m_symbol, MathMin(MathMax(0.01, p.baseLot), maxLotCap));
            string cmt     = isRecMode
                             ? StringFormat("ZSX-GIL-REC-B%d", buyS.count + 1)
                             : StringFormat("ZSX-GIL-B%d", buyS.count + 1);
            if(trade.Buy(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_BUY);
               PrintFormat("[ZS-X Gilingan Rec] %s BUY Layer #%d/%d (%.2f lot) @ %.3f (Step %.2f USD)",
                           isRecMode ? "REC-SPLIT" : "GILING",
                           buyS.count + 1, maxLay, nextLot, ask, activeStep);
            }
         }
         return;
      }

      if(sellS.count > 0 && sellS.count < maxLay && !m_tpSlActive)
      {
         if(bid >= sellS.highestOpen + activeStep && now >= m_lastEntryTime + 1)
         {
            double nextLot = (isRecMode && m_recoveryLot > 0.0001)
                             ? CalcRecoveryLayerLot(m_recoveryLot, maxLay, p.baseLot, maxLotCap)
                             : ZSX_NormalizeLotsNearest(m_symbol, MathMin(MathMax(0.01, p.baseLot), maxLotCap));
            string cmt     = isRecMode
                             ? StringFormat("ZSX-GIL-REC-S%d", sellS.count + 1)
                             : StringFormat("ZSX-GIL-S%d", sellS.count + 1);
            if(trade.Sell(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_SELL);
               PrintFormat("[ZS-X Gilingan Rec] %s SELL Layer #%d/%d (%.2f lot) @ %.3f (Step %.2f USD)",
                           isRecMode ? "REC-SPLIT" : "GILING",
                           sellS.count + 1, maxLay, nextLot, bid, activeStep);
            }
         }
         return;
      }

      // Jika sudah ada posisi terbuka, hapus sisa pending entry (OCO)
      if((buyS.count > 0 || sellS.count > 0) && OrdersTotal() > 0)
         ZSX_DeleteAllPending(trade, m_symbol, m_magic);

      // 4. ENTRY BARU (PENDING LIMIT + STOP BERDASARKAN RSI)
      //    - RSI <= rsiBuyLevel (default 20)  -> pasang BUY LIMIT & BUY STOP
      //    - RSI >= rsiSellLevel (default 75) -> pasang SELL LIMIT & SELL STOP
      if(buyS.count == 0 && sellS.count == 0)
      {
         if(m_eaCutPending || m_eaTpPending || m_extActive)
            return;

         bool isInstantReopen = (m_pendingReopenLot > 0.0001);
         bool isRecEntry      = (isInstantReopen || m_recoveryDebt > 0.01);

         // Hitung pending aktif milik EA ini
         int    pendCount = 0;
         int    totOrd    = OrdersTotal();
         for(int i = 0; i < totOrd; i++)
         {
            ulong tk = OrderGetTicket(i);
            if(tk == 0 || !OrderSelect(tk)) continue;
            if(OrderGetString(ORDER_SYMBOL) != m_symbol) continue;
            if(OrderGetInteger(ORDER_MAGIC) != m_magic) continue;
            pendCount++;
         }

         if(pendCount > 0)
         {
            m_hudPhase = isRecEntry
                         ? StringFormat("PENDING REC (%d ORD)", pendCount)
                         : StringFormat("PENDING RSI (%d ORD)", pendCount);
            return;
         }

         // Setelah Cut Loss: LANGSUNG reopen tanpa tunggu cooldown! Setelah Profit: ikuti cooldownSec.
         if(!isInstantReopen && now < m_lastProfitClose + MathMax(0, p.cooldownSec))
         {
            m_hudPhase = "COOLDOWN SETELAH PROFIT";
            return;
         }

         double openLot = ZSX_NormalizeLots(m_symbol, MathMin(MathMax(0.01, p.baseLot), maxLotCap));
         if(isRecEntry)
         {
            double targetTotal = (m_pendingReopenLot > 0.0001) ? m_pendingReopenLot : m_recoveryLot;
            if(targetTotal > 0.0001)
               openLot = CalcRecoveryLayerLot(targetTotal, maxLay, p.baseLot, maxLotCap);
         }

         bool sigBuy  = (rsiVal <= p.rsiBuyLevel);
         bool sigSell = (rsiVal >= p.rsiSellLevel);

         if(!sigBuy && !sigSell)
         {
            m_hudPhase = isRecEntry
                         ? StringFormat("SIAP REC %.2f/L (TUNGGU RSI<=%.0f/>=%.0f)", openLot, p.rsiBuyLevel, p.rsiSellLevel)
                         : StringFormat("TUNGGU RSI (<=%.0f BUY | >=%.0f SELL)", p.rsiBuyLevel, p.rsiSellLevel);
            return;
         }

         double minDist = ZSX_MinStopDistance(m_symbol);
         double offPips = (p.pendingOffsetPips > 0.0) ? p.pendingOffsetPips : 5.0;
         double offset  = MathMax(minDist + ZSX_PipsToPrice(m_symbol, 1.0), ZSX_PipsToPrice(m_symbol, offPips));

         if(sigBuy)
         {
            double blPx = ZSX_NormalizePrice(m_symbol, MathMin(bid - offset, ask - minDist));
            double bsPx = ZSX_NormalizePrice(m_symbol, MathMax(ask + offset, ask + minDist));
            string cBl  = isRecEntry ? "ZSX-GIL-REC-BL" : "ZSX-GIL-BL";
            string cBs  = isRecEntry ? "ZSX-GIL-REC-BS" : "ZSX-GIL-BS";
            bool okBl   = trade.BuyLimit(openLot, blPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cBl);
            bool okBs   = trade.BuyStop(openLot, bsPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cBs);
            if(okBl || okBs)
            {
               m_lastEntryTime   = now;
               m_tpSlActive      = false;
               m_inRecoveryCycle = isRecEntry;
               if(isInstantReopen) { m_pendingReopenLot = 0.0; PersistState(); }
               m_hudPhase = "BUY LIMIT+STOP AKTIF";
               PrintFormat("[ZS-X Gilingan Rec] %s RSI(%d)=%.1f <= %.1f -> Pasang BUY LIMIT @ %.3f & BUY STOP @ %.3f (%.2f lot)",
                           isRecEntry ? "REC" : "ENTRY", p.rsiPeriod, rsiVal, p.rsiBuyLevel, blPx, bsPx, openLot);
            }
         }
         else if(sigSell)
         {
            double slPx = ZSX_NormalizePrice(m_symbol, MathMax(ask + offset, bid + minDist));
            double ssPx = ZSX_NormalizePrice(m_symbol, MathMin(bid - offset, bid - minDist));
            string cSl  = isRecEntry ? "ZSX-GIL-REC-SL" : "ZSX-GIL-SL";
            string cSs  = isRecEntry ? "ZSX-GIL-REC-SS" : "ZSX-GIL-SS";
            bool okSl   = trade.SellLimit(openLot, slPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cSl);
            bool okSs   = trade.SellStop(openLot, ssPx, m_symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cSs);
            if(okSl || okSs)
            {
               m_lastEntryTime   = now;
               m_tpSlActive      = false;
               m_inRecoveryCycle = isRecEntry;
               if(isInstantReopen) { m_pendingReopenLot = 0.0; PersistState(); }
               m_hudPhase = "SELL LIMIT+STOP AKTIF";
               PrintFormat("[ZS-X Gilingan Rec] %s RSI(%d)=%.1f >= %.1f -> Pasang SELL LIMIT @ %.3f & SELL STOP @ %.3f (%.2f lot)",
                           isRecEntry ? "REC" : "ENTRY", p.rsiPeriod, rsiVal, p.rsiSellLevel, slPx, ssPx, openLot);
            }
         }
      }
   }
};

#endif
