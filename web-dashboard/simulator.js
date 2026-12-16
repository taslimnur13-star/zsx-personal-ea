'use strict';

/**
 * Simulator EA MT5 untuk uji coba Web Dashboard ZS-X secara live
 * sebelum menghubungkan terminal MT5 asli di VPS.
 *
 * Jalankan: node simulator.js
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

let activeModule = 'MOD_GRID_SCALPER';
let targetModule = 'MOD_GRID_SCALPER';
let balance = 40000.0;
let todayProfit = 342.5;
let bid = 3703.25;
let openBuy = [
  { entry: 3705.25, lot: 0.03 },
  { entry: 3704.25, lot: 0.03 }
];
let openSell = [
  { entry: 3702.75, lot: 0.03 }
];
let pendingCount = 12;
let trimProfitPool = 9.4;
let equityGuardTriggered = false;
let lastAckCommandId = 0;

let state = 'RUNNING';
let stateLabel = 'ONLINE (AKTIF)';
let stateReason = 'Berjalan normal (Simulasi XAUUSDT)';

async function tick() {
  // Simulasi pergerakan harga Gold
  const delta = (Math.random() - 0.49) * 0.85;
  bid = Math.round((bid + delta) * 100) / 100;
  const ask = Math.round((bid + 0.22) * 100) / 100;

  // Hitung floating posisi terbuka (0.01 lot = 1 USC per 1 USD)
  let flt = 0;
  for (const p of openBuy) flt += (bid - p.entry) * (p.lot * 100);
  for (const p of openSell) flt += (p.entry - ask) * (p.lot * 100);

  const equity = balance + flt;
  const ddPct = flt < 0 ? (-flt / balance) * 100 : 0;

  const telemetry = {
    accountNumber: 50948217,
    accountCurrency: 'USC',
    symbol: 'XAUUSDT',
    bid,
    ask,
    spreadPoints: 22.0,
    balance: Number(balance.toFixed(2)),
    equity: Number(equity.toFixed(2)),
    freeMargin: Number((equity * 0.94).toFixed(2)),
    floatingPL: Number(flt.toFixed(2)),
    drawdownPct: Number(ddPct.toFixed(2)),
    todayProfit: Number(todayProfit.toFixed(2)),
    openBuyCount: openBuy.length,
    openSellCount: openSell.length,
    pendingCount,
    openBuyLots: Number(openBuy.reduce((a, b) => a + b.lot, 0).toFixed(2)),
    openSellLots: Number(openSell.reduce((a, b) => a + b.lot, 0).toFixed(2)),
    trimProfitPool: Number(trimProfitPool.toFixed(2)),
    activeModule,
    targetModule,
    state,
    stateLabel,
    stateReason,
    equityGuardTriggered,
    lastAckCommandId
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
      console.error(`[SIM] Sync HTTP ${res.status}`);
      return;
    }
    const data = await res.json();
    const cfg = data.config;
    targetModule = cfg.targetModule;

    // Eksekusi pendingCommand jika ada
    if (data.pendingCommand && data.pendingCommand.id > lastAckCommandId) {
      if (data.pendingCommand.type === 'CLOSE_ALL') {
        openBuy = [];
        openSell = [];
        pendingCount = 0;
        trimProfitPool = 0;
        console.log('[SIM] CLOSE_ALL dieksekusi -> semua posisi & pending ditutup.');
      } else if (data.pendingCommand.type === 'RESET_GUARD') {
        equityGuardTriggered = false;
        console.log('[SIM] Equity Guard di-reset.');
      }
      lastAckCommandId = data.pendingCommand.id;
    }

    const totalOpen = openBuy.length + openSell.length;

    // State Machine simulasi sesuai ZSX_MasterEA.mq5
    if (cfg.equityGuard.enabled && ddPct >= cfg.equityGuard.maxDDPct) {
      equityGuardTriggered = true;
      pendingCount = 0;
      if (cfg.equityGuard.action === 'CLOSE_AND_LOCK') {
        openBuy = [];
        openSell = [];
      }
    }

    if (equityGuardTriggered) {
      state = 'EQUITY_GUARD';
      stateLabel = 'EQUITY GUARD AKTIF';
      stateReason = `Max DD ${cfg.equityGuard.maxDDPct}% tercapai`;
      pendingCount = 0;
      return;
    }

    if (!cfg.power && cfg.stopMode === 'HARD_LOCK') {
      state = 'HARD_LOCK';
      stateLabel = 'KUNCI PENUH (LOCKED)';
      stateReason = 'System Core OFF (Kunci Penuh Instan)';
      pendingCount = 0;
      return;
    }

    // Graceful Switch (atau Instant Takeover khusus ke MOD_RECOVERY_HEDGE)
    if (activeModule !== targetModule) {
      pendingCount = 0;
      const LABELS = {
        MOD_GRID_SCALPER: 'ZS-X GRID SCALPER',
        MOD_RSI_AVERAGING: 'ZS-X RSI AVERAGING',
        MOD_TREND_BREAKOUT: 'ZS-X TREND BREAKOUT',
        MOD_RECOVERY_HEDGE: 'ZS-X RECOVERY HEDGE',
        MOD_FOUR_PART_BOX: 'ZS-X 4-PART BOX'
      };
      const targetLabel = LABELS[targetModule] || targetModule;
      const instantTakeover = targetModule === 'MOD_RECOVERY_HEDGE';
      if (totalOpen === 0 || instantTakeover) {
        activeModule = targetModule;
        if (totalOpen === 0) trimProfitPool = 0;
        state = 'RUNNING';
        stateLabel = 'ONLINE (AKTIF)';
        stateReason = `${instantTakeover ? 'Instant Takeover' : 'Beralih'} ke ${targetLabel}`;
        console.log(`[SIM] Switch selesai -> ${targetLabel}`);
      } else {
        state = 'SWITCHING';
        stateLabel = 'GRACEFUL SWITCH';
        stateReason = `Kawal ${totalOpen} posisi sebelum ganti ke ${targetLabel}`;
        if (openBuy.length > 0) {
          openBuy.pop();
          todayProfit += 3.0;
          balance += 3.0;
        } else if (openSell.length > 0) {
          openSell.pop();
          todayProfit += 3.0;
          balance += 3.0;
        }
      }
      return;
    }

    // Daily Target Hit
    if (cfg.dailyTarget.enabled && todayProfit >= cfg.dailyTarget.targetUSC) {
      pendingCount = 0;
      state = 'TARGET_HIT';
      stateLabel = 'TARGET HARIAN TERCAPAI';
      stateReason = `Target ${cfg.dailyTarget.targetUSC} USC tercapai (${todayProfit.toFixed(2)} USC)`;
      if (openBuy.length > 0) openBuy.pop();
      else if (openSell.length > 0) openSell.pop();
      return;
    }

    // Mode Aman Manual
    if (!cfg.power && cfg.stopMode === 'SAFE') {
      pendingCount = 0;
      if (totalOpen > 0) {
        state = 'SAFE_STOP';
        stateLabel = 'MODE AMAN (KAWAL TP)';
        stateReason = `Mengawal ${totalOpen} posisi hingga TP`;
        if (openBuy.length > 0) {
          openBuy.pop();
          todayProfit += 3.0;
          balance += 3.0;
        } else if (openSell.length > 0) {
          openSell.pop();
          todayProfit += 3.0;
          balance += 3.0;
        }
      } else {
        state = 'STANDBY';
        stateLabel = 'STANDBY (0 POSISI)';
        stateReason = 'Mode Aman: 0 posisi terbuka';
      }
      return;
    }

    // Mode Running Normal
    state = 'RUNNING';
    stateLabel = 'ONLINE (AKTIF)';
    stateReason = 'Berjalan normal (Simulasi XAUUSDT)';

    if (activeModule === 'MOD_GRID_SCALPER') {
      const gp = cfg.params.MOD_GRID_SCALPER;
      pendingCount = gp.pendingLevels * 2;
      if (Math.random() < 0.45) {
        const profitGain = Number((gp.baseLot * 100 * gp.takeProfitUSD).toFixed(2));
        todayProfit += profitGain;
        balance += profitGain;
        if (totalOpen > 0) trimProfitPool += profitGain;
      }
      if (openBuy.length < 3 && Math.random() < 0.35) {
        openBuy.push({ entry: bid + 0.5, lot: gp.baseLot });
      } else if (openBuy.length > 1 && Math.random() < 0.4) {
        openBuy.pop();
      }
      if (openSell.length < 2 && Math.random() < 0.3) {
        openSell.push({ entry: ask - 0.4, lot: gp.baseLot });
      } else if (openSell.length > 1 && Math.random() < 0.4) {
        openSell.pop();
      }
    } else if (activeModule === 'MOD_RSI_AVERAGING') {
      const rp = cfg.params.MOD_RSI_AVERAGING;
      pendingCount = 0;
      if (openBuy.length === 0 && Math.random() < 0.35) {
        openBuy.push({ entry: ask, lot: rp.baseLot });
      } else if (openBuy.length > 0 && Math.random() < 0.45) {
        const gain = Number((rp.baseLot * 100 * rp.basketTpUSD * openBuy.length).toFixed(2));
        todayProfit += gain;
        balance += gain;
        openBuy = [];
      }
    } else if (activeModule === 'MOD_TREND_BREAKOUT') {
      const tp = cfg.params.MOD_TREND_BREAKOUT;
      pendingCount = 0;
      if (openBuy.length + openSell.length === 0 && Math.random() < 0.3) {
        openBuy.push({ entry: ask, lot: tp.baseLot });
      } else if (openBuy.length > 0 && Math.random() < 0.4) {
        const gain = Number((tp.baseLot * 100 * tp.minSlUSD * 1.5).toFixed(2));
        todayProfit += gain;
        balance += gain;
        openBuy = [];
      }
    } else if (activeModule === 'MOD_RECOVERY_HEDGE') {
      pendingCount = 0;
      if (totalOpen === 0) {
        stateReason = 'Recovery Standby (0 posisi terbuka)';
      } else {
        stateReason = `Recovery aktif mengawal ${totalOpen} posisi (Trim Pool ${trimProfitPool.toFixed(1)} USC)`;
        if (openBuy.length > 0 && Math.random() < 0.4) {
          openBuy.pop();
          todayProfit += 4.5;
          balance += 4.5;
        } else if (openSell.length > 0 && Math.random() < 0.4) {
          openSell.pop();
          todayProfit += 4.5;
          balance += 4.5;
        }
      }
    } else if (activeModule === 'MOD_FOUR_PART_BOX') {
      const fp = cfg.params.MOD_FOUR_PART_BOX;
      pendingCount = 0;
      stateReason = `Box 3707.67/3670.64 | Dom M:60% (H:64.2 vs M:96.9) | Bag.1 (${fp.entryStartTime}-${fp.entryEndTime})`;
      if (openSell.length === 0 && openBuy.length === 0 && Math.random() < 0.4) {
        openSell.push({ entry: bid, lot: fp.baseLot });
      } else if (openSell.length > 0 && Math.random() < 0.45) {
        const gain = Number((fp.baseLot * 100 * 3.5).toFixed(2));
        todayProfit += gain;
        balance += gain;
        openSell = [];
      }
    }
  } catch (err) {
    console.error('[SIM] Tidak bisa terhubung ke server:', err.message);
  }
}

console.log(`[SIM] Memulai simulator MT5 EA ke ${SERVER_URL} setiap 2.5 detik...`);
tick();
setInterval(tick, 2500);
