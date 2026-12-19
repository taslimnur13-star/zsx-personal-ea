//+------------------------------------------------------------------+
//|                                     ZSX_ModGilinganRecovery.mqh  |
//|  Modul 04: ZS-X GILINGAN RECOVERY (RSI 3 [49/51] + Cut Reopen)   |
//|  - Entry RSI Periode 3: RSI >= 51 BUY, RSI <= 49 SELL            |
//|  - Tanpa TP/SL awal: wajib menggiling / recovery lunas dulu      |
//|  - Jarak antar layer 0.55 USD (55 poin Gold / 550 pts 3-digit)   |
//|  - Setelah Cut Loss langsung buka posisi BARU searah RSI 49/51   |
//|    memakai LOT SAMA saat Cut Loss + catat hutang recovery        |
//|  - Setelah recovery lunas + trigger pips -> baru muncul TP & SL+ |
//+------------------------------------------------------------------+
#ifndef __ZSX_MODGILINGANRECOVERY_MQH__
#define __ZSX_MODGILINGANRECOVERY_MQH__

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
   int             m_emaH;
   ENUM_TIMEFRAMES m_cTF;
   int             m_cRsiPer;
   int             m_cEmaPer;

   string          m_gvDebtKey;
   string          m_gvLotKey;
   string          m_gvRecLotKey;
   string          m_gvConsecCutKey;
   string          m_gvDebtCutKey;

   double          m_recoveryDebt;      // Akumulasi rugi Cut Loss yang wajib ditutup dulu
   double          m_recoveryLot;       // Lot recovery aktif (jumlah layer Cut Loss), bertahan sampai hutang lunas!
   double          m_pendingReopenLot;  // Penanda reopen recovery tepat setelah Cut Loss
   bool            m_tpSlActive;        // True saat fase recovery 100% lunas & TP/SL+ penuh sudah muncul
   bool            m_partialLockActive; // True saat Pengaman #5 / #8A Kunci Cicil Recovery SL+ sedang aktif
   bool            m_partialPctLocked;  // True jika trigger % hutang (Pengaman #5) sudah tersentuh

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
   datetime        m_lastCutClose;
   datetime        m_whipsawPauseUntil;
   int             m_consecCutLoss;
   int             m_debtCutCycles;     // Total Cut Loss dalam 1 siklus hutang (untuk Pengaman #8B Stop Balas Dendam)

   // Pelacak kecepatan candle 10 detik terakhir + Momentum Velocity Rider
   datetime        m_velTimes[16];
   double          m_velPrices[16];
   int             m_velCount;
   bool            m_momentumRiding;
   ENUM_POSITION_TYPE m_rideSide;
   double          m_rideBestPx;

   // Info live untuk HUD MT5
   double          m_hudRsi;
   string          m_hudPhase;

   void RecordVelocity(const datetime now, const double midPx)
   {
      if(midPx <= 0.0 || now <= 0)
         return;
      if(m_velCount > 0 && m_velTimes[m_velCount - 1] == now)
      {
         m_velPrices[m_velCount - 1] = midPx;
         return;
      }
      if(m_velCount < 16)
      {
         m_velTimes[m_velCount]  = now;
         m_velPrices[m_velCount] = midPx;
         m_velCount++;
      }
      else
      {
         for(int i = 1; i < 16; i++)
         {
            m_velTimes[i - 1]  = m_velTimes[i];
            m_velPrices[i - 1] = m_velPrices[i];
         }
         m_velTimes[15]  = now;
         m_velPrices[15] = midPx;
      }
   }

   // Pergerakan harga bertanda (+/-) dalam 10 detik terakhir (+ = naik cepat, - = turun cepat)
   double CalcVelocityPrice10s(const datetime now, const double curMid) const
   {
      if(m_velCount < 2 || curMid <= 0.0)
         return 0.0;

      datetime cutoff = now - 10;
      int      refIdx = 0;
      for(int i = 0; i < m_velCount; i++)
      {
         if(m_velTimes[i] >= cutoff)
         {
            refIdx = i;
            break;
         }
      }
      if(refIdx == m_velCount - 1 && refIdx > 0 && (now - m_velTimes[refIdx - 1]) <= 15)
         refIdx--;

      double refPx = m_velPrices[refIdx];
      if(refPx <= 0.0)
         return 0.0;
      return (curMid - refPx);
   }

   void ReleaseHandle()
   {
      if(m_rsiH != INVALID_HANDLE) { IndicatorRelease(m_rsiH); m_rsiH = INVALID_HANDLE; }
      if(m_emaH != INVALID_HANDLE) { IndicatorRelease(m_emaH); m_emaH = INVALID_HANDLE; }
   }

   bool EnsureHandle(const ZSXGilingRecParams &p)
   {
      ENUM_TIMEFRAMES tf     = MinutesToTimeframe(p.timeframeMinutes);
      int             rsiPer = MathMax(2, p.rsiPeriod);
      int             emaPer = MathMax(2, p.recoveryEmaPeriod);

      if(m_rsiH == INVALID_HANDLE || m_emaH == INVALID_HANDLE ||
         tf != m_cTF || rsiPer != m_cRsiPer || emaPer != m_cEmaPer)
      {
         ReleaseHandle();
         m_rsiH    = iRSI(m_symbol, tf, rsiPer, PRICE_CLOSE);
         m_emaH    = iMA(m_symbol,  tf, emaPer, 0, MODE_EMA, PRICE_CLOSE);
         m_cTF     = tf;
         m_cRsiPer = rsiPer;
         m_cEmaPer = emaPer;
      }
      if(m_rsiH == INVALID_HANDLE)
         return false;
      if(p.useRecoveryEmaFilter && m_emaH == INVALID_HANDLE)
         return false;
      return true;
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
      if(m_gvConsecCutKey != "")
      {
         if(m_consecCutLoss > 0) GlobalVariableSet(m_gvConsecCutKey, (double)m_consecCutLoss);
         else                    GlobalVariableDel(m_gvConsecCutKey);
      }
      if(m_gvDebtCutKey != "")
      {
         if(m_debtCutCycles > 0) GlobalVariableSet(m_gvDebtCutKey, (double)m_debtCutCycles);
         else                    GlobalVariableDel(m_gvDebtCutKey);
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
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_momentumRiding    = false;
      m_rideBestPx        = 0.0;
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
         }
         else
         {
            if(candSL > 0.0 && candSL >= ask + minDist && (currSL == 0.0 || candSL < currSL - 2.0 * pt))
               newSL = candSL;
         }

         if(targetTP > 0.0 && MathAbs(targetTP - currTP) > 2.0 * pt)
            newTP = targetTP;
         else if(targetTP == 0.0 && currTP != 0.0)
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

   // Kawal Fase Recovery -> Pengaman #5 (Kunci Cicil SL+ 50% hutang) -> Full Recovery TP & SL+ (Trailing)
   // + Opsional Booster #4: Momentum Velocity Rider (tahan TP saat candle ngebut -> Snap-TP saat balik arah!)
   bool ManageRecoveryTpAndSlPlus(CTrade &trade,
                                  const ZSXGilingRecParams &p,
                                  const ENUM_POSITION_TYPE side,
                                  const ZSXGilingRecSide &s)
   {
      if(s.count == 0 || s.totalLots <= 0.0)
      {
         m_tpSlActive        = false;
         m_partialLockActive = false;
         m_partialPctLocked  = false;
         m_momentumRiding    = false;
         m_rideBestPx        = 0.0;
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

      // Pastikan TP minimal lebih jauh dari trigger / lock
      if(tpDist > 0.0 && tpDist <= lockDist + minDist)
         tpDist = lockDist + minDist + ZSX_PipsToPrice(m_symbol, 2.0);

      double gainAboveRec = (side == POSITION_TYPE_BUY) ? (bid - recBepPx) : (recBepPx - ask);

      // Opsional Basket TP Uang: jika diisi > 0 & net profit sudah menutup hutang + target uang -> panen serentak!
      bool hitMoneyBasket = (p.basketTpMoney > 0.0 && s.totalPL >= debtNeed + p.basketTpMoney);

      // Belum melewati fase recovery 100% + trigger (dan belum hit Basket TP Uang):
      // Cek PENGAMAN #5 (Cicil % Hutang) & PENGAMAN #8A (Cicil Pips Pasti Anti-MFE-Hangus!)
      if(!hitMoneyBasket && !m_tpSlActive && gainAboveRec < trigDist)
      {
         if(!p.usePartialRecLock && !p.usePipsPartialLock)
         {
            m_partialLockActive = false;
            m_partialPctLocked  = false;
         }
         else if(!p.usePartialRecLock)
            m_partialPctLocked  = false;

         if(debtNeed > 0.01 && (p.usePartialRecLock || p.usePipsPartialLock))
         {
            // BEP murni posisi aktif (tanpa hutang) untuk Pengaman #8A Pips Pasti
            double posBepPx     = (side == POSITION_TYPE_BUY)
                                  ? (bid - s.totalPL / vpp)
                                  : (ask + s.totalPL / vpp);
            double gainAbovePos = (side == POSITION_TYPE_BUY) ? (bid - posBepPx) : (posBepPx - ask);
            double pipSzCur     = ZSX_PipSize(m_symbol);

            double trigPct      = MathMax(10.0, MathMin(95.0, p.partialRecTriggerPct));
            double lockPct      = MathMax(5.0,  MathMin(trigPct - 5.0, p.partialRecLockPct));
            double trigMoney    = debtNeed * (trigPct / 100.0);
            double lockMoney    = debtNeed * (lockPct / 100.0);
            double pipsTrigDist = (p.pipsPartialTrigger > 0.0) ? ZSX_PipsToPrice(m_symbol, p.pipsPartialTrigger) : 0.0;

            bool hitPctTrig  = (p.usePartialRecLock && s.totalPL >= trigMoney);
            bool hitPipsTrig = (p.usePipsPartialLock && pipsTrigDist > 0.0 && gainAbovePos >= pipsTrigDist);

            if(hitPctTrig && !m_partialPctLocked)
            {
               m_partialPctLocked = true;
               if(!m_partialLockActive)
               {
                  m_partialLockActive = true;
                  PrintFormat("[ZS-X Gilingan Rec] KUNCI CICIL RECOVERY (%%)! Profit +%.2f >= %.0f%% Hutang (%.2f) -> Pasang SL+ Kunci %.0f%% & Trail!",
                              s.totalPL, trigPct, debtNeed, lockPct);
               }
            }
            if(hitPipsTrig && !m_partialLockActive)
            {
               m_partialLockActive = true;
               PrintFormat("[ZS-X Gilingan Rec] KUNCI CICIL PIPS PASTI (Pengaman #8A)! Profit +%.1fp (+%.2f) >= +%.1fp -> Kunci SL+ & Trail (Anti MFE Hangus!)",
                           (pipSzCur > 0.0 ? gainAbovePos / pipSzCur : 0.0), s.totalPL, p.pipsPartialTrigger);
            }

            if(m_partialLockActive)
            {
               double candSL = 0.0;
               if(side == POSITION_TYPE_BUY)
               {
                  double floorSL = posBepPx + lockDist;
                  if(m_partialPctLocked && p.usePartialRecLock)
                  {
                     double pctSL = bid - (s.totalPL - lockMoney) / vpp;
                     if(pctSL > floorSL) floorSL = pctSL;
                  }
                  candSL = floorSL;
                  if(trailDist > 0.0)
                  {
                     double trSL = bid - trailDist;
                     if(trSL > candSL) candSL = trSL;
                  }
                  if(candSL > bid - minDist) candSL = bid - minDist;
                  candSL = ZSX_NormalizePrice(m_symbol, candSL);
               }
               else
               {
                  double floorSL = posBepPx - lockDist;
                  if(m_partialPctLocked && p.usePartialRecLock)
                  {
                     double pctSL = ask + (s.totalPL - lockMoney) / vpp;
                     if(pctSL < floorSL) floorSL = pctSL;
                  }
                  candSL = floorSL;
                  if(trailDist > 0.0)
                  {
                     double trSL = ask + trailDist;
                     if(trSL < candSL) candSL = trSL;
                  }
                  if(candSL < ask + minDist) candSL = ask + minDist;
                  candSL = ZSX_NormalizePrice(m_symbol, candSL);
               }

               // Pasang SL+ cicil tanpa TP (targetTP = 0) agar harga bebas lanjut sampai 100% lunas!
               ApplySideStops(trade, side, bid, ask, pt, minDist, candSL, 0.0);

               if(m_partialPctLocked)
               {
                  double curPct = (debtNeed > 0.0) ? (s.totalPL / debtNeed * 100.0) : 0.0;
                  m_hudPhase = StringFormat("KUNCI CICIL %.0f%% (SL+ >=%.0f%%)", curPct, lockPct);
               }
               else
               {
                  double curPips = (pipSzCur > 0.0) ? (gainAbovePos / pipSzCur) : 0.0;
                  m_hudPhase = StringFormat("CICIL PIPS +%.1fp (SL+ TRAIL)", curPips);
               }
               return false;
            }
         }

         if(debtNeed > 0.01)
            m_hudPhase = StringFormat("RECOVERY HUTANG (%.1f/%.1f)", s.totalPL, debtNeed);
         else if(s.count >= 2)
            m_hudPhase = StringFormat("GILING %d LAYER -> TUNGGU REC", s.count);
         else
            m_hudPhase = "TUNGGU RECOVERY -> TP/SL+";
         return false;
      }

      // Sudah lulus 100% recovery + trigger -> transisi mulus ke mode TP & SL+ Penuh!
      m_partialLockActive = false;
      m_partialPctLocked  = false;

      // BOOSTER #4: MOMENTUM VELOCITY RIDER + REVERSAL SNAP-TP (CEK SEBELUM FIXED TP / BASKET TP!)
      datetime now       = TimeCurrent();
      double   pipSz     = ZSX_PipSize(m_symbol);
      double   signedVel = CalcVelocityPrice10s(now, (bid + ask) * 0.5);
      double   favorVel  = (side == POSITION_TYPE_BUY) ? signedVel : (-signedVel);
      double   velThresh = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.velocityPips10s));
      double   snapDist  = ZSX_PipsToPrice(m_symbol, MathMax(0.5, p.reversalSnapPips));

      if(!p.useMomentumRide && m_momentumRiding)
      {
         m_momentumRiding = false;
         m_rideBestPx     = 0.0;
      }
      else if(p.useMomentumRide && s.totalPL > debtNeed && (gainAboveRec >= trigDist || hitMoneyBasket))
      {
         if((!m_momentumRiding || m_rideSide != side) && favorVel >= velThresh)
         {
            m_momentumRiding = true;
            m_rideSide       = side;
            m_rideBestPx     = (side == POSITION_TYPE_BUY) ? bid : ask;
            PrintFormat("[ZS-X Gilingan Rec] MOMENTUM NGEBUT (+%.1fp/10s >= %.1fp) -> TAHAN TP & RIDE PROFIT! (Peak %.3f | Net +%.2f)",
                        (pipSz > 0.0 ? favorVel / pipSz : 0.0), p.velocityPips10s, m_rideBestPx, s.totalPL);
         }
      }

      if(m_momentumRiding && m_rideSide == side)
      {
         if(side == POSITION_TYPE_BUY)
         {
            if(bid > m_rideBestPx) m_rideBestPx = bid;
         }
         else
         {
            if(m_rideBestPx <= 0.0 || ask < m_rideBestPx) m_rideBestPx = ask;
         }

         double pullback = (side == POSITION_TYPE_BUY) ? (m_rideBestPx - bid) : (ask - m_rideBestPx);
         if(pullback >= snapDist)
         {
            if(s.totalPL > debtNeed)
            {
               double peakSnap     = m_rideBestPx;
               m_tpSlActive        = false;
               m_partialLockActive = false;
               m_partialPctLocked  = false;
               m_momentumRiding    = false;
               m_rideBestPx        = 0.0;
               m_eaTpPending       = true;
               m_eaTpExpected      = s.count;
               m_eaTpSeen          = 0;
               m_eaTpNetPL         = 0.0;
               m_eaTpDeadline      = now + 2;
               int cls = CloseSideGuaranteed(trade, side);
               if(cls <= 0) m_eaTpPending = false;
               else if(m_eaTpPending)
               {
                  m_eaTpExpected = cls;
                  if(m_eaTpSeen >= m_eaTpExpected) FlushEaTp(p);
               }
               PrintFormat("[ZS-X Gilingan Rec] REVERSAL SNAP-TP! Balik %.1fp dari Peak %.3f -> Tutup %d layer | Net +%.2f (Hutang %.2f)",
                           (pipSz > 0.0 ? pullback / pipSz : 0.0), peakSnap, cls, s.totalPL, debtNeed);
               m_lastProfitClose = now;
               m_hudPhase        = "REVERSAL SNAP-TP!";
               return true;
            }
            else
            {
               m_momentumRiding = false;
               m_rideBestPx     = 0.0;
            }
         }
      }

      // Jika BUKAN sedang ride momentum ngebut & sudah menyentuh target TP bersih / Basket TP Uang -> panen instan!
      if(!m_momentumRiding && (hitMoneyBasket || (tpDist > 0.0 && gainAboveRec >= tpDist && s.totalPL > debtNeed)))
      {
         m_tpSlActive        = false;
         m_partialLockActive = false;
         m_partialPctLocked  = false;
         m_momentumRiding    = false;
         m_rideBestPx        = 0.0;
         m_eaTpPending       = true;
         m_eaTpExpected      = s.count;
         m_eaTpSeen          = 0;
         m_eaTpNetPL         = 0.0;
         m_eaTpDeadline      = now + 2;
         int cls = CloseSideGuaranteed(trade, side);
         if(cls <= 0) m_eaTpPending = false;
         else if(m_eaTpPending)
         {
            m_eaTpExpected = cls;
            if(m_eaTpSeen >= m_eaTpExpected) FlushEaTp(p);
         }
         PrintFormat("[ZS-X Gilingan Rec] %s TERCAPAI! Tutup %d layer | Net +%.2f (Hutang %.2f)",
                     hitMoneyBasket ? "BASKET TP UANG" : "TARGET TP RECOVERY",
                     cls, s.totalPL, debtNeed);
         m_lastProfitClose = now;
         m_hudPhase        = hitMoneyBasket ? "BASKET TP UANG!" : "TP PROFIT TERCAPAI!";
         return true;
      }

      // FASE RECOVERY LULUS -> MUNCULKAN TP & SL PLUS (TRAILING)!
      // Jika sedang Momentum Ride -> tahan TP broker (targetTP = 0) tapi tetap kunci & geser SL+ sebagai pengaman!
      m_tpSlActive = true;
      if(m_momentumRiding && m_rideSide == side)
         m_hudPhase = StringFormat("RIDE MOMENTUM! Peak %.2f (+%.1fp/10s)",
                                   m_rideBestPx, (pipSz > 0.0 ? favorVel / pipSz : 0.0));
      else
         m_hudPhase = "TP & SL+ AKTIF (LOCK PROFIT)";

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

         if(!m_momentumRiding && tpDist > 0.0)
         {
            targetTP = recBepPx + tpDist;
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

         if(!m_momentumRiding && tpDist > 0.0)
         {
            targetTP = recBepPx - tpDist;
            if(targetTP > ask - minDist) targetTP = ask - minDist;
            targetTP = ZSX_NormalizePrice(m_symbol, targetTP);
         }
      }

      ApplySideStops(trade, side, bid, ask, pt, minDist, candSL, targetTP);
      return false;
   }

   void RecordCutLossAndCheckPause(const ZSXGilingRecParams &p)
   {
      datetime now = TimeCurrent();
      m_lastCutClose = now;
      m_consecCutLoss++;
      m_debtCutCycles++;

      if(p.useAntiPingPong)
      {
         int maxConsec = MathMax(1, p.maxConsecCutLoss);
         if(m_consecCutLoss >= maxConsec && p.whipsawPauseMin > 0)
         {
            int pauseSec        = MathMax(60, p.whipsawPauseMin * 60);
            m_whipsawPauseUntil = now + pauseSec;
            PrintFormat("[ZS-X Gilingan Rec] REM ANTI-PING-PONG! %dx Cut Loss beruntun -> PAUSE %d menit sampai badai reda!",
                        m_consecCutLoss, p.whipsawPauseMin);
         }
         else if(p.cutLossCooldownSec > 0)
         {
            PrintFormat("[ZS-X Gilingan Rec] JEDA CUT LOSS #%d -> Tunggu %d detik sebelum reopen recovery.",
                        m_consecCutLoss, p.cutLossCooldownSec);
         }
      }

      // PENGAMAN #8B: STOP BALAS DENDAM (Anti 68x Loss Beruntun / Jebakan Hutang Tak Berujung)
      if(p.useDebtResetGuard)
      {
         int maxCycles = MathMax(1, p.maxRecoveryCutCycles);
         if(m_debtCutCycles >= maxCycles)
         {
            PrintFormat("[ZS-X Gilingan Rec] STOP BALAS DENDAM (Pengaman #8B)! Sudah %dx Cut Loss dlm 1 siklus (Hutang %.2f) -> RESET HUTANG & kembali ke Base Lot %.2f!",
                        m_debtCutCycles, m_recoveryDebt, p.baseLot);
            m_recoveryDebt     = 0.0;
            m_recoveryLot      = 0.0;
            m_pendingReopenLot = 0.0;
            m_debtCutCycles    = 0;
         }
      }
   }

   void FlushEaCutLoss(const ZSXGilingRecParams &p)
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

      RecordCutLossAndCheckPause(p);

      PrintFormat("[ZS-X Gilingan Rec] CUT LOSS EA selesai (%d/%d deal | Net %.2f) | Hutang: %.2f | Lot Recovery: %.2f | Cut#%d/Cyc#%d",
                  m_eaCutSeen, m_eaCutExpected, m_eaCutNetPL, m_recoveryDebt, m_recoveryLot, m_consecCutLoss, m_debtCutCycles);

      m_eaCutPending      = false;
      m_eaCutExpected     = 0;
      m_eaCutSeen         = 0;
      m_eaCutPresetLot    = 0.0;
      m_eaCutNetPL        = 0.0;
      m_eaCutDeadline     = 0;
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_momentumRiding    = false;
      m_rideBestPx        = 0.0;
      PersistState();
   }

   void ScaleDownRecoveryLotIfNeeded(const ZSXGilingRecParams &p, const double prevDebt, const double closedPL)
   {
      if(!p.useRecoveryLayerCap || prevDebt <= 0.01 || closedPL <= 0.0 || m_recoveryDebt <= 0.01)
         return;
      if(m_recoveryLot <= p.baseLot + 1e-6)
         return;

      double remainRatio = m_recoveryDebt / prevDebt;
      double maxL        = MathMax(p.baseLot, p.maxLot);
      double scaledLot   = MathMax(p.baseLot, m_recoveryLot * remainRatio);
      double oldLot      = m_recoveryLot;
      m_recoveryLot      = ZSX_NormalizeLots(m_symbol, MathMin(scaledLot, maxL));
      PrintFormat("[ZS-X Gilingan Rec] CICIL HUTANG (+%.2f)! Sisa Hutang: %.2f | Auto-Kecilkan RecLot: %.2f -> %.2f",
                  closedPL, m_recoveryDebt, oldLot, m_recoveryLot);
   }

   void FlushEaTp(const ZSXGilingRecParams &p)
   {
      if(!m_eaTpPending)
         return;

      double prevDebt     = m_recoveryDebt;
      double closedPL     = m_eaTpNetPL;
      m_recoveryDebt      = MathMax(0.0, m_recoveryDebt - closedPL);
      m_lastProfitClose   = TimeCurrent();
      m_consecCutLoss     = 0;
      m_whipsawPauseUntil = 0;

      if(m_recoveryDebt <= 0.01)
      {
         m_recoveryDebt     = 0.0;
         m_recoveryLot      = 0.0;
         m_pendingReopenLot = 0.0;
         m_debtCutCycles    = 0;
         PrintFormat("[ZS-X Gilingan Rec] RECOVERY LUNAS + TP (+%.2f)! Lot kembali normal ke Base Lot.", closedPL);
      }
      else
      {
         ScaleDownRecoveryLotIfNeeded(p, prevDebt, closedPL);
         PrintFormat("[ZS-X Gilingan Rec] TP parsial (+%.2f) | Sisa Hutang: %.2f | RecLot: %.2f",
                     closedPL, m_recoveryDebt, m_recoveryLot);
      }

      m_eaTpPending       = false;
      m_eaTpExpected      = 0;
      m_eaTpSeen          = 0;
      m_eaTpNetPL         = 0.0;
      m_eaTpDeadline      = 0;
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_momentumRiding    = false;
      m_rideBestPx        = 0.0;
      PersistState();
   }

   void FlushExternalBatch(const ZSXGilingRecParams &p)
   {
      if(!m_extActive)
         return;

      double closedLots  = m_extClosedLots;
      double lastLot     = m_extLastLot;
      double batchPL     = m_extNetPL;
      bool   allowReopen = m_extAllowReopen;

      m_extActive         = false;
      m_extAllowReopen    = true;
      m_extClosedLots     = 0.0;
      m_extLastLot        = 0.0;
      m_extNetPL          = 0.0;
      m_extFlushAt        = 0;
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_momentumRiding    = false;
      m_rideBestPx        = 0.0;

      if(batchPL < 0.0)
      {
         m_recoveryDebt += MathAbs(batchPL);
         if(allowReopen && closedLots > 0.0)
         {
            double rawLot = p.reopenSameTotalLot ? closedLots : lastLot;
            double maxL   = MathMax(p.baseLot, p.maxLot);
            m_recoveryLot      = ZSX_NormalizeLots(m_symbol, MathMin(rawLot, maxL));
            m_pendingReopenLot = m_recoveryLot;
            RecordCutLossAndCheckPause(p);
            PrintFormat("[ZS-X Gilingan Rec] CLOSE RUGI selesai (Total Lot %.2f | Net %.2f) | Hutang: %.2f | Lot Recovery: %.2f | Cut#%d/Cyc#%d",
                        closedLots, batchPL, m_recoveryDebt, m_recoveryLot, m_consecCutLoss, m_debtCutCycles);
         }
      }
      else
      {
         double prevDebt     = m_recoveryDebt;
         m_recoveryDebt      = MathMax(0.0, m_recoveryDebt - batchPL);
         m_lastProfitClose   = TimeCurrent();
         m_consecCutLoss     = 0;
         m_whipsawPauseUntil = 0;
         if(m_recoveryDebt <= 0.01)
         {
            m_recoveryDebt     = 0.0;
            m_recoveryLot      = 0.0;
            m_pendingReopenLot = 0.0;
            m_debtCutCycles    = 0;
            PrintFormat("[ZS-X Gilingan Rec] RECOVERY LUNAS + PROFIT (+%.2f)! Kembali ke Base Lot normal.", batchPL);
         }
         else
         {
            ScaleDownRecoveryLotIfNeeded(p, prevDebt, batchPL);
            PrintFormat("[ZS-X Gilingan Rec] Profit parsial (+%.2f) | Sisa Hutang: %.2f | RecLot: %.2f",
                        batchPL, m_recoveryDebt, m_recoveryLot);
         }
      }
      PersistState();
   }

