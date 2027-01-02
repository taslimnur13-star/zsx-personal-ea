//+------------------------------------------------------------------+
//|                                               ZSX_TradeUtils.mqh |
//|          Trade Execution, Normalization, Risk & History Helpers  |
//+------------------------------------------------------------------+
#ifndef __ZSX_TRADEUTILS_MQH__
#define __ZSX_TRADEUTILS_MQH__

#include <Trade\Trade.mqh>
#include "ZSX_Types.mqh"

int ZSX_VolumeDigits(const string sym)
{
   double step = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(step <= 0.0) return 2;
   int digits = 0;
   double scaled = step;
   while(digits < 6 && MathAbs(scaled - MathRound(scaled)) > 1e-6)
   {
      scaled *= 10.0;
      digits++;
   }
   return digits;
}

double ZSX_NormalizeLots(const string sym, double lots)
{
   double minLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0.0) lotStep = 0.01;

   lots = MathFloor((lots + 1e-9) / lotStep) * lotStep;
   if(lots < minLot) lots = minLot;
   if(lots > maxLot) lots = maxLot;

   return NormalizeDouble(lots, ZSX_VolumeDigits(sym));
}

// Pembulatan lot ke step terdekat (untuk kurva halus 1.35x: 0.01, 0.01, 0.02, 0.02, 0.03, 0.04)
double ZSX_NormalizeLotsNearest(const string sym, double lots)
{
   double minLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0.0) lotStep = 0.01;

   lots = MathRound(lots / lotStep) * lotStep;
   if(lots < minLot) lots = minLot;
   if(lots > maxLot) lots = maxLot;

   return NormalizeDouble(lots, ZSX_VolumeDigits(sym));
}

double ZSX_NormalizePrice(const string sym, double price)
{
   double tickSize = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   int digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   if(tickSize > 0.0)
      price = MathRound(price / tickSize) * tickSize;
   return NormalizeDouble(price, digits);
}

double ZSX_MinStopDistance(const string sym)
{
   long stopsLevel  = SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
   long maxLvl      = MathMax(stopsLevel, freezeLevel);
   double point     = SymbolInfoDouble(sym, SYMBOL_POINT);
   return (maxLvl + 5) * point;
}

bool ZSX_IsBtcSymbol(const string sym)
{
   string upper = sym;
   StringToUpper(upper);
   return (StringFind(upper, "BTC") >= 0 || StringFind(upper, "BITCOIN") >= 0);
}

// Konversi Pips ke satuan harga chart:
// - Bitcoin (BTCUSD / BTCUSDm / BTCUSDc / BTCUSDT): 1 pip = 1.00 USD (100 pips = 100 USD)
// - Gold (XAUUSDm / XAUUSDc / XAUUSDT / GOLD): 1 pip = 0.10 USD (10 pips = 1.00 USD)
// - Pair Forex 3 atau 5 digit: 1 pip = 10 * _Point
// - Pair Forex 2 atau 4 digit: 1 pip = 1 * _Point
double ZSX_PipSize(const string sym)
{
   if(ZSX_IsBtcSymbol(sym))
      return 1.0;

   string upper = sym;
   StringToUpper(upper);
   if(StringFind(upper, "XAU") >= 0 || StringFind(upper, "GOLD") >= 0)
      return 0.10;

   int    digits = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double pt     = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(digits == 3 || digits == 5)
      return pt * 10.0;
   return pt;
}

double ZSX_PipsToPrice(const string sym, const double pips)
{
   return pips * ZSX_PipSize(sym);
}

double ZSX_CurrentSpreadPoints(const string sym)
{
   double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   double pt  = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0.0) return 0.0;
   return (ask - bid) / pt;
}

void ZSX_CountExposure(const string sym,
                       const long magic,
                       int &buyCount,
                       int &sellCount,
                       double &buyLots,
                       double &sellLots,
                       double &floatingPL,
                       int &pendingCount)
{
   buyCount     = 0;
   sellCount    = 0;
   buyLots      = 0.0;
   sellLots     = 0.0;
   floatingPL   = 0.0;
   pendingCount = 0;

   int totalPos = PositionsTotal();
   for(int i = 0; i < totalPos; i++)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double vol = PositionGetDouble(POSITION_VOLUME);
      double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      floatingPL += pl;

      if(ptype == POSITION_TYPE_BUY)
      {
         buyCount++;
         buyLots += vol;
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         sellCount++;
         sellLots += vol;
      }
   }

   int totalOrd = OrdersTotal();
   for(int i = 0; i < totalOrd; i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(!OrderSelect(ticket)) continue;
      if(OrderGetString(ORDER_SYMBOL) != sym) continue;
      if(OrderGetInteger(ORDER_MAGIC) != magic) continue;
      pendingCount++;
   }
}

