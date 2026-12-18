'use strict';

/**
 * Simulator Multi-Pair MT5 EA v4.00 untuk uji coba Web Dashboard ZS-X (XAUUSDm + BTCUSDm):
 * - Modul 01: ZS-X EMA SCALPER
 * - Modul 02: ZS-X GRID LIMIT SCALPER
 * - Modul 03: ZS-X PSAR TREND PRO
 * - Modul 04: ZS-X GILINGAN RECOVERY + Momentum Velocity Rider
 * Mensimulasikan 2 chart berjalan bersamaan (XAUUSDm & BTCUSDm) ke /api/ea/sync yang sama.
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

let sharedBalance = 40000.0;

function createSimChart(opts) {
  return {
    pairId: opts.pairId,
    symbol: opts.symbol,
    bid: opts.startBid,
    spreadUSD: opts.spreadUSD,
    spreadPoints: opts.spreadPoints,
    pipScaleUSD: opts.pipScaleUSD,
    valPerUnitLot: opts.valPerUnitLot, // USC per 1.00 USD move per 1.00 lot
    volStep: opts.volStep,
    activeModule: opts.startModule,
    targetModule: opts.startModule,
    todayProfit: opts.startTodayProfit,
    openBuy: [],
    openSell: [],
    pendingCount: 0,
    equityGuardTriggered: false,
    targetHitToday: false,
    targetHitValue: 0,
    lastAckCommandId: 0,
    state: 'RUNNING',
    stateLabel: 'ONLINE (AKTIF)',
    stateReason: `Berjalan normal (Simulasi ${opts.symbol})`
  };
}

const charts = [
  createSimChart({
    pairId: 'XAUUSD',
    symbol: 'XAUUSDm',
    startBid: 3685.40,
    spreadUSD: 0.20,
    spreadPoints: 200.0,
    pipScaleUSD: 0.10,
    valPerUnitLot: 100.0,
    volStep: 0.95,
    startModule: 'MOD_GRID_LIMIT',
    startTodayProfit: 342.5
  }),
  createSimChart({
    pairId: 'BTCUSD',
    symbol: 'BTCUSDm',
    startBid: 94250.00,
    spreadUSD: 24.0,
    spreadPoints: 2400.0,
    pipScaleUSD: 1.0,
    valPerUnitLot: 1.0,
    volStep: 65.0,
    startModule: 'MOD_GILINGAN_RECOVERY',
    startTodayProfit: 185.0
  })
];

function modLabel(id) {
  if (id === 'MOD_EMA_SCALPER') return 'ZS-X EMA SCALPER';
  if (id === 'MOD_PSAR_TREND') return 'ZS-X PSAR TREND PRO';
  if (id === 'MOD_GILINGAN_RECOVERY') return 'ZS-X GILINGAN RECOVERY';
  return 'ZS-X GRID LIMIT SCALPER';
}

async function tickChart(c) {
  const delta = (Math.random() - 0.49) * c.volStep;
  c.bid = Math.round((c.bid + delta) * 100) / 100;
  const ask = Math.round((c.bid + c.spreadUSD) * 100) / 100;

  let flt = 0;
  for (const p of c.openBuy) flt += (c.bid - p.entry) * (p.lot * c.valPerUnitLot);
  for (const p of c.openSell) flt += (p.entry - ask) * (p.lot * c.valPerUnitLot);

  const equity = sharedBalance + flt;
  const ddPct = flt < 0 ? (-flt / sharedBalance) * 100 : 0;

  const telemetry = {
    accountNumber: 50948217,
    accountCurrency: 'USC',
    symbol: c.symbol,
    bid: c.bid,
    ask,
    spreadPoints: c.spreadPoints,
    balance: Number(sharedBalance.toFixed(2)),
    equity: Number(equity.toFixed(2)),
    freeMargin: Number((equity * 0.94).toFixed(2)),
    floatingPL: Number(flt.toFixed(2)),
    drawdownPct: Number(ddPct.toFixed(2)),
    todayProfit: Number(c.todayProfit.toFixed(2)),
    openBuyCount: c.openBuy.length,
    openSellCount: c.openSell.length,
    pendingCount: c.pendingCount,
    openBuyLots: Number(c.openBuy.reduce((a, b) => a + b.lot, 0).toFixed(2)),
    openSellLots: Number(c.openSell.reduce((a, b) => a + b.lot, 0).toFixed(2)),
    trimProfitPool: 0,
    activeModule: c.activeModule,
    targetModule: c.targetModule,
    state: c.state,
    stateLabel: c.stateLabel,
    stateReason: c.stateReason,
    equityGuardTriggered: c.equityGuardTriggered,
    lastAckCommandId: c.lastAckCommandId
  };

  try {
    const res = await fetch(`${SERVER_URL}/api/ea/sync`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-API-Key': API_KEY
      },
      body: JSON.stringify(telemetry)
    });
    if (!res.ok) {
      console.error(`[SIM ${c.pairId}] Sync HTTP ${res.status}`);
      return;
    }
    const data = await res.json();
    const cfg = data.config;
    c.targetModule = cfg.targetModule;

    if (data.pendingCommand && data.pendingCommand.id > c.lastAckCommandId) {
      if (data.pendingCommand.type === 'CLOSE_ALL') {
        c.openBuy = [];
        c.openSell = [];
        c.pendingCount = 0;
        console.log(`[SIM ${c.pairId}] CLOSE_ALL dieksekusi.`);
      } else if (data.pendingCommand.type === 'RESET_GUARD') {
        c.equityGuardTriggered = false;
        console.log(`[SIM ${c.pairId}] Equity Guard di-reset.`);
      }
      c.lastAckCommandId = data.pendingCommand.id;
    }

    const totalOpen = c.openBuy.length + c.openSell.length;

    if (cfg.equityGuard.enabled && ddPct >= cfg.equityGuard.maxDDPct) {
      c.equityGuardTriggered = true;
      c.pendingCount = 0;
      if (cfg.equityGuard.action === 'CLOSE_AND_LOCK') {
        c.openBuy = [];
        c.openSell = [];
      }
    }
    if (c.equityGuardTriggered) {
      c.state = 'EQUITY_GUARD';
      c.stateLabel = 'EQUITY GUARD AKTIF';
      c.stateReason = `Max DD ${cfg.equityGuard.maxDDPct}% tercapai`;
      c.pendingCount = 0;
      return;
    }

    if (!cfg.dailyTarget.enabled || cfg.dailyTarget.targetUSC <= 0) {
      c.targetHitToday = false;
    } else {
      if (c.targetHitToday && cfg.dailyTarget.targetUSC > c.targetHitValue) {
        c.targetHitToday = false;
      }
      if (!c.targetHitToday && (c.todayProfit >= cfg.dailyTarget.targetUSC || c.todayProfit + flt >= cfg.dailyTarget.targetUSC)) {
        c.targetHitToday = true;
        c.targetHitValue = cfg.dailyTarget.targetUSC;
        sharedBalance += flt;
        c.todayProfit += flt;
        c.openBuy = [];
        c.openSell = [];
        c.pendingCount = 0;
      }
      if (c.targetHitToday) {
        c.openBuy = [];
        c.openSell = [];
        c.pendingCount = 0;
        c.state = 'TARGET_HIT';
        c.stateLabel = 'TARGET HARIAN TERCAPAI (CLOSE ALL)';
        c.stateReason = `Target ${cfg.dailyTarget.targetUSC} tercapai (Net ${c.todayProfit.toFixed(2)})`;
        return;
      }
    }

    if (!cfg.power && cfg.stopMode === 'HARD_LOCK') {
      c.state = 'HARD_LOCK';
      c.stateLabel = 'KUNCI PENUH (LOCKED)';
      c.stateReason = 'System Core OFF (Kunci Penuh Instan)';
      c.pendingCount = 0;
      return;
    }

    if (c.activeModule !== c.targetModule) {
      c.pendingCount = 0;
      const targetLabel = modLabel(c.targetModule);
      if (totalOpen === 0) {
        c.activeModule = c.targetModule;
        c.state = 'RUNNING';
        c.stateLabel = 'ONLINE (AKTIF)';
        c.stateReason = `Beralih ke ${targetLabel}`;
      } else {
        c.state = 'SWITCHING';
        c.stateLabel = 'GRACEFUL SWITCH';
        c.stateReason = `Kawal ${totalOpen} posisi sebelum ganti ke ${targetLabel}`;
        if (c.openBuy.length > 0) c.openBuy.pop();
        else if (c.openSell.length > 0) c.openSell.pop();
      }
      return;
    }

    if (!cfg.power && cfg.stopMode === 'SAFE') {
      c.pendingCount = 0;
      if (totalOpen > 0) {
        c.state = 'SAFE_STOP';
        c.stateLabel = 'MODE AMAN (KAWAL TP)';
        c.stateReason = `Mengawal ${totalOpen} posisi hingga TP/SL`;
        if (c.openBuy.length > 0) c.openBuy.pop();
        else if (c.openSell.length > 0) c.openSell.pop();
      } else {
        c.state = 'STANDBY';
        c.stateLabel = 'STANDBY (0 POSISI)';
        c.stateReason = 'Mode Aman: 0 posisi terbuka';
      }
      return;
    }

    c.state = 'RUNNING';
    c.stateLabel = 'ONLINE (AKTIF)';
    c.stateReason = `Berjalan normal (Simulasi ${c.symbol})`;

    if (c.activeModule === 'MOD_GRID_LIMIT') {
      const gl = cfg.params.MOD_GRID_LIMIT;
      c.pendingCount = gl.pendingLevels * 2;
      if (c.openBuy.length < 2 && Math.random() < 0.35) c.openBuy.push({ entry: c.bid, lot: gl.baseLot });
      else if (c.openBuy.length > 1 && Math.random() < 0.4) c.openBuy.pop();
      if (c.openSell.length < 2 && Math.random() < 0.3) c.openSell.push({ entry: ask, lot: gl.baseLot });
      else if (c.openSell.length > 1 && Math.random() < 0.4) c.openSell.pop();
    } else if (c.activeModule === 'MOD_GILINGAN_RECOVERY') {
      const gr = cfg.params.MOD_GILINGAN_RECOVERY;
      c.pendingCount = 0;
      if (c.openBuy.length === 0 && c.openSell.length === 0) {
        if (Math.random() < 0.5) c.openBuy.push({ entry: ask, lot: gr.baseLot });
        else c.openSell.push({ entry: c.bid, lot: gr.baseLot });
      } else if (c.openBuy.length > 0) {
        if (c.openBuy.length < gr.maxLayers && Math.random() < 0.3) c.openBuy.push({ entry: ask, lot: gr.baseLot });
        else if (Math.random() < 0.45) {
          const gain = gr.baseLot * c.valPerUnitLot * (gr.tpPips * c.pipScaleUSD);
          c.todayProfit += gain; sharedBalance += gain; c.openBuy = [];
        }
      } else if (c.openSell.length > 0) {
        if (c.openSell.length < gr.maxLayers && Math.random() < 0.3) c.openSell.push({ entry: c.bid, lot: gr.baseLot });
        else if (Math.random() < 0.45) {
          const gain = gr.baseLot * c.valPerUnitLot * (gr.tpPips * c.pipScaleUSD);
          c.todayProfit += gain; sharedBalance += gain; c.openSell = [];
        }
      }
    } else if (c.activeModule === 'MOD_PSAR_TREND') {
      const ps = cfg.params.MOD_PSAR_TREND;
      c.pendingCount = 0;
      if (c.openBuy.length === 0 && c.openSell.length === 0 && Math.random() < 0.45) {
        if (Math.random() < 0.5) c.openBuy.push({ entry: ask, lot: ps.baseLot });
        else c.openSell.push({ entry: c.bid, lot: ps.baseLot });
      } else if (Math.random() < 0.45) {
        c.openBuy = []; c.openSell = [];
      }
    } else {
      const ep = cfg.params.MOD_EMA_SCALPER;
      c.pendingCount = 0;
      if (c.openBuy.length === 0) c.openBuy.push({ entry: ask, lot: ep.baseLot });
      else if (Math.random() < 0.5) { c.openBuy = []; }
    }
  } catch (err) {
    console.error(`[SIM ${c.pairId}] Tidak bisa terhubung ke server:`, err.message);
  }
}

async function tickAll() {
  for (const c of charts) {
    await tickChart(c);
  }
}

console.log(`[SIM] Memulai simulator Multi-Pair MT5 EA v4.00 (XAUUSDm + BTCUSDm) ke ${SERVER_URL} setiap 2.5 detik...`);
tickAll();
setInterval(tickAll, 2500);
