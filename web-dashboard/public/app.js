'use strict';

let currentState = null;
let pollTimer = null;
let activePairId = (localStorage.getItem('zsx_active_pair') === 'BTCUSD') ? 'BTCUSD' : 'XAUUSD';
let fetchSeq = 0;

const $ = (id) => document.getElementById(id);

function showToast(message, type = 'info') {
  const c = $('toast-container');
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.textContent = message;
  c.appendChild(el);
  setTimeout(() => el.remove(), 3200);
}

function getCurrencyInfo(rawCur) {
  const code = String(rawCur || '').trim().toUpperCase();
  if (code === 'IDR') {
    return { code: 'IDR', label: 'AKUN IDR', cls: 'idr', decimals: 0 };
  }
  if (code === 'USC' || code === 'CENT' || code === 'EUZ' || code === 'EUC') {
    return { code: code || 'USC', label: 'AKUN CENT (USC)', cls: 'cent', decimals: 2 };
  }
  if (code === 'USD' || code === 'EUR' || code === 'GBP') {
    return { code, label: `AKUN ${code}`, cls: 'usd', decimals: 2 };
  }
  if (code) {
    return { code, label: `AKUN ${code}`, cls: 'usd', decimals: 2 };
  }
  return { code: '--', label: 'AKUN --', cls: 'unknown', decimals: 2 };
}

function fmtMoney(val, dec = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '--';
  return n.toLocaleString('id-ID', { minimumFractionDigits: dec, maximumFractionDigits: dec });
}

function fmtSignedMoney(val, dec = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return dec === 0 ? '0' : '0,00';
  return `${n > 0 ? '+' : ''}${n.toLocaleString('id-ID', { minimumFractionDigits: dec, maximumFractionDigits: dec })}`;
}

function fmt(val, dec = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '--';
  return n.toFixed(dec);
}

function parseNum(val, fallback = 0) {
  const n = Number(String(val ?? '').trim().replace(',', '.'));
  return Number.isFinite(n) ? n : fallback;
}

async function apiFetch(url, options = {}) {
  const res = await fetch(url, {
    credentials: 'same-origin',
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401 && !url.includes('/api/auth/login')) {
    showLoginView();
    throw new Error('Sesi berakhir, silakan login ulang.');
  }
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
  return data;
}

function showLoginView() {
  if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  $('app-view').classList.add('hidden');
  $('login-view').classList.remove('hidden');
}

function showAppView() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  fetchState();
  if (!pollTimer) pollTimer = setInterval(fetchState, 2500);
}

function switchPair(pairId) {
  const next = pairId === 'BTCUSD' ? 'BTCUSD' : 'XAUUSD';
  if (next === activePairId) return;
  activePairId = next;
  try { localStorage.setItem('zsx_active_pair', next); } catch {}
  fetchState();
}

async function fetchState() {
  const reqId = ++fetchSeq;
  const reqPair = activePairId;
  try {
    const data = await apiFetch(`/api/state?pair=${encodeURIComponent(reqPair)}`);
    if (reqId !== fetchSeq || reqPair !== activePairId) return;
    currentState = data;
    renderDashboard(data);
  } catch {}
}

async function patchConfig(patch, msg) {
  const reqPair = activePairId;
  try {
    const data = await apiFetch(`/api/config?pair=${encodeURIComponent(reqPair)}`, {
      method: 'PATCH',
      body: JSON.stringify({ pairId: reqPair, ...patch })
    });
    if (reqPair === activePairId) {
      currentState = { ...currentState, ...data };
      renderDashboard(currentState);
    }
    if (msg) showToast(msg, 'success');
  } catch (err) {
    showToast(err.message, 'danger');
  }
}

async function sendCommand(type) {
  const reqPair = activePairId;
  try {
    const data = await apiFetch(`/api/command?pair=${encodeURIComponent(reqPair)}`, {
      method: 'POST',
      body: JSON.stringify({ pairId: reqPair, type })
    });
    if (reqPair === activePairId) {
      currentState = { ...currentState, ...data };
      renderDashboard(currentState);
    }
    showToast(
      type === 'CLOSE_ALL'
        ? `[${reqPair}] Perintah TUTUP SEMUA dikirim ke MT5.`
        : `[${reqPair}] Perintah RESET PROTEKSI dikirim ke MT5.`,
      type === 'CLOSE_ALL' ? 'warn' : 'success'
    );
  } catch (err) {
    showToast(err.message, 'danger');
  }
}

function renderEquityCurve(points) {
  const line = $('equity-line');
  const fill = $('equity-fill');
  if (!line || !fill) return;
  const arr = Array.isArray(points) && points.length >= 2 ? points : [100, 100];
  const min = Math.min(...arr);
  const max = Math.max(...arr);
  const span = Math.max(1e-6, max - min);
  const w = 180;
  const h = 52;
  const coords = arr.map((v, i) => {
    const x = (i / (arr.length - 1)) * w;
    const y = h - 4 - ((v - min) / span) * (h - 10);
    return `${x.toFixed(1)},${y.toFixed(1)}`;
  });
  const d = `M ${coords.join(' L ')}`;
  line.setAttribute('d', d);
  fill.setAttribute('d', `${d} L ${w},${h} L 0,${h} Z`);
}

function renderDdBars(ddPct, maxDD, enabled) {
  const wrap = $('dd-bars');
  if (!wrap) return;
  const total = 12;
  const cap = enabled && maxDD > 0 ? maxDD : 25;
  const filled = Math.min(total, Math.round((Math.max(0, ddPct) / cap) * total));
  let html = '';
  for (let i = 0; i < total; i++) {
    let cls = 'dd-seg';
    if (i < filled) {
      cls += (ddPct >= cap * 0.8) ? ' danger' : (ddPct >= cap * 0.5 ? ' warn' : ' on');
    }
    html += `<span class="${cls}"></span>`;
  }
  wrap.innerHTML = html;
}

function renderSessionBars(sched) {
  const wrap = $('session-bars');
  if (!wrap) return;
  const offset = Number.isFinite(Number(sched?.utcOffsetHours)) ? Number(sched.utcOffsetHours) : 7;
  const localNow = new Date(Date.now() + offset * 3600 * 1000);
  const nowHour = localNow.getUTCHours();
  const tzLabel = offset === 7 ? 'WIB' : (offset === 8 ? 'WITA' : (offset === 9 ? 'WIT' : `UTC+${offset}`));
  $('session-title').textContent = `SESI · 24 JAM · ${tzLabel}`;

  const sH = parseInt(String(sched?.startTime || '07:00').split(':')[0], 10);
  const eH = parseInt(String(sched?.endTime || '19:00').split(':')[0], 10);
  let html = '';
  for (let h = 0; h < 24; h++) {
    let active = true;
    if (sched?.enabled) {
      active = sH <= eH ? (h >= sH && h < eH) : (h >= sH || h < eH);
    }
    const cls = h === nowHour ? 'sess-seg now' : (active ? 'sess-seg active' : 'sess-seg');
    html += `<span class="${cls}"></span>`;
  }
  wrap.innerHTML = html;
}