int ZSX_CountTotalPositions(const string sym, const long magic)
{
   int b, s, p;
   double bl, sl, pl;
   ZSX_CountExposure(sym, magic, b, s, bl, sl, pl, p);
   return b + s;
}

int ZSX_DeleteAllPending(CTrade &trade, const string sym, const long magic)
{
   int deleted = 0;
   int total = OrdersTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(!OrderSelect(ticket)) continue;
      if(OrderGetString(ORDER_SYMBOL) != sym) continue;
      if(OrderGetInteger(ORDER_MAGIC) != magic) continue;

      if(trade.OrderDelete(ticket))
         deleted++;
   }
   return deleted;
}

int ZSX_CloseAllPositions(CTrade &trade, const string sym, const long magic)
{
   int closed = 0;
   for(int attempt = 0; attempt < 3; attempt++)
   {
      int failed = 0;
      int total  = PositionsTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(!PositionSelectByTicket(ticket)) continue;
         if(PositionGetString(POSITION_SYMBOL) != sym) continue;
         if(PositionGetInteger(POSITION_MAGIC) != magic) continue;

         if(trade.PositionClose(ticket))
            closed++;
         else
         {
            failed++;
            PrintFormat("[ZS-X CLOSE ERR] Gagal close #%I64u (try %d): %u %s",
                        ticket, attempt + 1, trade.ResultRetcode(), trade.ResultRetcodeDescription());
         }
      }
      if(failed == 0)
         break;
   }
   return closed;
}

int ZSX_CloseSidePositions(CTrade &trade, const string sym, const long magic, ENUM_POSITION_TYPE side)
{
   int closed = 0;
   int total = PositionsTotal();
   for(int i = total - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != sym) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != side) continue;

      if(trade.PositionClose(ticket))
         closed++;
   }
   return closed;
}

// Hitung realized net profit hari ini (berdasarkan offset UTC user, misal +7 WIB)
double ZSX_CalculateTodayProfit(const string sym, const long magic, const int utcOffsetHours)
{
   datetime nowServer = TimeCurrent();
   datetime nowGMT    = TimeGMT();
   long     serverMinusGMT = (long)nowServer - (long)nowGMT;

   datetime localNow  = nowGMT + utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime localMidnightGMT    = StructToTime(dt) - utcOffsetHours * 3600;
   datetime localMidnightServer = (datetime)((long)localMidnightGMT + serverMinusGMT);

   if(!HistorySelect(localMidnightServer, nowServer + 60))
      return 0.0;

   double totalPL = 0.0;
   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong dealTicket = HistoryDealGetTicket(i);
      if(dealTicket == 0) continue;

      if(HistoryDealGetString(dealTicket, DEAL_SYMBOL) != sym) continue;
      if(HistoryDealGetInteger(dealTicket, DEAL_MAGIC) != magic) continue;

      ENUM_DEAL_TYPE dtype = (ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

      totalPL += HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
      totalPL += HistoryDealGetDouble(dealTicket, DEAL_SWAP);
      totalPL += HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
      totalPL += HistoryDealGetDouble(dealTicket, DEAL_FEE);
   }
   return totalPL;
}

// Cek apakah waktu saat ini masuk dalam jadwal ON/OFF (menggunakan zona waktu user, misal WIB UTC+7)
bool ZSX_IsWithinSchedule(const ZSXScheduleConfig &sched)
{
   if(!sched.enabled) return true;

   datetime localNow = TimeGMT() + sched.utcOffsetHours * 3600;
   MqlDateTime dt;
   TimeToStruct(localNow, dt);

   int nowMin   = dt.hour * 60 + dt.min;
   int startMin = sched.startHour * 60 + sched.startMinute;
   int endMin   = sched.endHour * 60 + sched.endMinute;

   if(startMin == endMin) return true; // 24 jam
   if(startMin < endMin)
      return (nowMin >= startMin && nowMin < endMin);

   // Mendukung jadwal lintas tengah malam (misal 22:00 - 06:00)
   return (nowMin >= startMin || nowMin < endMin);
}

#endif
