'use strict';

/**
 * Simulator Multi-Pair MT5 EA v6.00 (Order Engine: BUY STOP & SELL STOP)
 * Mensimulasikan 2 chart (XAUUSDm & BTCUSDm) dengan pending Buy/Sell Stop, OCO,
 * equity curve, win rate, cooldown, dan posisi aktif.
 */

const fs = require('node:fs');
const path = require('node:path');

function loadEnv() {
  const envPath = path.join(__dirname, '.env');
  if (!fs.existsSync(envPath)) return;
  for (const raw of fs.readFileSync(envPath, 'utf8').split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq > 0) {
      const k = line.slice(0, eq).trim();
      const v = line.slice(eq + 1).trim().replace(/^["']|["']$/g, '');
      if (!process.env[k]) process.env[k] = v;
    }
  }
}

loadEnv();

const SERVER_URL = process.env.SIM_SERVER_URL || `http://127.0.0.1:${process.env.PORT || 3080}`;
const API_KEY = process.env.EA_API_KEY || 'zsx-personal-key-2026';

function createSimChart(opts) {
  return {
    pairId: opts.pairId,
    symbol: opts.symbol,
    bid: opts.startBid,
    spreadUSD: opts.spreadUSD,
    spreadPoints: opts.spreadPoints,
    pipScaleUSD: opts.pipScaleUSD,
    valPerUnitLot: opts.valPerUnitLot,
    volStep: opts.volStep,
    startBalance: opts.startBalance,
    balance: opts.balance,
    todayProfit: opts.startTodayProfit,
    todayTrades: opts.startTodayTrades,
    todayWins: opts.startTodayWins,
    allTimeProfit: opts.startAllProfit,
    allTimeTrades: opts.startAllTrades,
    allTimeWins: opts.startAllWins,
    startDate: '2026-12-01',
    buyStopPrice: 0,
    sellStopPrice: 0,
    cooldownLeftSec: 0,
    activePos: null,
    activeModule: 'MOD_STOP_BREAKOUT',
    equityGuardTriggered: false,
    lastAckCommandId: 0,
    state: 'RUNNING',
    stateLabel: 'RUNNING',
    stateReason: `BUY/SELL STOP aktif (${opts.symbol})`
  };
}

const charts = [
  createSimChart({
    pairId: 'XAUUSD',
    symbol: 'XAUUSDm',
    startBid: 4597.10,
    spreadUSD: 0.20,
    spreadPoints: 200.0,
    pipScaleUSD: 0.10,
    valPerUnitLot: 100.0,
    volStep: 0.85,
    startBalance: 5000.0,
    balance: 4826.5,
    startTodayProfit: 142.5,
    startTodayTrades: 13,
    startTodayWins: 7,
    startAllProfit: 626.5,
    startAllTrades: 64,
    startAllWins: 38
  }),
  createSimChart({
    pairId: 'BTCUSD',
    symbol: 'BTCUSDm',
    startBid: 94250.0,
    spreadUSD: 24.0,
    spreadPoints: 2400.0,
    pipScaleUSD: 1.0,
    valPerUnitLot: 1.0,
    volStep: 55.0,
    startBalance: 5000.0,
    balance: 5185.0,
    startTodayProfit: 85.0,
    startTodayTrades: 6,
    startTodayWins: 4,
    startAllProfit: 185.0,
    startAllTrades: 22,
    startAllWins: 14
  })
];

async function tickChart(c) {
  const delta = (Math.random() - 0.49) * c.volStep;
  c.bid = Math.round((c.bid + delta) * 100) / 100;
  const ask = Math.round((c.bid + c.spreadUSD) * 100) / 100;

  let flt = 0;
  const positions = [];
  if (c.activePos) {
    flt = c.activePos.side === 'BUY'
      ? (c.bid - c.activePos.price) * (c.activePos.lot * c.valPerUnitLot)
      : (c.activePos.price - ask) * (c.activePos.lot * c.valPerUnitLot);
    flt = Math.round(flt * 100) / 100;
    positions.push({ ...c.activePos, profit: flt });
  }

  const equity = c.balance + flt;
  const ddPct = flt < 0 ? (-flt / Math.max(1, c.balance)) * 100 : 0;

  const telemetry = {
    accountNumber: 50948217,
    accountCurrency: 'USC',
    symbol: c.symbol,
    bid: c.bid,
    ask,
    spreadPoints: c.spreadPoints,
    balance: Number(c.balance.toFixed(2)),
    equity: Number(equity.toFixed(2)),
    freeMargin: Number((equity * 0.94).toFixed(2)),
    floatingPL: flt,
    drawdownPct: Number(ddPct.toFixed(2)),
    todayProfit: Number(c.todayProfit.toFixed(2)),
    todayTrades: c.todayTrades,
    todayWins: c.todayWins,
    allTimeProfit: Number(c.allTimeProfit.toFixed(2)),
    allTimeTrades: c.allTimeTrades,
    allTimeWins: c.allTimeWins,
    startBalance: c.startBalance,
    startDate: c.startDate,
    buyStopPrice: Number(c.buyStopPrice.toFixed(2)),
    sellStopPrice: Number(c.sellStopPrice.toFixed(2)),
    cooldownLeftSec: c.cooldownLeftSec,
    activePositions: positions,
    openBuyCount: c.activePos && c.activePos.side === 'BUY' ? 1 : 0,
    openSellCount: c.activePos && c.activePos.side === 'SELL' ? 1 : 0,
    pendingCount: (c.buyStopPrice > 0 ? 1 : 0) + (c.sellStopPrice > 0 ? 1 : 0),
    openBuyLots: c.activePos && c.activePos.side === 'BUY' ? c.activePos.lot : 0,
    openSellLots: c.activePos && c.activePos.side === 'SELL' ? c.activePos.lot : 0,
    activeModule: c.activeModule,
    targetModule: c.activeModule,
    state: c.state,
    stateLabel: c.stateLabel,
    stateReason: c.stateReason,
    equityGuardTriggered: c.equityGuardTriggered,
    lastAckCommandId: c.lastAckCommandId
  };

  try {
    const res = await fetch(`${SERVER_URL}/api/ea/sync`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-API-Key': API_KEY },
      body: JSON.stringify(telemetry)
    });
    if (!res.ok) return;
    const data = await res.json();
    const cfg = data.config;
    c.activeModule = cfg.targetModule || 'MOD_STOP_BREAKOUT';

    if (data.pendingCommand && data.pendingCommand.id > c.lastAckCommandId) {
      if (data.pendingCommand.type === 'CLOSE_ALL') {
        c.activePos = null;
        c.buyStopPrice = 0;
        c.sellStopPrice = 0;
      } else if (data.pendingCommand.type === 'RESET_GUARD') {
        c.equityGuardTriggered = false;
      }
      c.lastAckCommandId = data.pendingCommand.id;
    }

    if (!cfg.power) {
      c.state = cfg.stopMode === 'HARD_LOCK' ? 'HARD_LOCK' : (c.activePos ? 'SAFE_STOP' : 'STANDBY');
      c.stateLabel = c.state;
      c.buyStopPrice = 0;
      c.sellStopPrice = 0;
      return;
    }

    c.state = 'RUNNING';
    c.stateLabel = 'RUNNING';
    const sb = cfg.params.MOD_STOP_BREAKOUT;
    const offset = sb.entryOffsetPips * c.pipScaleUSD;

    if (c.activePos) {
      // Simulasi close TP/SL
      const slDist = sb.stopLossPips * c.pipScaleUSD;
      const tpDist = sb.takeProfitPips * c.pipScaleUSD;
      const diff = c.activePos.side === 'BUY' ? (c.bid - c.activePos.price) : (c.activePos.price - ask);
      if (diff >= tpDist || diff <= -slDist || Math.random() < 0.08) {
        c.balance += flt;
        c.todayProfit += flt;
        c.allTimeProfit += flt;
        c.todayTrades += 1;
        c.allTimeTrades += 1;
        if (flt > 0) { c.todayWins += 1; c.allTimeWins += 1; }
        c.activePos = null;
        c.cooldownLeftSec = sb.cooldownSec;
      }
    } else if (c.cooldownLeftSec > 0) {
      c.cooldownLeftSec = Math.max(0, c.cooldownLeftSec - 3);
      c.buyStopPrice = 0;
      c.sellStopPrice = 0;
    } else if (c.buyStopPrice === 0 && c.sellStopPrice === 0) {
      c.buyStopPrice = ask + offset;
      c.sellStopPrice = c.bid - offset;
    } else {
      if (ask >= c.buyStopPrice) {
        c.activePos = { side: 'BUY', lot: sb.lotSize, price: c.buyStopPrice };
        c.buyStopPrice = 0;
        c.sellStopPrice = 0;
      } else if (c.bid <= c.sellStopPrice) {
        c.activePos = { side: 'SELL', lot: sb.lotSize, price: c.sellStopPrice };
        c.buyStopPrice = 0;
        c.sellStopPrice = 0;
      } else if (sb.followPrice) {
        if (ask + offset < c.buyStopPrice) c.buyStopPrice = ask + offset;
        if (c.bid - offset > c.sellStopPrice) c.sellStopPrice = c.bid - offset;
      }
    }
  } catch (err) {
    console.error(`[SIM ${c.pairId}] Error:`, err.message);
  }
}

async function tickAll() {
  for (const c of charts) await tickChart(c);
}

console.log(`[SIM] Memulai simulator Multi-Pair v6.00 (BUY/SELL STOP) ke ${SERVER_URL}...`);
tickAll();
setInterval(tickAll, 2500);