function renderDashboard(data) {
  const { pairId = activePairId, config: cfg, telemetry: tel, equityCurve, eaOnline, eaLastSeenSec } = data;
  const activeMod = tel?.activeModule || cfg.targetModule;
  const cur = getCurrencyInfo(tel?.accountCurrency);

  // Header, Badge Akun (IDR / CENT), & Pill Pair
  const badgeEl = $('acct-type-badge');
  if (badgeEl) {
    badgeEl.textContent = cur.label;
    badgeEl.className = `acct-badge ${cur.cls}`;
  }
  $('hdr-pair-label').textContent = `BY ZS-X · ${tel?.symbol || pairId}`;
  $('pill-xau').classList.toggle('active', pairId === 'XAUUSD');
  $('pill-btc').classList.toggle('active', pairId === 'BTCUSD');

  // Unit mata uang di setiap kolom
  $('lbl-today-pl').textContent = cur.code !== '--' ? `PROFIT HARI INI (${cur.code})` : 'PROFIT HARI INI';
  $('lbl-all-pl').textContent = cur.code !== '--' ? `TOTAL PROFIT (${cur.code})` : 'TOTAL PROFIT';
  if ($('unit-balance')) $('unit-balance').textContent = cur.code;
  if ($('unit-equity')) $('unit-equity').textContent = cur.code;
  if ($('unit-floating')) $('unit-floating').textContent = cur.code;

  // Tombol Status
  const stBtn = $('status-toggle-btn');
  const guardOn = Boolean(tel?.equityGuardTriggered || tel?.state === 'EQUITY_GUARD');
  stBtn.className = 'status-badge';
  if (guardOn) { stBtn.textContent = 'TERKUNCI'; stBtn.classList.add('locked'); }
  else if (!cfg.power) {
    stBtn.textContent = cfg.stopMode === 'HARD_LOCK' ? 'TERKUNCI' : 'MODE AMAN';
    stBtn.classList.add(cfg.stopMode === 'HARD_LOCK' ? 'locked' : 'paused');
  } else if (!eaOnline) {
    stBtn.textContent = 'MENUNGGU';
    stBtn.classList.add('offline');
  } else {
    stBtn.textContent = 'BERJALAN';
    stBtn.classList.add('running');
  }

  // Peringatan Proteksi Risiko
  $('guard-alert').classList.toggle('hidden', !guardOn);
  if (guardOn) $('guard-alert-reason').textContent = tel?.stateReason || 'Batas drawdown tercapai.';

  // Spread & Banner Diagnostik
  const spNow = tel ? Number(tel.spreadPoints || 0) : 0;
  const spMax = Number(cfg.maxSpreadPoints || 0);
  const spBlocked = Boolean(tel && spMax > 0 && spNow > spMax);
  const spEl = $('val-spread');
  if (spEl) {
    spEl.textContent = tel ? `${spNow.toFixed(0)} / ${spMax > 0 ? spMax.toFixed(0) : 'OFF'} pts` : '-- pts';
    spEl.className = `kv-val ${spBlocked ? 'coral' : ''}`;
  }
  const diagEl = $('diag-banner');
  const diagTxt = $('diag-banner-text');
  if (diagEl && diagTxt) {
    const oldEa = Boolean(eaOnline && tel && !tel.startDate);
    if (spBlocked) {
      diagEl.className = 'diag-banner danger';
      diagTxt.textContent = `SPREAD TINGGI (${spNow.toFixed(0)} > ${spMax.toFixed(0)}) — ORDER DITAHAN!`;
    } else if (oldEa) {
      diagEl.className = 'diag-banner';
      diagTxt.textContent = 'MT5 MASIH EA LAMA — UPDATE & F7 COMPILE V6.00';
    } else if (cfg.targetModule !== activeMod) {
      diagEl.className = 'diag-banner';
      const targetName = cfg.targetModule === 'MOD_STOP_BREAKOUT' ? 'BUY/SELL STOP'
        : (cfg.targetModule === 'MOD_LIMIT_BOUNCE' ? 'BUY/SELL LIMIT'
          : (cfg.targetModule === 'MOD_RSI_99_9' ? 'RSI 99-9'
            : (cfg.targetModule === 'MOD_OB_STAR' ? 'OB STAR (SMC)'
              : (cfg.targetModule === 'MOD_RSI_ZONE' ? 'RSI ZONE 15/85'
                : (cfg.targetModule === 'MOD_MACD_ZONE' ? 'MACD 5/10/85/90' : 'GILINGAN RECOVERY')))));
      diagTxt.textContent = `MENUNGGU PINDAH KE ${targetName}`;
    } else {
      diagEl.className = 'diag-banner hidden';
    }
  }

  // Profit Hari Ini & Grafik Ekuitas
  const todayPL = tel ? Number(tel.todayProfit || 0) : 0;
  const bal = tel ? Number(tel.balance || 0) : 0;
  const startBal = tel && tel.startBalance > 0 ? Number(tel.startBalance) : (bal || 1);
  const todayPct = startBal > 0 ? (todayPL / startBal) * 100 : 0;
  const plEl = $('val-today-pl');
  const pctEl = $('val-today-pct');
  plEl.textContent = fmtSignedMoney(todayPL, cur.decimals);
  plEl.className = `big-num ${todayPL > 0 ? 'pos' : (todayPL < 0 ? 'neg' : 'neutral')}`;
  pctEl.textContent = `${todayPct > 0 ? '+' : ''}${todayPct.toFixed(2)}%`;
  pctEl.className = `sub-num ${todayPct > 0 ? 'pos' : (todayPct < 0 ? 'neg' : 'neutral')}`;
  renderEquityCurve(equityCurve);

  // Saldo / Ekuitas / Floating
  $('val-balance').textContent = tel ? fmtMoney(tel.balance, cur.decimals) : '--';
  $('val-equity').textContent = tel ? fmtMoney(tel.equity, cur.decimals) : '--';
  const flt = tel ? Number(tel.floatingPL || 0) : 0;
  const fltEl = $('val-floating');
  fltEl.textContent = fmtSignedMoney(flt, cur.decimals);
  fltEl.className = `med-num ${flt > 0 ? 'pos' : (flt < 0 ? 'neg' : 'neutral')}`;

  // Proteksi Risiko
  const dd = tel ? Number(tel.drawdownPct || 0) : 0;
  const maxDD = Number(cfg.equityGuard?.maxDDPct || 25);
  const egOn = Boolean(cfg.equityGuard?.enabled);
  $('val-dd-text').textContent = `${dd.toFixed(1)}% / ${egOn ? `${maxDD}%` : 'NONAKTIF'}`;
  renderDdBars(dd, maxDD, egOn);
  const peakDD = Math.max(dd, Number(data.todayMaxDrawdownPct || 0));
  const peakLoss = Number(data.todayMaxFloatingLoss || 0);
  const peakEl = $('val-dd-peak');
  if (peakEl) {
    const lossStr = peakLoss < 0 ? ` (${fmtSignedMoney(peakLoss, cur.decimals)} ${cur.code})` : '';
    peakEl.textContent = `${peakDD.toFixed(1)}%${lossStr}`;
    peakEl.className = `kv-val ${peakDD >= maxDD * 0.8 ? 'coral' : (peakDD > 0 ? 'mint' : '')}`;
    if (peakDD > 0 && peakDD < maxDD * 0.8) peakEl.style.color = 'var(--amber)';
    else peakEl.style.color = '';
  }
  const obCfg = cfg.params.MOD_OB_STAR || {};
  const znCfg = cfg.params.MOD_RSI_ZONE || {};
  const mcCfg = cfg.params.MOD_MACD_ZONE || {};
  const lotLabel = activeMod === 'MOD_STOP_BREAKOUT'
    ? `Tetap · ${fmt(cfg.params.MOD_STOP_BREAKOUT.lotSize, 2)} lot`
    : (activeMod === 'MOD_LIMIT_BOUNCE'
      ? `Limit · ${fmt(cfg.params.MOD_LIMIT_BOUNCE.lotSize, 2)} lot`
      : (activeMod === 'MOD_RSI_99_9'
        ? `RSI99-9 · ${fmt(cfg.params.MOD_RSI_99_9.baseLot, 2)} lot`
        : (activeMod === 'MOD_OB_STAR'
          ? (Number(obCfg.fixedLot || 0) > 0 ? `OB · ${fmt(obCfg.fixedLot, 2)} lot` : `OB · Risk ${fmt(obCfg.riskPct ?? 1, 1)}%`)
          : (activeMod === 'MOD_RSI_ZONE'
            ? `Zone · ${fmt(znCfg.baseLot ?? 0.01, 2)} lot`
            : (activeMod === 'MOD_MACD_ZONE'
              ? `MACD · ${fmt(mcCfg.baseLot ?? 0.01, 2)} lot`
              : `Bagi · ${fmt(cfg.params.MOD_GILINGAN_RECOVERY.baseLot, 2)} lot`)))));
  $('val-risk-trade').textContent = lotLabel;

  // Total Profit
  const allPL = tel ? Number(tel.allTimeProfit || 0) : 0;
  const allPct = startBal > 0 ? (allPL / startBal) * 100 : 0;
  const allTrades = tel ? Number(tel.allTimeTrades || 0) : 0;
  const allWins = tel ? Number(tel.allTimeWins || 0) : 0;
  const allWR = allTrades > 0 ? Math.round((allWins / allTrades) * 100) : 0;
  const allEl = $('val-all-pl');
  const allPctEl = $('val-all-pct');
  allEl.textContent = fmtSignedMoney(allPL, cur.decimals);
  allEl.className = `big-num ${allPL > 0 ? 'pos' : (allPL < 0 ? 'neg' : 'neutral')}`;
  allPctEl.textContent = `${allPct > 0 ? '+' : ''}${allPct.toFixed(2)}% dari saldo awal`;
  allPctEl.className = `sub-num ${allPct > 0 ? 'pos' : (allPct < 0 ? 'neg' : 'neutral')}`;
  $('val-all-meta').textContent = `Sejak ${tel?.startDate || '--'} · ${allTrades} order · menang ${allWR}%`;

  // Sesi 24 Jam
  renderSessionBars(cfg.schedule);

  // Mesin Order
  const isStopMod = activeMod === 'MOD_STOP_BREAKOUT';
  const isLimitMod = activeMod === 'MOD_LIMIT_BOUNCE';
  const isR9Mod = activeMod === 'MOD_RSI_99_9';
  const isObMod = activeMod === 'MOD_OB_STAR';
  const isZnMod = activeMod === 'MOD_RSI_ZONE';
  const isMcMod = activeMod === 'MOD_MACD_ZONE';
  $('engine-title').textContent = isStopMod
    ? 'MESIN ORDER · STOP GRID'
    : (isLimitMod ? 'MESIN ORDER · BUY/SELL LIMIT'
      : (isR9Mod ? 'MESIN ORDER · RSI 99-9'
        : (isObMod ? 'MESIN ORDER · OB STAR (SMC)'
          : (isZnMod ? 'MESIN ORDER · RSI ZONE 15/85'
            : (isMcMod ? 'MESIN ORDER · MACD 5/10/85/90' : 'MESIN ORDER · GILINGAN SPLIT')))));
  $('pending-grid').classList.toggle('hidden', !isStopMod && !isLimitMod && !isObMod && !isMcMod);
  if (isStopMod || isLimitMod || isObMod || isMcMod) {
    if ($('lbl-pending-buy')) $('lbl-pending-buy').textContent = (isLimitMod || isObMod || isMcMod) ? 'BUY LIMIT' : 'BUY STOP';
    if ($('lbl-pending-sell')) $('lbl-pending-sell').textContent = (isLimitMod || isObMod || isMcMod) ? 'SELL LIMIT' : 'SELL STOP';
    const bp = Number((isLimitMod || isObMod || isMcMod) ? (tel?.buyLimitPrice || 0) : (tel?.buyStopPrice || 0));
    const sp = Number((isLimitMod || isObMod || isMcMod) ? (tel?.sellLimitPrice || 0) : (tel?.sellStopPrice || 0));
    const bsEl = $('val-buy-stop');
    const ssEl = $('val-sell-stop');
    bsEl.textContent = bp > 0 ? fmt(bp, 2) : '-';
    bsEl.className = `pending-price ${bp > 0 ? 'armed' : ''}`;
    ssEl.textContent = sp > 0 ? fmt(sp, 2) : '-';
    ssEl.className = `pending-price ${sp > 0 ? 'armed' : ''}`;
  }

  const posWrap = $('active-pos-list');
  const posArr = Array.isArray(tel?.activePositions) ? tel.activePositions : [];
  if (posArr.length === 0) {
    posWrap.innerHTML = `<div class="pos-strip empty"><span>TIDAK ADA POSISI AKTIF</span><span>${cur.decimals === 0 ? '0' : '0,00'} ${cur.code !== '--' ? cur.code : ''}</span></div>`;
  } else {
    posWrap.innerHTML = posArr.map((p) => {
      const arrow = p.side === 'BUY' ? '▲' : '▼';
      const pCls = p.profit > 0 ? 'pos' : (p.profit < 0 ? 'neg' : 'neutral');
      return `<div class="pos-strip"><span>${arrow} ${p.side} ${fmt(p.lot, 2)} @ ${fmt(p.price, 2)}</span><span class="${pCls}">${fmtSignedMoney(p.profit, cur.decimals)}</span></div>`;
    }).join('');
  }

  // Performa Hari Ini
  const tTrades = tel ? Number(tel.todayTrades || 0) : 0;
  const tWins = tel ? Number(tel.todayWins || 0) : 0;
  const tWR = tTrades > 0 ? Math.round((tWins / tTrades) * 100) : 0;
  $('val-today-trades').textContent = String(tTrades);
  $('val-today-wr').textContent = `${tWR}%`;
  const cd = tel ? Number(tel.cooldownLeftSec || 0) : 0;
  const cdEl = $('val-cooldown');
  cdEl.textContent = cd > 0 ? `${cd} dtk` : 'SIAP';
  cdEl.className = `med-num ${cd > 0 ? 'coral' : 'mint'}`;

  // Status Koneksi Footer
  const conn = $('conn-status');
  conn.className = `conn-text ${eaOnline ? 'online' : ''}`;
  conn.innerHTML = `<span class="conn-dot"></span>${eaOnline ? `MT5 AKTIF (${eaLastSeenSec}d)` : (tel ? `OFFLINE (${eaLastSeenSec}d)` : 'MENUNGGU MT5')}`;

  // Riwayat Profit & Drawdown Harian (ringkas 5 hari terbaru)
  renderDailyHistory(data.dailyHistory || [], data.todayDate || '', cur, maxDD);
}

