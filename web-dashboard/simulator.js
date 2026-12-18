'use strict';

/**
 * Simulator EA MT5 untuk uji coba Web Dashboard ZS-X v3.40 (4 Modul Fokus):
 * - Modul 01: ZS-X EMA SCALPER (1 EMA + TP 2p + L3 TP 10p + TP +10000 / Cut -1000 / Cut Sisi -100)
 * - Modul 02: ZS-X GRID LIMIT SCALPER (Dual-Side Pending Limit + Auto-Trim + Hard SL + Cut Sisi + Basket TP)
 * - Modul 03: ZS-X PSAR TREND PRO (Parabolic SAR + Flip/Re-Entry + HTF + EMA 21 + Volume + PSAR Trail)
 * - Modul 04: ZS-X GILINGAN RECOVERY (RSI 3 [49/51] + Layer 0.55 USD + Cut Loss Reopen Lot Sama + TP/SL+ Post-Recovery)
 * Termasuk Auto Close All saat Target Profit Harian tercapai.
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

let activeModule = 'MOD_GRID_LIMIT';
let targetModule = 'MOD_GRID_LIMIT';
let balance = 40000.0;
let todayProfit = 342.5;
let bid = 3703.25;
let openBuy = [];
let openSell = [];
let pendingCount = 12;
let equityGuardTriggered = false;
let targetHitToday = false;
let targetHitValue = 0;
let lastAckCommandId = 0;

let state = 'RUNNING';
let stateLabel = 'ONLINE (AKTIF)';
let stateReason = 'Berjalan normal (Simulasi XAUUSDc)';

function modLabel(id) {
  if (id === 'MOD_EMA_SCALPER') return 'ZS-X EMA SCALPER';
  if (id === 'MOD_PSAR_TREND') return 'ZS-X PSAR TREND PRO';
  if (id === 'MOD_GILINGAN_RECOVERY') return 'ZS-X GILINGAN RECOVERY';
  return 'ZS-X GRID LIMIT SCALPER';
}

async function tick() {
  const delta = (Math.random() - 0.49) * 0.95;
  bid = Math.round((bid + delta) * 100) / 100;
  const ask = Math.round((bid + 0.20) * 100) / 100;

  let flt = 0;
  for (const p of openBuy) flt += (bid - p.entry) * (p.lot * 100);
  for (const p of openSell) flt += (p.entry - ask) * (p.lot * 100);

  const equity = balance + flt;
  const ddPct = flt < 0 ? (-flt / balance) * 100 : 0;

  const telemetry = {
    accountNumber: 50948217,
    accountCurrency: 'USC',
    symbol: 'XAUUSDc',
    bid,
    ask,
    spreadPoints: 200.0,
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
    trimProfitPool: 0,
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

    if (data.pendingCommand && data.pendingCommand.id > lastAckCommandId) {
      if (data.pendingCommand.type === 'CLOSE_ALL') {
        openBuy = [];
        openSell = [];
        pendingCount = 0;
        console.log('[SIM] CLOSE_ALL dieksekusi -> semua posisi & pending ditutup.');
      } else if (data.pendingCommand.type === 'RESET_GUARD') {
        equityGuardTriggered = false;
        console.log('[SIM] Equity Guard di-reset.');
      }
      lastAckCommandId = data.pendingCommand.id;
    }

    const totalOpen = openBuy.length + openSell.length;

    // 1. Equity Guard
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

    // 2. Daily Target -> Auto Close All Layer & Pending
    if (!cfg.dailyTarget.enabled || cfg.dailyTarget.targetUSC <= 0) {
      targetHitToday = false;
    } else {
      if (targetHitToday && cfg.dailyTarget.targetUSC > targetHitValue) {
        targetHitToday = false;
      }
      if (!targetHitToday && (todayProfit >= cfg.dailyTarget.targetUSC || todayProfit + flt >= cfg.dailyTarget.targetUSC)) {
        targetHitToday = true;
        targetHitValue = cfg.dailyTarget.targetUSC;
        balance += flt;
        todayProfit += flt;
        openBuy = [];
        openSell = [];
        pendingCount = 0;
        console.log(`[SIM] Target Harian ${cfg.dailyTarget.targetUSC} tercapai -> AUTO CLOSE ALL! Net: ${todayProfit.toFixed(2)}`);
      }
      if (targetHitToday) {
        openBuy = [];
        openSell = [];
        pendingCount = 0;
        state = 'TARGET_HIT';
        stateLabel = 'TARGET HARIAN TERCAPAI (CLOSE ALL)';
        stateReason = `Target ${cfg.dailyTarget.targetUSC} tercapai -> Semua layer ditutup (Net ${todayProfit.toFixed(2)})`;
        return;
      }
    }

    // 3. Kunci Penuh
    if (!cfg.power && cfg.stopMode === 'HARD_LOCK') {
      state = 'HARD_LOCK';
      stateLabel = 'KUNCI PENUH (LOCKED)';
      stateReason = 'System Core OFF (Kunci Penuh Instan)';
      pendingCount = 0;
      return;
    }

    // 4. Graceful Switch
    if (activeModule !== targetModule) {
      pendingCount = 0;
      const targetLabel = modLabel(targetModule);
      if (totalOpen === 0) {
        activeModule = targetModule;
        state = 'RUNNING';
        stateLabel = 'ONLINE (AKTIF)';
        stateReason = `Beralih ke ${targetLabel}`;
        console.log(`[SIM] Graceful Switch selesai -> ${targetLabel}`);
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

    // 5. Mode Aman
    if (!cfg.power && cfg.stopMode === 'SAFE') {
      pendingCount = 0;
      if (totalOpen > 0) {
        state = 'SAFE_STOP';
        stateLabel = 'MODE AMAN (KAWAL TP)';
        stateReason = `Mengawal ${totalOpen} posisi hingga TP/SL`;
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

    // 6. Mode Running Normal
    state = 'RUNNING';
    stateLabel = 'ONLINE (AKTIF)';
    stateReason = 'Berjalan normal (Simulasi XAUUSDc)';

    if (activeModule === 'MOD_EMA_SCALPER') {
      const ep = cfg.params.MOD_EMA_SCALPER;
      pendingCount = 0;
      const worstBuy = openBuy.reduce((m, p) => Math.min(m, (bid - p.entry) * (p.lot * 100)), 0);
      const worstSell = openSell.reduce((m, p) => Math.min(m, (p.entry - ask) * (p.lot * 100)), 0);
      if (ep.maxFloatingProfit > 0 && flt >= ep.maxFloatingProfit) {
        balance += flt; todayProfit += flt; openBuy = []; openSell = [];
      } else if (ep.maxFloatingLoss > 0 && flt <= -ep.maxFloatingLoss) {
        balance += flt; todayProfit += flt; openBuy = []; openSell = [];
      } else if (ep.maxSingleLoss > 0 && openSell.length > 0 && worstSell <= -ep.maxSingleLoss) {
        const sellPl = openSell.reduce((s, p) => s + (p.entry - ask) * (p.lot * 100), 0);
        balance += sellPl; todayProfit += sellPl; openSell = [];
      } else if (ep.maxSingleLoss > 0 && openBuy.length > 0 && worstBuy <= -ep.maxSingleLoss) {
        const buyPl = openBuy.reduce((s, p) => s + (bid - p.entry) * (p.lot * 100), 0);
        balance += buyPl; todayProfit += buyPl; openBuy = [];
      } else if (openBuy.length === 0) {
        openBuy.push({ entry: ask, lot: ep.baseLot });
      } else if (Math.random() < 0.55) {
        const gain = Number((ep.baseLot * 100 * (ep.tpPips * 0.1)).toFixed(2));
        todayProfit += gain; balance += gain;
        openBuy.pop();
        openBuy.push({ entry: ask, lot: ep.baseLot });
      }
    } else if (activeModule === 'MOD_GRID_LIMIT') {
      const gl = cfg.params.MOD_GRID_LIMIT;
      pendingCount = gl.pendingLevels * 2;
      const buyPl = openBuy.reduce((s, p) => s + (bid - p.entry) * (p.lot * 100), 0);
      const sellPl = openSell.reduce((s, p) => s + (p.entry - ask) * (p.lot * 100), 0);
      if (gl.sideCutLossUSC > 0 && openBuy.length > 0 && buyPl <= -gl.sideCutLossUSC) {
        balance += buyPl; todayProfit += buyPl; openBuy = [];
      } else if (gl.sideBasketTpUSC > 0 && openBuy.length >= 2 && buyPl >= gl.sideBasketTpUSC) {
        balance += buyPl; todayProfit += buyPl; openBuy = [];
      } else if (openBuy.length < 3 && Math.random() < 0.35) {
        openBuy.push({ entry: bid + 0.5, lot: gl.baseLot });
      } else if (openBuy.length > 1 && Math.random() < 0.4) {
        openBuy.pop();
      }
      if (gl.sideCutLossUSC > 0 && openSell.length > 0 && sellPl <= -gl.sideCutLossUSC) {
        balance += sellPl; todayProfit += sellPl; openSell = [];
      } else if (gl.sideBasketTpUSC > 0 && openSell.length >= 2 && sellPl >= gl.sideBasketTpUSC) {
        balance += sellPl; todayProfit += sellPl; openSell = [];
      } else if (openSell.length < 2 && Math.random() < 0.3) {
        openSell.push({ entry: ask - 0.4, lot: gl.baseLot });
      } else if (openSell.length > 1 && Math.random() < 0.4) {
        openSell.pop();
      }
      if (Math.random() < 0.45) {
        const gain = Number((gl.baseLot * 100 * gl.takeProfitUSD).toFixed(2));
        todayProfit += gain;
        balance += gain;
      }
    } else if (activeModule === 'MOD_PSAR_TREND') {
      const ps = cfg.params.MOD_PSAR_TREND;
      pendingCount = 0;
      if (openBuy.length === 0 && openSell.length === 0 && Math.random() < 0.45) {
        if (Math.random() < 0.52) openBuy.push({ entry: ask, lot: ps.baseLot });
        else openSell.push({ entry: bid, lot: ps.baseLot });
      } else if (openBuy.length > 0 && Math.random() < 0.5) {
        const tp = ps.tpPips > 0 ? ps.tpPips : 25;
        const sl = ps.slPips > 0 ? ps.slPips : 15;
        const pnl = Math.random() < 0.68 ? ps.baseLot * 100 * (tp * 0.1) : -ps.baseLot * 100 * (sl * 0.1);
        todayProfit += pnl;
        balance += pnl;
        openBuy = [];
      } else if (openSell.length > 0 && Math.random() < 0.5) {
        const tp = ps.tpPips > 0 ? ps.tpPips : 25;
        const sl = ps.slPips > 0 ? ps.slPips : 15;
        const pnl = Math.random() < 0.68 ? ps.baseLot * 100 * (tp * 0.1) : -ps.baseLot * 100 * (sl * 0.1);
        todayProfit += pnl;
        balance += pnl;
        openSell = [];
      }
    } else if (activeModule === 'MOD_GILINGAN_RECOVERY') {
      const gr = cfg.params.MOD_GILINGAN_RECOVERY;
      pendingCount = 0;
      if (openBuy.length === 0 && openSell.length === 0) {
        if (Math.random() < 0.5) openBuy.push({ entry: ask, lot: gr.baseLot });
        else openSell.push({ entry: bid, lot: gr.baseLot });
      } else if (openBuy.length > 0) {
        if (openBuy.length < gr.maxLayers && Math.random() < 0.35) {
          const lastL = openBuy[openBuy.length - 1].lot;
          const nextL = Math.min(gr.maxLot, Number((lastL * gr.lotMultiplier).toFixed(2)));
          openBuy.push({ entry: ask, lot: nextL });
        } else if (Math.random() < 0.45) {
          const totalLot = openBuy.reduce((s, p) => s + p.lot, 0);
          const tp = gr.tpPips > 0 ? gr.tpPips : 10;
          const gain = totalLot * 100 * (tp * 0.1);
          todayProfit += gain;
          balance += gain;
          openBuy = [];
        }
      } else if (openSell.length > 0) {
        if (openSell.length < gr.maxLayers && Math.random() < 0.35) {
          const lastL = openSell[openSell.length - 1].lot;
          const nextL = Math.min(gr.maxLot, Number((lastL * gr.lotMultiplier).toFixed(2)));
          openSell.push({ entry: bid, lot: nextL });
        } else if (Math.random() < 0.45) {
          const totalLot = openSell.reduce((s, p) => s + p.lot, 0);
          const tp = gr.tpPips > 0 ? gr.tpPips : 10;
          const gain = totalLot * 100 * (tp * 0.1);
          todayProfit += gain;
          balance += gain;
          openSell = [];
        }
      }
    }
  } catch (err) {
    console.error('[SIM] Tidak bisa terhubung ke server:', err.message);
  }
}

console.log(`[SIM] Memulai simulator MT5 EA v3.40 (4 Modul Fokus) ke ${SERVER_URL} setiap 2.5 detik...`);
tick();
setInterval(tick, 2500);