public:
   CModGilinganRecovery()
      : m_symbol(""), m_magic(0), m_rsiH(INVALID_HANDLE), m_emaH(INVALID_HANDLE),
        m_cTF(PERIOD_M1), m_cRsiPer(0), m_cEmaPer(0),
        m_gvDebtKey(""), m_gvLotKey(""), m_gvRecLotKey(""), m_gvConsecCutKey(""), m_gvDebtCutKey(""),
        m_recoveryDebt(0.0), m_recoveryLot(0.0), m_pendingReopenLot(0.0), m_tpSlActive(false), m_partialLockActive(false), m_partialPctLocked(false),
        m_eaCutPending(false), m_eaCutExpected(0), m_eaCutSeen(0), m_eaCutPresetLot(0.0), m_eaCutNetPL(0.0), m_eaCutDeadline(0),
        m_eaTpPending(false), m_eaTpExpected(0), m_eaTpSeen(0), m_eaTpNetPL(0.0), m_eaTpDeadline(0),
        m_extActive(false), m_extAllowReopen(true), m_extClosedLots(0.0), m_extLastLot(0.0), m_extNetPL(0.0), m_extFlushAt(0),
        m_lastEntryTime(0), m_lastProfitClose(0), m_lastCutClose(0), m_whipsawPauseUntil(0), m_consecCutLoss(0), m_debtCutCycles(0),
        m_velCount(0), m_momentumRiding(false), m_rideSide(POSITION_TYPE_BUY), m_rideBestPx(0.0),
        m_hudRsi(50.0), m_hudPhase("STANDBY RSI(3)")
   {
      ArrayInitialize(m_velTimes, 0);
      ArrayInitialize(m_velPrices, 0.0);
   }

   void Init(const string sym, const long magic)
   {
      m_symbol            = sym;
      m_magic             = magic;
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_velCount          = 0;
      ArrayInitialize(m_velTimes, 0);
      ArrayInitialize(m_velPrices, 0.0);
      m_momentumRiding    = false;
      m_rideSide          = POSITION_TYPE_BUY;
      m_rideBestPx        = 0.0;
      m_eaCutPending      = false; m_eaCutExpected = 0; m_eaCutSeen = 0; m_eaCutPresetLot = 0.0; m_eaCutNetPL = 0.0; m_eaCutDeadline = 0;
      m_eaTpPending       = false; m_eaTpExpected  = 0; m_eaTpSeen  = 0; m_eaTpNetPL  = 0.0; m_eaTpDeadline  = 0;
      m_extActive         = false; m_extAllowReopen = true; m_extClosedLots = 0.0; m_extLastLot = 0.0; m_extNetPL = 0.0; m_extFlushAt = 0;
      m_lastEntryTime     = 0;
      m_lastProfitClose   = 0;
      m_lastCutClose      = 0;
      m_whipsawPauseUntil = 0;
      m_consecCutLoss     = 0;
      m_debtCutCycles     = 0;

      string pref      = StringFormat("ZSX_GR_%I64d_%s_%I64d",
                                      AccountInfoInteger(ACCOUNT_LOGIN), sym, magic);
      m_gvDebtKey      = pref + "_DEBT";
      m_gvLotKey       = pref + "_LOT";
      m_gvRecLotKey    = pref + "_RLOT";
      m_gvConsecCutKey = pref + "_CCUT";
      m_gvDebtCutKey   = pref + "_DCYC";

      m_recoveryDebt     = 0.0;
      m_pendingReopenLot = 0.0;
      m_recoveryLot      = 0.0;
      if(!MQLInfoInteger(MQL_TESTER))
      {
         if(GlobalVariableCheck(m_gvDebtKey))      m_recoveryDebt     = MathMax(0.0, GlobalVariableGet(m_gvDebtKey));
         if(GlobalVariableCheck(m_gvLotKey))       m_pendingReopenLot = MathMax(0.0, GlobalVariableGet(m_gvLotKey));
         if(GlobalVariableCheck(m_gvRecLotKey))    m_recoveryLot      = MathMax(0.0, GlobalVariableGet(m_gvRecLotKey));
         if(GlobalVariableCheck(m_gvConsecCutKey)) m_consecCutLoss    = (int)MathMax(0.0, GlobalVariableGet(m_gvConsecCutKey));
         if(GlobalVariableCheck(m_gvDebtCutKey))   m_debtCutCycles    = (int)MathMax(0.0, GlobalVariableGet(m_gvDebtCutKey));
      }
   }

   void Deinit()
   {
      ReleaseHandle();
   }

   // Dipanggil saat Emergency CLOSE_ALL / Equity Guard / Daily Target / Daily Loss agar tidak auto-reopen
   void ResetRecoveryState()
   {
      m_recoveryDebt      = 0.0;
      m_recoveryLot       = 0.0;
      m_pendingReopenLot  = 0.0;
      m_tpSlActive        = false;
      m_partialLockActive = false;
      m_partialPctLocked  = false;
      m_momentumRiding    = false;
      m_rideBestPx        = 0.0;
      m_lastCutClose      = 0;
      m_whipsawPauseUntil = 0;
      m_consecCutLoss     = 0;
      m_debtCutCycles     = 0;
      m_eaCutPending      = false; m_eaCutExpected = 0; m_eaCutSeen = 0; m_eaCutPresetLot = 0.0; m_eaCutNetPL = 0.0; m_eaCutDeadline = 0;
      m_eaTpPending       = false; m_eaTpExpected  = 0; m_eaTpSeen  = 0; m_eaTpNetPL  = 0.0; m_eaTpDeadline  = 0;
      m_extActive         = false; m_extAllowReopen = true; m_extClosedLots = 0.0; m_extLastLot = 0.0; m_extNetPL = 0.0; m_extFlushAt = 0;
      PersistState();
   }

   // Dipanggil dari OnTradeTransaction: pisahkan Cut Loss EA, TP EA, dan Close Eksternal (anti salah timpa lot 5 layer!)
   void OnDealClosed(const double netProfit,
                     const double dealVol,
                     const int remainingOpen,
                     const ZSXGilingRecParams &p,
                     const bool allowAutoReopen)
   {
      // 1. Deal bagian dari Cut Loss yang dipicu EA -> JANGAN pernah timpa m_eaCutPresetLot (jumlah 5 layer)!
      if(m_eaCutPending)
      {
         m_eaCutNetPL += netProfit;
         m_eaCutSeen++;
         if(m_eaCutSeen >= m_eaCutExpected)
            FlushEaCutLoss(p);
         return;
      }

      // 2. Deal bagian dari Panen TP instan yang dipicu EA
      if(m_eaTpPending)
      {
         m_eaTpNetPL += netProfit;
         m_eaTpSeen++;
         if(m_eaTpSeen >= m_eaTpExpected)
            FlushEaTp(p);
         return;
      }

      // 3. Deal dari luar EA (TP/SL+ broker atau close manual) -> kumpulkan dalam burst 1 detik agar 5 layer terjumlah utuh!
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
      return StringFormat("RSI(%d): %.1f | %s | Hutang: %.2f | RecLot: %.2f | Cut#%d/Cyc#%d",
                          rsiShow, m_hudRsi, m_hudPhase, m_recoveryDebt, showLot, m_consecCutLoss, m_debtCutCycles);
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
         FlushEaCutLoss(p);
      if(m_eaTpPending && now >= m_eaTpDeadline)
         FlushEaTp(p);
      if(m_extActive && buyS.count == 0 && sellS.count == 0 && now >= m_extFlushAt)
         FlushExternalBatch(p);

      double bid = SymbolInfoDouble(m_symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(m_symbol, SYMBOL_ASK);
      if(bid <= 0.0 || ask <= 0.0)
         return;

      RecordVelocity(now, (bid + ask) * 0.5);
      if(buyS.count == 0 && sellS.count == 0)
      {
         m_tpSlActive        = false;
         m_partialLockActive = false;
         m_partialPctLocked  = false;
         m_momentumRiding    = false;
         m_rideBestPx        = 0.0;
      }

      // 1. Selalu kawal Pengaman #5 (Cicil SL+ 50%) & TP/SL+ Penuh (termasuk Mode Aman)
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

      int    maxLay          = MathMax(1, MathMin(30, p.maxLayers));
      bool   inRecoveryMode  = (m_recoveryDebt > 0.01 || m_pendingReopenLot > 0.0001);
      int    activeMaxLayers = (inRecoveryMode && p.useRecoveryLayerCap)
                               ? MathMax(1, MathMin(maxLay, MathMax(1, p.maxRecoveryLayers)))
                               : maxLay;
      double stepUSD         = MathMax(0.05, p.layerStepUSD);
      double cutDist         = MathMax(0.0, p.cutLossStepUSD);
      double cutMoney        = MathMax(0.0, p.cutLossMoney);
      double maxLotCap       = MathMax(p.baseLot, p.maxLot);
      double mult            = MathMax(1.0, MathMin(3.0, p.lotMultiplier));

      // 2. CEK CUT LOSS OTOMATIS -> Tutup semua layer & KUNCI TOTAL JUMLAH LOT semua layer tsb!
      if(buyS.count > 0)
      {
         bool hitMoneyCut = (cutMoney > 0.0 && buyS.totalPL <= -cutMoney);
         bool hitDistCut  = (cutDist > 0.0 && buyS.count >= activeMaxLayers && bid <= buyS.lowestOpen - cutDist);
         if(hitMoneyCut || hitDistCut)
         {
            double cutLotSum = p.reopenSameTotalLot ? buyS.totalLots : buyS.lastLot;
            double lockedLot = ZSX_NormalizeLots(m_symbol, MathMin(cutLotSum, maxLotCap));
            m_tpSlActive        = false;
            m_partialLockActive = false;
            m_partialPctLocked  = false;
            m_momentumRiding    = false;
            m_rideBestPx        = 0.0;
            m_eaCutPending      = true;
            m_eaCutExpected     = buyS.count;
            m_eaCutSeen         = 0;
            m_eaCutPresetLot    = lockedLot;
            m_eaCutNetPL        = 0.0;
            m_eaCutDeadline     = now + 2;
            m_recoveryLot       = lockedLot;
            m_pendingReopenLot  = lockedLot;
            PersistState();
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_BUY);
            if(cls <= 0) m_eaCutPending = false;
            else if(m_eaCutPending)
            {
               m_eaCutExpected = cls;
               if(m_eaCutSeen >= m_eaCutExpected) FlushEaCutLoss(p);
            }
            PrintFormat("[ZS-X Gilingan Rec] CUT LOSS BUY (%d layer | Jumlah Total Lot %.2f | PL %.2f) -> LOCKED recovery %.2f lot!",
                        cls, buyS.totalLots, buyS.totalPL, lockedLot);
            return;
         }
      }

      if(sellS.count > 0)
      {
         bool hitMoneyCut = (cutMoney > 0.0 && sellS.totalPL <= -cutMoney);
         bool hitDistCut  = (cutDist > 0.0 && sellS.count >= activeMaxLayers && ask >= sellS.highestOpen + cutDist);
         if(hitMoneyCut || hitDistCut)
         {
            double cutLotSum = p.reopenSameTotalLot ? sellS.totalLots : sellS.lastLot;
            double lockedLot = ZSX_NormalizeLots(m_symbol, MathMin(cutLotSum, maxLotCap));
            m_tpSlActive        = false;
            m_partialLockActive = false;
            m_partialPctLocked  = false;
            m_momentumRiding    = false;
            m_rideBestPx        = 0.0;
            m_eaCutPending      = true;
            m_eaCutExpected     = sellS.count;
            m_eaCutSeen         = 0;
            m_eaCutPresetLot    = lockedLot;
            m_eaCutNetPL        = 0.0;
            m_eaCutDeadline     = now + 2;
            m_recoveryLot       = lockedLot;
            m_pendingReopenLot  = lockedLot;
            PersistState();
            int cls = CloseSideGuaranteed(trade, POSITION_TYPE_SELL);
            if(cls <= 0) m_eaCutPending = false;
            else if(m_eaCutPending)
            {
               m_eaCutExpected = cls;
               if(m_eaCutSeen >= m_eaCutExpected) FlushEaCutLoss(p);
            }
            PrintFormat("[ZS-X Gilingan Rec] CUT LOSS SELL (%d layer | Jumlah Total Lot %.2f | PL %.2f) -> LOCKED recovery %.2f lot!",
                        cls, sellS.totalLots, sellS.totalPL, lockedLot);
            return;
         }
      }

      if(!spreadOk)
      {
         m_hudPhase = "SPREAD TINGGI (TAHAN)";
         return;
      }

      double activeStepUSD = (inRecoveryMode && p.useRecoveryStep)
                             ? MathMax(0.05, p.recoveryStepUSD)
                             : stepUSD;

      // 3. SISTEM MENGGILING (NORMAL: maxLayers | RECOVERY: dibatasi activeMaxLayers + dilarang tambah saat SL+ Cicil ON!)
      if(buyS.count > 0 && buyS.count < activeMaxLayers && !m_tpSlActive && !m_partialLockActive)
      {
         if(ask <= buyS.lowestOpen - activeStepUSD && now >= m_lastEntryTime + 1)
         {
            double rawNext = (mult <= 1.0001) ? buyS.lastLot : (buyS.lastLot * mult);
            double nextLot = ZSX_NormalizeLotsNearest(m_symbol, MathMin(rawNext, maxLotCap));
            string cmt     = StringFormat("ZSX-GIL-B%d", buyS.count + 1);
            if(trade.Buy(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_BUY);
               PrintFormat("[ZS-X Gilingan Rec] GILING BUY Layer #%d/%d (%.2f lot) @ %.3f (Step %.2f USD%s)",
                           buyS.count + 1, activeMaxLayers, nextLot, ask, activeStepUSD,
                           (inRecoveryMode && p.useRecoveryStep) ? " [REC-STEP]" : "");
            }
         }
         return;
      }

      if(sellS.count > 0 && sellS.count < activeMaxLayers && !m_tpSlActive && !m_partialLockActive)
      {
         if(bid >= sellS.highestOpen + activeStepUSD && now >= m_lastEntryTime + 1)
         {
            double rawNext = (mult <= 1.0001) ? sellS.lastLot : (sellS.lastLot * mult);
            double nextLot = ZSX_NormalizeLotsNearest(m_symbol, MathMin(rawNext, maxLotCap));
            string cmt     = StringFormat("ZSX-GIL-S%d", sellS.count + 1);
            if(trade.Sell(nextLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime = now;
               ClearSideStops(trade, POSITION_TYPE_SELL);
               PrintFormat("[ZS-X Gilingan Rec] GILING SELL Layer #%d/%d (%.2f lot) @ %.3f (Step %.2f USD%s)",
                           sellS.count + 1, activeMaxLayers, nextLot, bid, activeStepUSD,
                           (inRecoveryMode && p.useRecoveryStep) ? " [REC-STEP]" : "");
            }
         }
         return;
      }

      // 4. ENTRY BARU (RSI PERIODE 3: >= 51 BUY, <= 49 SELL) — TANPA TP/SL AWAL!
      if(buyS.count == 0 && sellS.count == 0)
      {
         // Tunggu burst deal selesai diproses dulu (maks 1-2 dtk) agar hutang & total lot 100% akurat
         if(m_eaCutPending || m_eaTpPending || m_extActive)
            return;

         bool isInstantReopen = (m_pendingReopenLot > 0.0001);
         bool isRecEntry      = (isInstantReopen || m_recoveryDebt > 0.01);

         // OPSIONAL PENGAMAN #7: ANTI-PING-PONG (PAUSE PANJANG BADAI + JEDA WAJIB SETELAH CUT LOSS)
         if(p.useAntiPingPong)
         {
            if(m_whipsawPauseUntil > 0)
            {
               if(now < m_whipsawPauseUntil)
               {
                  int remSec = (int)(m_whipsawPauseUntil - now);
                  m_hudPhase = StringFormat("PAUSE PING-PONG (%dm %02ds | %dx Cut)",
                                            remSec / 60, remSec % 60, m_consecCutLoss);
                  return;
               }
               // Masa istirahat selesai -> reset counter agar siap lanjut di market tenang
               m_whipsawPauseUntil = 0;
               m_consecCutLoss     = 0;
               PersistState();
            }

            if(p.cutLossCooldownSec > 0 && m_lastCutClose > 0)
            {
               datetime readyAt = m_lastCutClose + p.cutLossCooldownSec;
               if(now < readyAt)
               {
                  int remSec = (int)(readyAt - now);
                  m_hudPhase = StringFormat("JEDA CUT LOSS (%ds) -> SIAP REC %.2fL",
                                            remSec, (m_pendingReopenLot > 0.0001 ? m_pendingReopenLot : m_recoveryLot));
                  return;
               }
            }
         }

         // Setelah Profit: ikuti cooldownSec. Setelah Cut Loss (jika Pengaman #7 OFF): langsung reopen!
         if(!isInstantReopen && now < m_lastProfitClose + MathMax(0, p.cooldownSec))
         {
            m_hudPhase = "COOLDOWN SETELAH PROFIT";
            return;
         }

         double chosenLot = p.baseLot;
         if(m_pendingReopenLot > 0.0001)
            chosenLot = m_pendingReopenLot;
         else if(m_recoveryDebt > 0.01 && m_recoveryLot > 0.0001)
            chosenLot = m_recoveryLot;
         double openLot = ZSX_NormalizeLots(m_symbol, MathMin(MathMax(0.01, chosenLot), maxLotCap));

         bool sigBuy  = (rsiVal >= p.rsiBuyLevel);
         bool sigSell = (rsiVal <= p.rsiSellLevel);

         // OPSIONAL PENGAMAN #3: BATAS JENUH ANTI-PUCUK / ANTI-DASAR RSI (BUY 51-85, SELL 15-49)
         if(p.useRsiZoneCap)
         {
            if(sigBuy && p.rsiBuyMax > p.rsiBuyLevel && rsiVal > p.rsiBuyMax)
            {
               sigBuy = false;
               m_hudPhase = StringFormat("%sTAHAN KEPUCUKAN (RSI %.1f > %.0f)",
                                         isRecEntry ? StringFormat("REC %.2fL: ", openLot) : "",
                                         rsiVal, p.rsiBuyMax);
               return;
            }
            if(sigSell && p.rsiSellMin < p.rsiSellLevel && rsiVal < p.rsiSellMin)
            {
               sigSell = false;
               m_hudPhase = StringFormat("%sTAHAN KEDASARAN (RSI %.1f < %.0f)",
                                         isRecEntry ? StringFormat("REC %.2fL: ", openLot) : "",
                                         rsiVal, p.rsiSellMin);
               return;
            }
         }

         if(!sigBuy && !sigSell)
         {
            m_hudPhase = isRecEntry
                         ? StringFormat("SIAP REC %.2f LOT (TUNGGU RSI 49/51)", openLot)
                         : "NETRAL (RSI 49-51)";
            return;
         }

         // OPSIONAL PENGAMAN #1: FILTER TREN EMA KHUSUS SAAT FASE RECOVERY (BISA ON/OFF)
         if(isRecEntry && p.useRecoveryEmaFilter)
         {
            double emaBuf[1];
            if(m_emaH == INVALID_HANDLE || CopyBuffer(m_emaH, 0, 0, 1, emaBuf) < 1 || emaBuf[0] <= 0.0)
               return;

            double emaVal  = emaBuf[0];
            bool   emaBull = (bid > emaVal);
            bool   emaBear = (ask < emaVal);

            if(sigBuy && !emaBull)  sigBuy  = false;
            if(sigSell && !emaBear) sigSell = false;

            if(!sigBuy && !sigSell)
            {
               m_hudPhase = StringFormat("REC %.2f LOT: TUNGGU SEARAH EMA(%d)", openLot, p.recoveryEmaPeriod);
               return;
            }
         }

         if(sigBuy)
         {
            string cmt = isRecEntry ? "ZSX-GIL-REC-B1" : "ZSX-GIL-B1";
            if(trade.Buy(openLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime     = now;
               m_tpSlActive        = false;
               m_partialLockActive = false;
               m_partialPctLocked  = false;
               m_momentumRiding    = false;
               m_rideBestPx        = 0.0;
               if(isInstantReopen) { m_pendingReopenLot = 0.0; PersistState(); }
               PrintFormat("[ZS-X Gilingan Rec] %s BUY (%.2f lot) | RSI(%d)=%.1f >= %.1f | Hutang: %.2f%s",
                           isRecEntry ? "RECOVERY" : "ENTRY BARU",
                           openLot, p.rsiPeriod, rsiVal, p.rsiBuyLevel, m_recoveryDebt,
                           (isRecEntry && p.useRecoveryEmaFilter) ? " [EMA-OK]" : "");
            }
         }
         else if(sigSell)
         {
            string cmt = isRecEntry ? "ZSX-GIL-REC-S1" : "ZSX-GIL-S1";
            if(trade.Sell(openLot, m_symbol, 0.0, 0.0, 0.0, cmt))
            {
               m_lastEntryTime     = now;
               m_tpSlActive        = false;
               m_partialLockActive = false;
               m_partialPctLocked  = false;
               m_momentumRiding    = false;
               m_rideBestPx        = 0.0;
               if(isInstantReopen) { m_pendingReopenLot = 0.0; PersistState(); }
               PrintFormat("[ZS-X Gilingan Rec] %s SELL (%.2f lot) | RSI(%d)=%.1f <= %.1f | Hutang: %.2f%s",
                           isRecEntry ? "RECOVERY" : "ENTRY BARU",
                           openLot, p.rsiPeriod, rsiVal, p.rsiSellLevel, m_recoveryDebt,
                           (isRecEntry && p.useRecoveryEmaFilter) ? " [EMA-OK]" : "");
            }
         }
      }
   }
};

#endif