function fmtShortDate(isoDate) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(isoDate || ''));
  if (!m) return String(isoDate || '--');
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  const mo = Math.max(0, Math.min(11, Number(m[2]) - 1));
  return `${m[3]} ${months[mo]}`;
}

function buildDailyRowsHtml(items, todayDate, cur, maxDD) {
  const head = `<div class="daily-head"><span>TANGGAL</span><span>PROFIT</span><span>MAX DD</span><span>ORDER/WR</span></div>`;
  const rows = items.map((d) => {
    const isToday = d.date === todayDate;
    const pl = Number(d.profit || 0);
    const plCls = pl > 0 ? 'pos' : (pl < 0 ? 'neg' : 'neutral');
    const ddVal = Number(d.maxDrawdownPct || 0);
    const ddCls = ddVal <= 0 ? 'zero' : (ddVal >= maxDD * 0.8 ? 'high' : '');
    const tr = Number(d.trades || 0);
    const wr = tr > 0 ? Math.round((Number(d.wins || 0) / tr) * 100) : 0;
    const label = isToday ? `${fmtShortDate(d.date)} · HR INI` : fmtShortDate(d.date);
    return `<div class="daily-row ${isToday ? 'today' : ''}">
      <span class="daily-date">${label}</span>
      <span class="${plCls}">${fmtSignedMoney(pl, cur.decimals)}</span>
      <span class="daily-dd ${ddCls}">${ddVal.toFixed(1)}%</span>
      <span class="daily-meta">${tr} · ${wr}%</span>
    </div>`;
  }).join('');
  return head + rows;
}

function renderDailyHistory(history, todayDate, cur, maxDD) {
  const wrap = $('daily-history-list');
  if (!wrap) return;
  if (!Array.isArray(history) || history.length === 0) {
    wrap.innerHTML = `<div class="daily-empty">Belum ada riwayat harian. Data otomatis tercatat saat MT5 terhubung.</div>`;
    return;
  }
  wrap.innerHTML = buildDailyRowsHtml(history.slice(0, 5), todayDate, cur, maxDD);
}

function openHistoryModal() {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const history = Array.isArray(currentState.dailyHistory) ? currentState.dailyHistory : [];
  const todayDate = currentState.todayDate || '';
  const cur = getCurrencyInfo(currentState.telemetry?.accountCurrency);
  const maxDD = Number(currentState.config?.equityGuard?.maxDDPct || 25);

  const totalProfit = history.reduce((acc, d) => acc + (Number(d.profit) || 0), 0);
  const peakDD = history.reduce((acc, d) => Math.max(acc, Number(d.maxDrawdownPct) || 0), 0);
  const winDays = history.filter((d) => Number(d.profit || 0) > 0).length;
  const plCls = totalProfit > 0 ? 'pos' : (totalProfit < 0 ? 'neg' : 'neutral');

  const body = history.length === 0
    ? `<div class="daily-empty">Belum ada riwayat harian tercatat untuk <strong>${pairId}</strong>.<br/>Data profit &amp; drawdown puncak otomatis disimpan setiap hari saat MT5 aktif.</div>`
    : `
      <div class="daily-summary">
        <div class="daily-sum-box">
          <span class="label-xs">TOTAL (${history.length} HARI)</span>
          <strong class="${plCls}">${fmtSignedMoney(totalProfit, cur.decimals)}</strong>
        </div>
        <div class="daily-sum-box">
          <span class="label-xs">HARI PROFIT</span>
          <strong class="mint">${winDays}/${history.length}</strong>
        </div>
        <div class="daily-sum-box">
          <span class="label-xs">DD TERTINGGI</span>
          <strong class="${peakDD >= maxDD * 0.8 ? 'coral' : ''}" style="${peakDD > 0 && peakDD < maxDD * 0.8 ? 'color:var(--amber)' : ''}">${peakDD.toFixed(1)}%</strong>
        </div>
      </div>
      <div class="daily-modal-list">${buildDailyRowsHtml(history, todayDate, cur, maxDD)}</div>
      <p class="helper-note">
        Satuan profit: <strong>${cur.code}</strong>. <strong>MAX DD</strong> mencatat puncak drawdown floating (%) terburuk yang pernah terjadi pada hari tersebut (maks 60 hari terakhir).
      </p>
    `;

  openModal(`RIWAYAT HARIAN · ${pairId}`, `${body}<button type="button" class="btn-hud" id="m-cancel">TUTUP</button>`, (b) => {
    b.querySelector('#m-cancel').onclick = closeModal;
  });
}

/* ---------- MODAL PENGATURAN ---------- */
function openModal(title, html, bind) {
  $('modal-title').textContent = title;
  $('modal-body').innerHTML = html;
  $('modal-overlay').classList.remove('hidden');
  if (typeof bind === 'function') bind($('modal-body'));
}
function closeModal() { $('modal-overlay').classList.add('hidden'); }

function openSettingsModal(initialTab = 'engine') {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const cfg = currentState.config;
  const sb = cfg.params.MOD_STOP_BREAKOUT;
  const lb = cfg.params.MOD_LIMIT_BOUNCE;
  const r9 = cfg.params.MOD_RSI_99_9;
  const gr = cfg.params.MOD_GILINGAN_RECOVERY;
  const ob = cfg.params.MOD_OB_STAR || {
    timeframeMinutes: 15, swingLen: 5, lookbackBars: 200, minStars: 2,
    riskPct: 1.0, fixedLot: 0.0, minRR: 2.0, slBufferATR: 0.1,
    expiryBars: 32, beAtRR: 1.0, rrFallback: true
  };
  const zn = cfg.params.MOD_RSI_ZONE || {
    baseLot: 0.01, timeframeMinutes: 1, rsiPeriod: 14,
    buyLevel: 15, fullBuyLevel: 10, sellLevel: 85, fullSellLevel: 90, tpLevel: 50,
    maxNormalLayers: 4, maxTotalLayers: 8, layerStepUSD: 1.0, layerCooldownSec: 15,
    minProfitMoney: 0, cooldownSec: 5
  };
  const mc = cfg.params.MOD_MACD_ZONE || {
    baseLot: 0.01, timeframeMinutes: 15, fastEMA: 12, slowEMA: 26, signalSMA: 9, normBars: 120,
    buyLevel: 10, deepBuyLevel: 5, sellLevel: 85, deepSellLevel: 90, tpLevel: 50,
    limitLayers: 4, limitStepUSD: 1.0, maxTotalLayers: 10, minProfitMoney: 0, cooldownSec: 5
  };
  const cur = getCurrencyInfo(currentState.telemetry?.accountCurrency);

  const renderTab = (tab) => {
    const tabsHtml = `
      <div class="modal-tabs">
        <button type="button" class="m-tab ${tab === 'engine' ? 'active' : ''}" data-t="engine">STOP</button>
        <button type="button" class="m-tab ${tab === 'limit' ? 'active' : ''}" data-t="limit">LIMIT</button>
        <button type="button" class="m-tab ${tab === 'r9' ? 'active' : ''}" data-t="r9">99-9</button>
        <button type="button" class="m-tab ${tab === 'zone' ? 'active' : ''}" data-t="zone">ZONE</button>
        <button type="button" class="m-tab ${tab === 'macd' ? 'active' : ''}" data-t="macd">MACD</button>
        <button type="button" class="m-tab ${tab === 'ob' ? 'active' : ''}" data-t="ob">OB</button>
        <button type="button" class="m-tab ${tab === 'giling' ? 'active' : ''}" data-t="giling">REC</button>
        <button type="button" class="m-tab ${tab === 'guard' ? 'active' : ''}" data-t="guard">RISIKO</button>
      </div>
    `;

    let bodyHtml = '';
    if (tab === 'engine') {
      bodyHtml = `
        <form id="f-engine" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan STOP GRID Mesin Utama</span>
            <input type="checkbox" name="useStop" ${cfg.targetModule === 'MOD_STOP_BREAKOUT' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT PER ORDER</label><input type="number" step="any" min="0.01" class="input-hud" name="lotSize" value="${sb.lotSize ?? 0.01}" required /></div>
            <div><label class="field-label">LAYER PER SISI</label><input type="number" step="1" min="1" max="30" class="input-hud" name="layersPerSide" value="${sb.layersPerSide ?? 10}" required /></div>
            <div><label class="field-label">OFFSET #1 (PIPS)</label><input type="number" step="any" min="0.5" class="input-hud" name="entryOffsetPips" value="${sb.entryOffsetPips ?? 5}" required /></div>
            <div><label class="field-label">STEP GRID (PIPS)</label><input type="number" step="any" min="0.5" class="input-hud" name="gridStepPips" value="${sb.gridStepPips ?? 3}" required /></div>
            <div><label class="field-label">SL / ORDER (PIPS, 0=OFF)</label><input type="number" step="any" min="0" class="input-hud" name="stopLossPips" value="${sb.stopLossPips ?? 0}" required /></div>
            <div><label class="field-label">TP / ORDER (PIPS, 0=OFF)</label><input type="number" step="any" min="0" class="input-hud" name="takeProfitPips" value="${sb.takeProfitPips ?? 0}" required /></div>
            <div><label class="field-label">BASKET TP (${cur.code}, 0=OFF)</label><input type="number" step="any" min="0" class="input-hud" name="basketTpMoney" value="${sb.basketTpMoney ?? 0}" required /></div>
            <div><label class="field-label">BASKET SL (${cur.code}, 0=OFF)</label><input type="number" step="any" min="0" class="input-hud" name="basketSlMoney" value="${sb.basketSlMoney ?? 0}" required /></div>
            <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStartPips" value="${sb.trailStartPips ?? 8}" required /></div>
            <div><label class="field-label">KUNCI BE (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="beLockPips" value="${sb.beLockPips ?? 2}" required /></div>
            <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStepPips" value="${sb.trailStepPips ?? 4}" required /></div>
            <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="cooldownSec" value="${sb.cooldownSec ?? 10}" required /></div>
            <div><label class="field-label">EXPIRE GRID (DTK, 0=OFF)</label><input type="number" step="1" min="0" class="input-hud" name="maxPendingAgeSec" value="${sb.maxPendingAgeSec ?? 180}" required /></div>
            <div><label class="field-label">H1 OPEN (MENIT)</label><input type="number" step="1" min="0" max="58" class="input-hud" name="h1OpenMinute" value="${sb.h1OpenMinute ?? 1}" required /></div>
            <div><label class="field-label">H1 CLOSE (MENIT)</label><input type="number" step="1" min="1" max="59" class="input-hud" name="h1CloseMinute" value="${sb.h1CloseMinute ?? 49}" required /></div>
          </div>
          <label class="toggle-row"><span>OCO (1 Sisi Aktif, Grid Lawan Dihapus)</span><input type="checkbox" name="ocoEnabled" ${sb.ocoEnabled !== false ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Siklus H1 (Tutup M${sb.h1CloseMinute ?? 49} &bull; Buka Baru M${sb.h1OpenMinute ?? 1})</span><input type="checkbox" name="h1CycleEnabled" ${sb.h1CycleEnabled !== false ? 'checked' : ''} /></label>
          <p class="helper-note">
            <strong>Sesuai Gambar:</strong> Pasang <strong>${sb.layersPerSide ?? 10} BUY STOP</strong> &amp; <strong>${sb.layersPerSide ?? 10} SELL STOP</strong> (step <strong>${sb.gridStepPips ?? 3}p</strong>). Jika Siklus H1 ON: semua posisi &amp; pending dihapus di menit <strong>${sb.h1CloseMinute ?? 49}</strong>, grid baru dibuka sekali di menit <strong>${sb.h1OpenMinute ?? 1}</strong> tiap candle H1.
          </p>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'limit') {
      bodyHtml = `
        <form id="f-limit" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan BUY/SELL LIMIT Mesin Utama</span>
            <input type="checkbox" name="useLimit" ${cfg.targetModule === 'MOD_LIMIT_BOUNCE' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT TETAP</label><input type="number" step="any" min="0.01" class="input-hud" name="lotSize" value="${lb.lotSize}" required /></div>
            <div><label class="field-label">JARAK ORDER (PIPS)</label><input type="number" step="any" min="1" class="input-hud" name="entryOffsetPips" value="${lb.entryOffsetPips}" required /></div>
            <div><label class="field-label">STOP LOSS (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="stopLossPips" value="${lb.stopLossPips}" required /></div>
            <div><label class="field-label">TAKE PROFIT (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="takeProfitPips" value="${lb.takeProfitPips}" required /></div>
            <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStartPips" value="${lb.trailStartPips}" required /></div>
            <div><label class="field-label">KUNCI BE (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="beLockPips" value="${lb.beLockPips}" required /></div>
            <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStepPips" value="${lb.trailStepPips}" required /></div>
            <div><label class="field-label">JEDA ORDER (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="cooldownSec" value="${lb.cooldownSec}" required /></div>
            <div><label class="field-label">MAKS ORDER/HARI (0=∞)</label><input type="number" step="1" min="0" class="input-hud" name="maxTradesPerDay" value="${lb.maxTradesPerDay}" required /></div>
            <div><label class="field-label">EXPIRE PENDING (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="maxPendingAgeSec" value="${lb.maxPendingAgeSec}" required /></div>
          </div>
          <label class="toggle-row"><span>OCO (Hapus Pending Lawan Otomatis)</span><input type="checkbox" name="ocoEnabled" ${lb.ocoEnabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Pending Ikuti Harga Otomatis</span><input type="checkbox" name="followPrice" ${lb.followPrice ? 'checked' : ''} /></label>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'r9') {
      bodyHtml = `
        <form id="f-r9" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan RSI 99-9 Mesin Utama</span>
            <input type="checkbox" name="useR9" ${cfg.targetModule === 'MOD_RSI_99_9' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT PER POSISI</label><input type="number" step="any" min="0.01" class="input-hud" name="baseLot" value="${r9.baseLot}" required /></div>
            <div><label class="field-label">TF RSI (MENIT)</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${r9.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" class="input-hud" name="rsiPeriod" value="${r9.rsiPeriod}" required /></div>
            <div><label class="field-label">MAKS LAYER</label><input type="number" step="1" min="1" max="30" class="input-hud" name="maxLayers" value="${r9.maxLayers ?? 5}" required /></div>
            <div><label class="field-label">RSI BUY #1 (&le; 5)</label><input type="number" step="any" min="1" max="99" class="input-hud" name="rsiBuyLevel" value="${r9.rsiBuyLevel}" required /></div>
            <div><label class="field-label">RSI BUY #2 (&le; 1)</label><input type="number" step="any" min="0.1" max="99" class="input-hud" name="rsiBuyReentryLevel" value="${r9.rsiBuyReentryLevel ?? 1}" required /></div>
            <div><label class="field-label">RSI RESET (50)</label><input type="number" step="any" min="1" max="99" class="input-hud" name="rsiResetLevel" value="${r9.rsiResetLevel ?? 50}" required /></div>
            <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="cooldownSec" value="${r9.cooldownSec}" required /></div>
            <div><label class="field-label">RSI SELL #1 (&ge; 95)</label><input type="number" step="any" min="1" max="99" class="input-hud" name="rsiSellLevel" value="${r9.rsiSellLevel}" required /></div>
            <div><label class="field-label">RSI SELL #2 (&ge; 99)</label><input type="number" step="any" min="1" max="99.9" class="input-hud" name="rsiSellReentryLevel" value="${r9.rsiSellReentryLevel ?? 99}" required /></div>
            <div><label class="field-label">HOOK PANTUL (RSI)</label><input type="number" step="any" min="0" max="20" class="input-hud" name="rsiHookDelta" value="${r9.rsiHookDelta ?? 2}" required /></div>
            <div><label class="field-label">JEDA LAYER (DTK)</label><input type="number" step="1" min="0" max="600" class="input-hud" name="layerCooldownSec" value="${r9.layerCooldownSec ?? 60}" required /></div>
            <div><label class="field-label">STEP AWAL (USD)</label><input type="number" step="any" min="0.05" class="input-hud" name="layerStepUSD" value="${r9.layerStepUSD ?? 0.55}" required /></div>
            <div><label class="field-label">PENGALI STEP (x)</label><input type="number" step="any" min="1" max="3" class="input-hud" name="stepMultiplier" value="${r9.stepMultiplier ?? 1.5}" required /></div>
            <div><label class="field-label">DEEP STEP (USD, 0=OFF)</label><input type="number" step="any" min="0" class="input-hud" name="deepStepUSD" value="${r9.deepStepUSD ?? 2.5}" required /></div>
            <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="1" class="input-hud" name="trailStartPips" value="${r9.trailStartPips ?? 10}" required /></div>
            <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="1" class="input-hud" name="trailDistancePips" value="${r9.trailDistancePips ?? 5}" required /></div>
          </div>
          <p class="helper-note">
            <strong>v6.60:</strong> Jalur 1 tunggu pantulan <strong>+${r9.rsiHookDelta ?? 2}</strong> RSI (step <strong>${r9.layerStepUSD ?? 0.55} &times;${r9.stepMultiplier ?? 1.5}</strong>). Jalur 2 Deep Averaging tiap <strong>${r9.deepStepUSD ?? 2.5} USD</strong> tanpa tunggu reset. Jeda <strong>${r9.layerCooldownSec ?? 60} dtk</strong>. Profit +${r9.trailStartPips ?? 10}p &rarr; trail ${r9.trailDistancePips ?? 5}p.
          </p>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'zone') {
      bodyHtml = `
        <form id="f-zone" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan RSI ZONE 15/85 Mesin Utama</span>
            <input type="checkbox" name="useZone" ${cfg.targetModule === 'MOD_RSI_ZONE' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT PER LAYER</label><input type="number" step="any" min="0.01" class="input-hud" name="baseLot" value="${zn.baseLot ?? 0.01}" required /></div>
            <div><label class="field-label">TF RSI (MENIT)</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${zn.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" max="100" class="input-hud" name="rsiPeriod" value="${zn.rsiPeriod ?? 14}" required /></div>
            <div><label class="field-label">TP GARIS TENGAH (RSI)</label><input type="number" step="any" min="20" max="80" class="input-hud" name="tpLevel" value="${zn.tpLevel ?? 50}" required /></div>
            <div><label class="field-label">ZONA BUY (&le; 15)</label><input type="number" step="any" min="1" max="49" class="input-hud" name="buyLevel" value="${zn.buyLevel ?? 15}" required /></div>
            <div><label class="field-label">FULL BUY (&le; 10)</label><input type="number" step="any" min="0.5" max="49" class="input-hud" name="fullBuyLevel" value="${zn.fullBuyLevel ?? 10}" required /></div>
            <div><label class="field-label">ZONA SELL (&ge; 85)</label><input type="number" step="any" min="51" max="99" class="input-hud" name="sellLevel" value="${zn.sellLevel ?? 85}" required /></div>
            <div><label class="field-label">FULL SELL (&ge; 90)</label><input type="number" step="any" min="51" max="99.5" class="input-hud" name="fullSellLevel" value="${zn.fullSellLevel ?? 90}" required /></div>
            <div><label class="field-label">MAKS LAYER NORMAL</label><input type="number" step="1" min="1" max="30" class="input-hud" name="maxNormalLayers" value="${zn.maxNormalLayers ?? 4}" required /></div>
            <div><label class="field-label">MAKS LAYER FULL</label><input type="number" step="1" min="1" max="30" class="input-hud" name="maxTotalLayers" value="${zn.maxTotalLayers ?? 8}" required /></div>
            <div><label class="field-label">STEP LAYER (USD)</label><input type="number" step="any" min="0.05" class="input-hud" name="layerStepUSD" value="${zn.layerStepUSD ?? 1}" required /></div>
            <div><label class="field-label">JEDA LAYER (DTK)</label><input type="number" step="1" min="0" max="600" class="input-hud" name="layerCooldownSec" value="${zn.layerCooldownSec ?? 15}" required /></div>
            <div><label class="field-label">MIN PROFIT TP (${cur.code})</label><input type="number" step="any" min="0" class="input-hud" name="minProfitMoney" value="${zn.minProfitMoney ?? 0}" required /></div>
            <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" max="300" class="input-hud" name="cooldownSec" value="${zn.cooldownSec ?? 5}" required /></div>
          </div>
          <p class="helper-note">
            <strong>Sesuai Gambar:</strong> RSI &le; ${zn.buyLevel ?? 15} cicil BUY (maks ${zn.maxNormalLayers ?? 4}L), RSI &le; ${zn.fullBuyLevel ?? 10} <strong>FULL BUY</strong> (maks ${zn.maxTotalLayers ?? 8}L). Cermin untuk SELL (${zn.sellLevel ?? 85}/${zn.fullSellLevel ?? 90}). Saat RSI kembali ke <strong>${zn.tpLevel ?? 50}</strong> &amp; basket untung &gt; ${zn.minProfitMoney ?? 0} ${cur.code}, semua posisi langsung close!
          </p>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'macd') {
      bodyHtml = `
        <form id="f-macd" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan MACD 5/10/85/90 Mesin Utama</span>
            <input type="checkbox" name="useMacd" ${cfg.targetModule === 'MOD_MACD_ZONE' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT PER ORDER</label><input type="number" step="any" min="0.01" class="input-hud" name="baseLot" value="${mc.baseLot ?? 0.01}" required /></div>
            <div><label class="field-label">TF MACD (MENIT)</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${mc.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">FAST EMA</label><input type="number" step="1" min="2" max="100" class="input-hud" name="fastEMA" value="${mc.fastEMA ?? 12}" required /></div>
            <div><label class="field-label">SLOW EMA</label><input type="number" step="1" min="3" max="200" class="input-hud" name="slowEMA" value="${mc.slowEMA ?? 26}" required /></div>
            <div><label class="field-label">SIGNAL SMA</label><input type="number" step="1" min="2" max="100" class="input-hud" name="signalSMA" value="${mc.signalSMA ?? 9}" required /></div>
            <div><label class="field-label">LOOKBACK SKALA</label><input type="number" step="1" min="20" max="500" class="input-hud" name="normBars" value="${mc.normBars ?? 120}" required /></div>
            <div><label class="field-label">GARIS BUY (&le; 10)</label><input type="number" step="any" min="1" max="49" class="input-hud" name="buyLevel" value="${mc.buyLevel ?? 10}" required /></div>
            <div><label class="field-label">BUY DALAM (&le; 5)</label><input type="number" step="any" min="0.5" max="49" class="input-hud" name="deepBuyLevel" value="${mc.deepBuyLevel ?? 5}" required /></div>
            <div><label class="field-label">GARIS SELL (&ge; 85)</label><input type="number" step="any" min="51" max="99" class="input-hud" name="sellLevel" value="${mc.sellLevel ?? 85}" required /></div>
            <div><label class="field-label">SELL DALAM (&ge; 90)</label><input type="number" step="any" min="51" max="99.5" class="input-hud" name="deepSellLevel" value="${mc.deepSellLevel ?? 90}" required /></div>
            <div><label class="field-label">GARIS TP (50)</label><input type="number" step="any" min="20" max="80" class="input-hud" name="tpLevel" value="${mc.tpLevel ?? 50}" required /></div>
            <div><label class="field-label">JML LIMIT / SINYAL</label><input type="number" step="1" min="0" max="15" class="input-hud" name="limitLayers" value="${mc.limitLayers ?? 4}" required /></div>
            <div><label class="field-label">STEP LIMIT (USD)</label><input type="number" step="any" min="0.05" class="input-hud" name="limitStepUSD" value="${mc.limitStepUSD ?? 1}" required /></div>
            <div><label class="field-label">MAKS TOTAL LAYER</label><input type="number" step="1" min="1" max="30" class="input-hud" name="maxTotalLayers" value="${mc.maxTotalLayers ?? 10}" required /></div>
            <div><label class="field-label">MIN PROFIT TP (${cur.code})</label><input type="number" step="any" min="0" class="input-hud" name="minProfitMoney" value="${mc.minProfitMoney ?? 0}" required /></div>
            <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" max="300" class="input-hud" name="cooldownSec" value="${mc.cooldownSec ?? 5}" required /></div>
          </div>
          <p class="helper-note">
            <strong>Sesuai Gambar:</strong> MACD(${mc.fastEMA ?? 12},${mc.slowEMA ?? 26},${mc.signalSMA ?? 9}) diskala simetris 0&ndash;100 (0 = garis <strong>50</strong>) dari ${mc.normBars ?? 120} bar. Menyentuh <strong>${mc.buyLevel ?? 10}</strong> &amp; <strong>${mc.deepBuyLevel ?? 5}</strong> &rarr; Market BUY + ${mc.limitLayers ?? 4} Buy Limit. Menyentuh <strong>${mc.sellLevel ?? 85}</strong> &amp; <strong>${mc.deepSellLevel ?? 90}</strong> &rarr; Market SELL + ${mc.limitLayers ?? 4} Sell Limit. TP di garis <strong>${mc.tpLevel ?? 50}</strong> saat profit &gt; ${mc.minProfitMoney ?? 0} ${cur.code}.
          </p>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'ob') {
      bodyHtml = `
        <form id="f-ob" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan OB STAR (SMC) Mesin Utama</span>
            <input type="checkbox" name="useOb" ${cfg.targetModule === 'MOD_OB_STAR' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">TF ANALISIS</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${ob.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">MIN BINTANG (1-3)</label><input type="number" step="1" min="1" max="3" class="input-hud" name="minStars" value="${ob.minStars ?? 2}" required /></div>
            <div><label class="field-label">PANJANG SWING</label><input type="number" step="1" min="1" max="20" class="input-hud" name="swingLen" value="${ob.swingLen ?? 5}" required /></div>
            <div><label class="field-label">LOOKBACK BAR</label><input type="number" step="1" min="50" max="500" class="input-hud" name="lookbackBars" value="${ob.lookbackBars ?? 200}" required /></div>
            <div><label class="field-label">RISK (% BALANCE)</label><input type="number" step="any" min="0.1" max="10" class="input-hud" name="riskPct" value="${ob.riskPct ?? 1}" required /></div>
            <div><label class="field-label">FIXED LOT (0=RISK%)</label><input type="number" step="any" min="0" class="input-hud" name="fixedLot" value="${ob.fixedLot ?? 0}" required /></div>
            <div><label class="field-label">MIN RR TARGET</label><input type="number" step="any" min="0.5" max="10" class="input-hud" name="minRR" value="${ob.minRR ?? 2}" required /></div>
            <div><label class="field-label">SL BUFFER (x ATR)</label><input type="number" step="any" min="0" max="2" class="input-hud" name="slBufferATR" value="${ob.slBufferATR ?? 0.1}" required /></div>
            <div><label class="field-label">EXPIRE (BAR)</label><input type="number" step="1" min="1" max="200" class="input-hud" name="expiryBars" value="${ob.expiryBars ?? 32}" required /></div>
            <div><label class="field-label">BE+ SAAT R (0=OFF)</label><input type="number" step="any" min="0" max="10" class="input-hud" name="beAtRR" value="${ob.beAtRR ?? 1}" required /></div>
          </div>
          <label class="toggle-row"><span>Fallback TP minRR saat ATH / tanpa likuiditas</span><input type="checkbox" name="rrFallback" ${ob.rrFallback !== false ? 'checked' : ''} /></label>
          <p class="helper-note">
            <strong>SMC Order Block:</strong> Skor bintang = 1 dasar + FVG + Liquidity Sweep. Entry <strong>Limit</strong> di tepi OB, SL buffer ATR, TP likuiditas (PDH/PDL/Swing &ge; ${ob.minRR ?? 2}R).
          </p>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else if (tab === 'giling') {
      bodyHtml = `
        <form id="f-giling" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Jadikan GILINGAN RECOVERY Mesin Utama</span>
            <input type="checkbox" name="useGil" ${cfg.targetModule === 'MOD_GILINGAN_RECOVERY' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">LOT AWAL</label><input type="number" step="any" min="0.01" class="input-hud" name="baseLot" value="${gr.baseLot}" required /></div>
            <div><label class="field-label">TF RSI (MENIT)</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${gr.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" class="input-hud" name="rsiPeriod" value="${gr.rsiPeriod}" required /></div>
            <div><label class="field-label">MAKS LAYER</label><input type="number" step="1" min="1" class="input-hud" name="maxLayers" value="${gr.maxLayers}" required /></div>
            <div><label class="field-label">RSI BUY (&le; 20)</label><input type="number" step="any" class="input-hud" name="rsiBuyLevel" value="${gr.rsiBuyLevel}" required /></div>
            <div><label class="field-label">RSI SELL (&ge; 75)</label><input type="number" step="any" class="input-hud" name="rsiSellLevel" value="${gr.rsiSellLevel}" required /></div>
            <div><label class="field-label">JARAK LIMIT/STOP (PIPS)</label><input type="number" step="any" min="1" class="input-hud" name="pendingOffsetPips" value="${gr.pendingOffsetPips ?? 5}" required /></div>
            <div><label class="field-label">JARAK NORMAL (USD)</label><input type="number" step="any" class="input-hud" name="layerStepUSD" value="${gr.layerStepUSD}" required /></div>
            <div><label class="field-label">JARAK RECOVERY (USD)</label><input type="number" step="any" class="input-hud" name="recoveryLayerStepUSD" value="${gr.recoveryLayerStepUSD}" required /></div>
            <div><label class="field-label">MAKS LOT</label><input type="number" step="any" class="input-hud" name="maxLot" value="${gr.maxLot}" required /></div>
            <div><label class="field-label">CUT LOSS (USD)</label><input type="number" step="any" class="input-hud" name="cutLossStepUSD" value="${gr.cutLossStepUSD}" required /></div>
            <div><label class="field-label">PEMICU REC (PIPS)</label><input type="number" step="any" class="input-hud" name="recoveryTriggerPips" value="${gr.recoveryTriggerPips}" required /></div>
            <div><label class="field-label">TP BERSIH (PIPS)</label><input type="number" step="any" class="input-hud" name="tpPips" value="${gr.tpPips}" required /></div>
            <div><label class="field-label">KUNCI SL+ (PIPS)</label><input type="number" step="any" class="input-hud" name="slPlusLockPips" value="${gr.slPlusLockPips}" required /></div>
            <div><label class="field-label">TRAIL SL+ (PIPS)</label><input type="number" step="any" class="input-hud" name="slPlusTrailPips" value="${gr.slPlusTrailPips}" required /></div>
          </div>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    } else {
      bodyHtml = `
        <form id="f-guard" class="modal-body" style="padding:0">
          <div class="form-grid-2">
            <div><label class="field-label">MAKS SPREAD (PTS · BTC:6000)</label><input type="number" step="1" min="0" class="input-hud" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required /></div>
            <div><label class="field-label">TARGET HARIAN (${cur.code})</label><input type="number" step="any" min="10" class="input-hud" name="targetUSC" value="${cfg.dailyTarget.targetUSC}" required /></div>
            <div><label class="field-label">MAKS DD RISIKO (%)</label><input type="number" step="any" min="1" max="95" class="input-hud" name="maxDDPct" value="${cfg.equityGuard.maxDDPct}" required /></div>
            <div><label class="field-label">AKSI PROTEKSI</label><select class="select-hud" name="action"><option value="CLOSE_AND_LOCK" ${cfg.equityGuard.action === 'CLOSE_AND_LOCK' ? 'selected' : ''}>TUTUP &amp; KUNCI</option><option value="HARD_LOCK_ONLY" ${cfg.equityGuard.action === 'HARD_LOCK_ONLY' ? 'selected' : ''}>KUNCI SAJA</option></select></div>
            <div><label class="field-label">QUICK-CLOSE MIN LAYER</label><input type="number" step="1" min="0" max="30" class="input-hud" name="layerCloseMinLayers" value="${cfg.dailyTarget.layerCloseMinLayers ?? 5}" required /></div>
            <div><label class="field-label">QUICK-CLOSE (% TARGET)</label><input type="number" step="any" min="0" max="100" class="input-hud" name="layerClosePct" value="${cfg.dailyTarget.layerClosePct ?? 10}" required /></div>
            <div><label class="field-label">JAM MULAI</label><input type="time" class="input-hud" name="startTime" value="${cfg.schedule.startTime}" required /></div>
            <div><label class="field-label">JAM SELESAI</label><input type="time" class="input-hud" name="endTime" value="${cfg.schedule.endTime}" required /></div>
          </div>
          <p class="helper-note">
            <strong>Quick-Close:</strong> Saat <strong>&ge; ${cfg.dailyTarget.layerCloseMinLayers ?? 5} layer</strong> terbuka &amp; profit floating mencapai <strong>${cfg.dailyTarget.layerClosePct ?? 10}%</strong> dari target harian (<strong>${fmt((cfg.dailyTarget.targetUSC || 0) * ((cfg.dailyTarget.layerClosePct ?? 10) / 100), cur.decimals)} ${cur.code}</strong>), semua posisi langsung close (EA tetap jalan).
          </p>
          <label class="toggle-row"><span>Aktifkan Proteksi Risiko (Maks DD)</span><input type="checkbox" name="guardOn" ${cfg.equityGuard.enabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Aktifkan Target Profit Harian</span><input type="checkbox" name="targetOn" ${cfg.dailyTarget.enabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Aktifkan Filter Jadwal Sesi</span><input type="checkbox" name="schedOn" ${cfg.schedule.enabled ? 'checked' : ''} /></label>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    }

    openModal(`PENGATURAN · ${pairId}`, tabsHtml + bodyHtml, (body) => {
      body.querySelectorAll('.m-tab').forEach((btn) => {
        btn.onclick = () => renderTab(btn.dataset.t);
      });
      body.querySelector('#m-cancel').onclick = closeModal;

      const fe = body.querySelector('#f-engine');
      if (fe) {
        fe.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fe);
          const patch = {
            params: {
              MOD_STOP_BREAKOUT: {
                lotSize: parseNum(f.get('lotSize'), sb.lotSize ?? 0.01),
                layersPerSide: Math.round(parseNum(f.get('layersPerSide'), sb.layersPerSide ?? 10)),
                entryOffsetPips: parseNum(f.get('entryOffsetPips'), sb.entryOffsetPips ?? 5),
                gridStepPips: parseNum(f.get('gridStepPips'), sb.gridStepPips ?? 3),
                stopLossPips: parseNum(f.get('stopLossPips'), sb.stopLossPips ?? 0),
                takeProfitPips: parseNum(f.get('takeProfitPips'), sb.takeProfitPips ?? 0),
                basketTpMoney: parseNum(f.get('basketTpMoney'), sb.basketTpMoney ?? 0),
                basketSlMoney: parseNum(f.get('basketSlMoney'), sb.basketSlMoney ?? 0),
                trailStartPips: parseNum(f.get('trailStartPips'), sb.trailStartPips ?? 8),
                beLockPips: parseNum(f.get('beLockPips'), sb.beLockPips ?? 2),
                trailStepPips: parseNum(f.get('trailStepPips'), sb.trailStepPips ?? 4),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), sb.cooldownSec ?? 10)),
                maxPendingAgeSec: Math.round(parseNum(f.get('maxPendingAgeSec'), sb.maxPendingAgeSec ?? 180)),
                h1CycleEnabled: Boolean(f.get('h1CycleEnabled')),
                h1CloseMinute: Math.round(parseNum(f.get('h1CloseMinute'), sb.h1CloseMinute ?? 49)),
                h1OpenMinute: Math.round(parseNum(f.get('h1OpenMinute'), sb.h1OpenMinute ?? 1)),
                ocoEnabled: Boolean(f.get('ocoEnabled'))
              }
            }
          };
          if (f.get('useStop')) patch.targetModule = 'MOD_STOP_BREAKOUT';
          await patchConfig(patch, `[${pairId}] Pengaturan STOP GRID disimpan!`);
          closeModal();
        };
      }

      const fl = body.querySelector('#f-limit');
      if (fl) {
        fl.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fl);
          const patch = {
            params: {
              MOD_LIMIT_BOUNCE: {
                lotSize: parseNum(f.get('lotSize'), lb.lotSize),
                entryOffsetPips: parseNum(f.get('entryOffsetPips'), lb.entryOffsetPips),
                stopLossPips: parseNum(f.get('stopLossPips'), lb.stopLossPips),
                takeProfitPips: parseNum(f.get('takeProfitPips'), lb.takeProfitPips),
                trailStartPips: parseNum(f.get('trailStartPips'), lb.trailStartPips),
                beLockPips: parseNum(f.get('beLockPips'), lb.beLockPips),
                trailStepPips: parseNum(f.get('trailStepPips'), lb.trailStepPips),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), lb.cooldownSec)),
                maxTradesPerDay: Math.round(parseNum(f.get('maxTradesPerDay'), lb.maxTradesPerDay)),
                maxPendingAgeSec: Math.round(parseNum(f.get('maxPendingAgeSec'), lb.maxPendingAgeSec)),
                ocoEnabled: Boolean(f.get('ocoEnabled')),
                followPrice: Boolean(f.get('followPrice'))
              }
            }
          };
          if (f.get('useLimit')) patch.targetModule = 'MOD_LIMIT_BOUNCE';
          await patchConfig(patch, `[${pairId}] Pengaturan BUY/SELL LIMIT disimpan!`);
          closeModal();
        };
      }

      const fr9 = body.querySelector('#f-r9');
      if (fr9) {
        fr9.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fr9);
          const patch = {
            params: {
              MOD_RSI_99_9: {
                baseLot: parseNum(f.get('baseLot'), r9.baseLot),
                timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), r9.timeframeMinutes)),
                rsiPeriod: Math.round(parseNum(f.get('rsiPeriod'), r9.rsiPeriod)),
                maxLayers: Math.round(parseNum(f.get('maxLayers'), r9.maxLayers ?? 5)),
                rsiBuyLevel: parseNum(f.get('rsiBuyLevel'), r9.rsiBuyLevel),
                rsiBuyReentryLevel: parseNum(f.get('rsiBuyReentryLevel'), r9.rsiBuyReentryLevel ?? 1),
                rsiResetLevel: parseNum(f.get('rsiResetLevel'), r9.rsiResetLevel ?? 50),
                rsiSellLevel: parseNum(f.get('rsiSellLevel'), r9.rsiSellLevel),
                rsiSellReentryLevel: parseNum(f.get('rsiSellReentryLevel'), r9.rsiSellReentryLevel ?? 99),
                rsiHookDelta: parseNum(f.get('rsiHookDelta'), r9.rsiHookDelta ?? 2),
                layerStepUSD: parseNum(f.get('layerStepUSD'), r9.layerStepUSD ?? 0.55),
                stepMultiplier: parseNum(f.get('stepMultiplier'), r9.stepMultiplier ?? 1.5),
                deepStepUSD: parseNum(f.get('deepStepUSD'), r9.deepStepUSD ?? 2.5),
                layerCooldownSec: Math.round(parseNum(f.get('layerCooldownSec'), r9.layerCooldownSec ?? 60)),
                trailStartPips: parseNum(f.get('trailStartPips'), r9.trailStartPips ?? 10),
                trailDistancePips: parseNum(f.get('trailDistancePips'), r9.trailDistancePips ?? 5),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), r9.cooldownSec))
              }
            }
          };
          if (f.get('useR9')) patch.targetModule = 'MOD_RSI_99_9';
          await patchConfig(patch, `[${pairId}] Pengaturan RSI 99-9 disimpan!`);
          closeModal();
        };
      }

      const fob = body.querySelector('#f-ob');
      if (fob) {
        fob.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fob);
          const patch = {
            params: {
              MOD_OB_STAR: {
                timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), ob.timeframeMinutes)),
                minStars: Math.round(parseNum(f.get('minStars'), ob.minStars ?? 2)),
                swingLen: Math.round(parseNum(f.get('swingLen'), ob.swingLen ?? 5)),
                lookbackBars: Math.round(parseNum(f.get('lookbackBars'), ob.lookbackBars ?? 200)),
                riskPct: parseNum(f.get('riskPct'), ob.riskPct ?? 1),
                fixedLot: parseNum(f.get('fixedLot'), ob.fixedLot ?? 0),
                minRR: parseNum(f.get('minRR'), ob.minRR ?? 2),
                slBufferATR: parseNum(f.get('slBufferATR'), ob.slBufferATR ?? 0.1),
                expiryBars: Math.round(parseNum(f.get('expiryBars'), ob.expiryBars ?? 32)),
                beAtRR: parseNum(f.get('beAtRR'), ob.beAtRR ?? 1),
                rrFallback: Boolean(f.get('rrFallback'))
              }
            }
          };
          if (f.get('useOb')) patch.targetModule = 'MOD_OB_STAR';
          await patchConfig(patch, `[${pairId}] Pengaturan OB STAR (SMC) disimpan!`);
          closeModal();
        };
      }

      const fzn = body.querySelector('#f-zone');
      if (fzn) {
        fzn.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fzn);
          const patch = {
            params: {
              MOD_RSI_ZONE: {
                baseLot: parseNum(f.get('baseLot'), zn.baseLot ?? 0.01),
                timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), zn.timeframeMinutes ?? 1)),
                rsiPeriod: Math.round(parseNum(f.get('rsiPeriod'), zn.rsiPeriod ?? 14)),
                tpLevel: parseNum(f.get('tpLevel'), zn.tpLevel ?? 50),
                buyLevel: parseNum(f.get('buyLevel'), zn.buyLevel ?? 15),
                fullBuyLevel: parseNum(f.get('fullBuyLevel'), zn.fullBuyLevel ?? 10),
                sellLevel: parseNum(f.get('sellLevel'), zn.sellLevel ?? 85),
                fullSellLevel: parseNum(f.get('fullSellLevel'), zn.fullSellLevel ?? 90),
                maxNormalLayers: Math.round(parseNum(f.get('maxNormalLayers'), zn.maxNormalLayers ?? 4)),
                maxTotalLayers: Math.round(parseNum(f.get('maxTotalLayers'), zn.maxTotalLayers ?? 8)),
                layerStepUSD: parseNum(f.get('layerStepUSD'), zn.layerStepUSD ?? 1),
                layerCooldownSec: Math.round(parseNum(f.get('layerCooldownSec'), zn.layerCooldownSec ?? 15)),
                minProfitMoney: parseNum(f.get('minProfitMoney'), zn.minProfitMoney ?? 0),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), zn.cooldownSec ?? 5))
              }
            }
          };
          if (f.get('useZone')) patch.targetModule = 'MOD_RSI_ZONE';
          await patchConfig(patch, `[${pairId}] Pengaturan RSI ZONE 15/85 disimpan!`);
          closeModal();
        };
      }

      const fmc = body.querySelector('#f-macd');
      if (fmc) {
        fmc.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fmc);
          const patch = {
            params: {
              MOD_MACD_ZONE: {
                baseLot: parseNum(f.get('baseLot'), mc.baseLot ?? 0.01),
                timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), mc.timeframeMinutes ?? 15)),
                fastEMA: Math.round(parseNum(f.get('fastEMA'), mc.fastEMA ?? 12)),
                slowEMA: Math.round(parseNum(f.get('slowEMA'), mc.slowEMA ?? 26)),
                signalSMA: Math.round(parseNum(f.get('signalSMA'), mc.signalSMA ?? 9)),
                normBars: Math.round(parseNum(f.get('normBars'), mc.normBars ?? 120)),
                buyLevel: parseNum(f.get('buyLevel'), mc.buyLevel ?? 10),
                deepBuyLevel: parseNum(f.get('deepBuyLevel'), mc.deepBuyLevel ?? 5),
                sellLevel: parseNum(f.get('sellLevel'), mc.sellLevel ?? 85),
                deepSellLevel: parseNum(f.get('deepSellLevel'), mc.deepSellLevel ?? 90),
                tpLevel: parseNum(f.get('tpLevel'), mc.tpLevel ?? 50),
                limitLayers: Math.round(parseNum(f.get('limitLayers'), mc.limitLayers ?? 4)),
                limitStepUSD: parseNum(f.get('limitStepUSD'), mc.limitStepUSD ?? 1),
                maxTotalLayers: Math.round(parseNum(f.get('maxTotalLayers'), mc.maxTotalLayers ?? 10)),
                minProfitMoney: parseNum(f.get('minProfitMoney'), mc.minProfitMoney ?? 0),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), mc.cooldownSec ?? 5))
              }
            }
          };
          if (f.get('useMacd')) patch.targetModule = 'MOD_MACD_ZONE';
          await patchConfig(patch, `[${pairId}] Pengaturan MACD 5/10/85/90 disimpan!`);
          closeModal();
        };
      }

      const fg = body.querySelector('#f-giling');
      if (fg) {
        fg.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fg);
          const patch = {
            params: {
              MOD_GILINGAN_RECOVERY: {
                baseLot: parseNum(f.get('baseLot'), gr.baseLot),
                timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), gr.timeframeMinutes)),
                rsiPeriod: Math.round(parseNum(f.get('rsiPeriod'), gr.rsiPeriod)),
                maxLayers: Math.round(parseNum(f.get('maxLayers'), gr.maxLayers)),
                rsiBuyLevel: parseNum(f.get('rsiBuyLevel'), gr.rsiBuyLevel),
                rsiSellLevel: parseNum(f.get('rsiSellLevel'), gr.rsiSellLevel),
                pendingOffsetPips: parseNum(f.get('pendingOffsetPips'), gr.pendingOffsetPips ?? 5),
                layerStepUSD: parseNum(f.get('layerStepUSD'), gr.layerStepUSD),
                recoveryLayerStepUSD: parseNum(f.get('recoveryLayerStepUSD'), gr.recoveryLayerStepUSD),
                maxLot: parseNum(f.get('maxLot'), gr.maxLot),
                cutLossStepUSD: parseNum(f.get('cutLossStepUSD'), gr.cutLossStepUSD),
                recoveryTriggerPips: parseNum(f.get('recoveryTriggerPips'), gr.recoveryTriggerPips),
                tpPips: parseNum(f.get('tpPips'), gr.tpPips),
                slPlusLockPips: parseNum(f.get('slPlusLockPips'), gr.slPlusLockPips),
                slPlusTrailPips: parseNum(f.get('slPlusTrailPips'), gr.slPlusTrailPips),
                cooldownSec: gr.cooldownSec
              }
            }
          };
          if (f.get('useGil')) patch.targetModule = 'MOD_GILINGAN_RECOVERY';
          await patchConfig(patch, `[${pairId}] Pengaturan Gilingan Recovery disimpan!`);
          closeModal();
        };
      }

      const fgd = body.querySelector('#f-guard');
      if (fgd) {
        fgd.onsubmit = async (ev) => {
          ev.preventDefault();
          const f = new FormData(fgd);
          await patchConfig({
            maxSpreadPoints: Math.round(parseNum(f.get('maxSpreadPoints'), cfg.maxSpreadPoints)),
            dailyTarget: {
              enabled: Boolean(f.get('targetOn')),
              targetUSC: parseNum(f.get('targetUSC'), cfg.dailyTarget.targetUSC),
              layerCloseMinLayers: Math.round(parseNum(f.get('layerCloseMinLayers'), cfg.dailyTarget.layerCloseMinLayers ?? 5)),
              layerClosePct: parseNum(f.get('layerClosePct'), cfg.dailyTarget.layerClosePct ?? 10)
            },
            equityGuard: { enabled: Boolean(f.get('guardOn')), maxDDPct: parseNum(f.get('maxDDPct'), cfg.equityGuard.maxDDPct), action: String(f.get('action')) },
            schedule: { enabled: Boolean(f.get('schedOn')), startTime: String(f.get('startTime')), endTime: String(f.get('endTime')), utcOffsetHours: cfg.schedule.utcOffsetHours }
          }, `[${pairId}] Proteksi risiko & jadwal disimpan!`);
          closeModal();
        };
      }
    });
  };

  renderTab(initialTab);
}

function openConnectModal() {
  const info = currentState?.connectionInfo || { serverUrl: window.location.origin, maskedApiKey: '****' };
  openModal('PENGATURAN SINKRON MT5', `
    <div><label class="field-label">InpServerUrl</label><div class="code-block">${info.serverUrl}</div></div>
    <div><label class="field-label">InpApiKey</label><div class="code-block">${info.maskedApiKey}</div></div>
    <p class="helper-note">Pastikan URL di atas sudah ditambahkan ke <strong>Tools → Options → Expert Advisors → Allow WebRequest</strong> di MT5. Gunakan EA <strong>ZSX_MasterEA.ex5 v7.20</strong>.</p>
    <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
  `, (b) => { b.querySelector('#m-cancel').onclick = closeModal; });
}

function openCloseAllModal() {
  const pairId = currentState?.pairId || activePairId;
  openModal(`TUTUP SEMUA · ${pairId}`, `
    <p class="helper-note" style="border-color:rgba(255,127,107,0.5);color:#ffd5cf;">
      Hapus semua pending order (Buy Stop / Sell Stop), tutup semua posisi aktif <strong>${pairId}</strong>, dan kunci EA ke status TERKUNCI.
    </p>
    <div class="modal-actions">
      <button type="button" class="btn-hud" id="m-cancel">BATAL</button>
      <button type="button" class="btn-hud danger" id="m-confirm">TUTUP SEMUA ${pairId}</button>
    </div>
  `, (b) => {
    b.querySelector('#m-cancel').onclick = closeModal;
    b.querySelector('#m-confirm').onclick = async () => { await sendCommand('CLOSE_ALL'); closeModal(); };
  });
}

/* ---------- EVENT ---------- */
$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  $('login-error').classList.add('hidden');
  try {
    await apiFetch('/api/auth/login', { method: 'POST', body: JSON.stringify({ password: $('login-password').value }) });
    $('login-password').value = '';
    showAppView();
  } catch (err) {
    $('login-error').textContent = err.message;
    $('login-error').classList.remove('hidden');
  }
});

$('pill-xau').addEventListener('click', () => switchPair('XAUUSD'));
$('pill-btc').addEventListener('click', () => switchPair('BTCUSD'));
$('status-toggle-btn').addEventListener('click', () => {
  if (!currentState) return;
  const next = !currentState.config.power;
  patchConfig({ power: next }, next ? 'EA BERJALAN' : 'EA MODE AMAN');
});
$('btn-open-settings').addEventListener('click', () => openSettingsModal('engine'));
$('btn-open-close-all').addEventListener('click', openCloseAllModal);
if ($('btn-open-history')) $('btn-open-history').addEventListener('click', openHistoryModal);
if ($('btn-foot-history')) $('btn-foot-history').addEventListener('click', openHistoryModal);
$('btn-open-connect').addEventListener('click', openConnectModal);
$('btn-reset-guard').addEventListener('click', () => sendCommand('RESET_GUARD'));
$('btn-logout').addEventListener('click', async () => {
  await apiFetch('/api/auth/logout', { method: 'POST' }).catch(() => {});
  showLoginView();
});
$('modal-close-btn').addEventListener('click', closeModal);
$('modal-overlay').addEventListener('click', (e) => { if (e.target === $('modal-overlay')) closeModal(); });

(async function init() {
  try {
    const auth = await apiFetch('/api/auth/me');
    if (auth.authenticated) showAppView();
    else showLoginView();
  } catch {
    showLoginView();
  }
})();
