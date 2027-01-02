'use strict';

let currentState = null;
let pollTimer = null;
let clockTimer = null;
let activePairId = (localStorage.getItem('zsx_active_pair') === 'BTCUSD') ? 'BTCUSD' : 'XAUUSD';
let activeNav = 'home';
let activeSettingTab = 'engine';
let hideAmounts = localStorage.getItem('zsx_hide_amounts') === '1';
let fetchSeq = 0;
let quickDirty = false;

const $ = (id) => document.getElementById(id);

const MOD_NAMES = {
  MOD_STOP_BREAKOUT: 'Stop Grid 10+10',
  MOD_LIMIT_BOUNCE: 'Buy/Sell Limit',
  MOD_RSI_99_9: 'RSI 99-9',
  MOD_RSI_ZONE: 'RSI Zone 15/85',
  MOD_MACD_ZONE: 'MACD 5/10/85/90',
  MOD_OB_STAR: 'OB Star (SMC)',
  MOD_GILINGAN_RECOVERY: 'Gilingan Recovery'
};

const MOD_TO_TAB = {
  MOD_STOP_BREAKOUT: 'engine',
  MOD_LIMIT_BOUNCE: 'limit',
  MOD_RSI_99_9: 'r9',
  MOD_RSI_ZONE: 'zone',
  MOD_MACD_ZONE: 'macd',
  MOD_OB_STAR: 'ob',
  MOD_GILINGAN_RECOVERY: 'giling'
};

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
  if (code === 'IDR') return { code: 'IDR', label: 'AKUN IDR', cls: 'idr', decimals: 0 };
  if (code === 'USC' || code === 'CENT' || code === 'EUZ' || code === 'EUC') {
    return { code: code || 'USC', label: 'AKUN CENT (USC)', cls: 'cent', decimals: 2 };
  }
  if (code) return { code, label: `AKUN ${code}`, cls: 'usd', decimals: 2 };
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

function maskIfHidden(str) {
  return hideAmounts ? '••••••' : str;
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

/* ---------- CLOCK ---------- */
function updateClock() {
  const offset = Number.isFinite(Number(currentState?.config?.schedule?.utcOffsetHours))
    ? Number(currentState.config.schedule.utcOffsetHours) : 7;
  const local = new Date(Date.now() + offset * 3600 * 1000);
  const hh = String(local.getUTCHours()).padStart(2, '0');
  const mm = String(local.getUTCMinutes()).padStart(2, '0');
  const ss = String(local.getUTCSeconds()).padStart(2, '0');
  const days = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
  const mons = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  const dateStr = `${days[local.getUTCDay()]}, ${local.getUTCDate()} ${mons[local.getUTCMonth()]} ${local.getUTCFullYear()}`;
  const sign = offset >= 0 ? '+' : '-';
  const tzStr = `UTC ${sign}${String(Math.abs(offset)).padStart(2, '0')}:00`;
  if ($('live-clock')) $('live-clock').textContent = `${hh}:${mm}:${ss}`;
  if ($('live-date')) $('live-date').textContent = dateStr;
  if ($('live-tz')) $('live-tz').textContent = tzStr;
}

/* ---------- NAVIGATION ---------- */
function switchNav(tab) {
  activeNav = tab;
  document.querySelectorAll('.tab-pane').forEach((p) => p.classList.remove('active'));
  document.querySelectorAll('.nav-item').forEach((b) => b.classList.toggle('active', b.dataset.nav === tab));
  const target = $(`tab-${tab}`);
  if (target) target.classList.add('active');
  if (tab === 'setting' && currentState) renderInlineSettings(activeSettingTab);
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

function showLoginView() {
  if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  if (clockTimer) { clearInterval(clockTimer); clockTimer = null; }
  $('app-view').classList.add('hidden');
  $('login-view').classList.remove('hidden');
}

function showAppView() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  updateClock();
  fetchState();
  if (!pollTimer) pollTimer = setInterval(fetchState, 2500);
  if (!clockTimer) clockTimer = setInterval(updateClock, 1000);
}

function switchPair(pairId) {
  const next = pairId === 'BTCUSD' ? 'BTCUSD' : 'XAUUSD';
  if (next === activePairId) return;
  activePairId = next;
  quickDirty = false;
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
      quickDirty = false;
      renderDashboard(currentState);
      if (activeNav === 'setting') renderInlineSettings(activeSettingTab);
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

/* ---------- VISUALS ---------- */
function renderEquityCurve(points) {
  const line = $('equity-line');
  const fill = $('equity-fill');
  if (!line || !fill) return;
  const arr = Array.isArray(points) && points.length >= 2 ? points : [100, 100];
  const min = Math.min(...arr);
  const max = Math.max(...arr);
  const span = Math.max(1e-6, max - min);
  const w = 360, h = 140;
  const coords = arr.map((v, i) => {
    const x = (i / (arr.length - 1)) * w;
    const y = h - 8 - ((v - min) / span) * (h - 20);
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
    if (i < filled) cls += (ddPct >= cap * 0.8) ? ' danger' : (ddPct >= cap * 0.5 ? ' warn' : ' on');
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
  if ($('session-title')) $('session-title').textContent = `Sesi 24 Jam · ${tzLabel}`;
  const sH = parseInt(String(sched?.startTime || '07:00').split(':')[0], 10);
  const eH = parseInt(String(sched?.endTime || '19:00').split(':')[0], 10);
  let html = '';
  for (let h = 0; h < 24; h++) {
    let active = true;
    if (sched?.enabled) active = sH <= eH ? (h >= sH && h < eH) : (h >= sH || h < eH);
    html += `<span class="${h === nowHour ? 'sess-seg now' : (active ? 'sess-seg active' : 'sess-seg')}"></span>`;
  }
  wrap.innerHTML = html;
}

function fmtShortDate(isoDate) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(isoDate || ''));
  if (!m) return String(isoDate || '--');
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return `${m[3]} ${months[Math.max(0, Math.min(11, Number(m[2]) - 1))]}`;
}

function getActiveLotField(cfg, mod) {
  if (mod === 'MOD_STOP_BREAKOUT') return { key: 'lotSize', val: cfg.params.MOD_STOP_BREAKOUT?.lotSize ?? 0.01 };
  if (mod === 'MOD_LIMIT_BOUNCE') return { key: 'lotSize', val: cfg.params.MOD_LIMIT_BOUNCE?.lotSize ?? 0.01 };
  if (mod === 'MOD_OB_STAR') return { key: 'fixedLot', val: cfg.params.MOD_OB_STAR?.fixedLot ?? 0 };
  return { key: 'baseLot', val: cfg.params[mod]?.baseLot ?? 0.01 };
}

/* ---------- MAIN RENDER ---------- */
function renderDashboard(data) {
  const { pairId = activePairId, config: cfg, telemetry: tel, equityCurve, eaOnline, eaLastSeenSec } = data;
  const activeMod = tel?.activeModule || cfg.targetModule;
  const cur = getCurrencyInfo(tel?.accountCurrency);

  // Header Badge
  const badge = $('acct-type-badge');
  badge.textContent = cur.label;
  badge.className = `acct-pill ${cur.cls}`;

  // Signals & Market
  $('signal-bars').classList.toggle('online', Boolean(eaOnline));
  $('pill-xau').classList.toggle('active', pairId === 'XAUUSD');
  $('pill-btc').classList.toggle('active', pairId === 'BTCUSD');
  if (document.activeElement !== $('quick-mode-select')) {
    $('quick-mode-select').value = cfg.targetModule;
  }

  // Hero Profit Hari Ini
  const todayPL = tel ? Number(tel.todayProfit || 0) : 0;
  const bal = tel ? Number(tel.balance || 0) : 0;
  const startBal = tel && tel.startBalance > 0 ? Number(tel.startBalance) : (bal || 1);
  const todayPct = startBal > 0 ? (todayPL / startBal) * 100 : 0;
  const plEl = $('val-today-pl');
  plEl.textContent = maskIfHidden(fmtSignedMoney(todayPL, cur.decimals));
  plEl.className = `hero-num ${todayPL > 0 ? 'pos' : (todayPL < 0 ? 'neg' : 'neutral')}`;
  $('val-today-cur').textContent = cur.code;
  const pctEl = $('val-today-pct');
  pctEl.textContent = `(${todayPct > 0 ? '+' : ''}${todayPct.toFixed(2)}%)`;
  pctEl.className = `hero-pct ${todayPct > 0 ? 'pos' : (todayPct < 0 ? 'neg' : 'neutral')}`;

  // Performance Card
  const tTrades = tel ? Number(tel.todayTrades || 0) : 0;
  const tWins = tel ? Number(tel.todayWins || 0) : 0;
  const tLosses = Math.max(0, tTrades - tWins);
  const tWR = tTrades > 0 ? Math.round((tWins / tTrades) * 100) : 0;
  $('val-today-wins').textContent = String(tWins);
  $('val-today-losses').textContent = String(tLosses);
  $('val-today-wr').textContent = `${tWR}%`;

  const dd = tel ? Number(tel.drawdownPct || 0) : 0;
  const peakDD = Math.max(dd, Number(data.todayMaxDrawdownPct || 0));
  const peakLoss = Number(data.todayMaxFloatingLoss || 0);
  const maxDD = Number(cfg.equityGuard?.maxDDPct || 25);
  const egOn = Boolean(cfg.equityGuard?.enabled);
  $('val-home-dd').textContent = `${peakDD.toFixed(1)}%`;

  const flt = tel ? Number(tel.floatingPL || 0) : 0;
  const fltEl = $('val-floating');
  fltEl.textContent = `${maskIfHidden(fmtSignedMoney(flt, cur.decimals))} ${cur.code !== '--' ? cur.code : ''}`;
  fltEl.className = flt > 0 ? 'pos' : (flt < 0 ? 'neg' : 'neutral');

  const openPos = tel ? (Number(tel.openBuyCount || 0) + Number(tel.openSellCount || 0)) : 0;
  const spNow = tel ? Number(tel.spreadPoints || 0) : 0;
  const spMax = Number(cfg.maxSpreadPoints || 0);
  const spBlocked = Boolean(tel && spMax > 0 && spNow > spMax);
  $('val-open-pos').textContent = String(openPos);
  $('val-home-spread').textContent = tel ? `${spNow.toFixed(0)} pt` : '--';
  $('val-home-spread').className = spBlocked ? 'neg' : '';

  // Alerts
  const guardOn = Boolean(tel?.equityGuardTriggered || tel?.state === 'EQUITY_GUARD');
  $('guard-alert').classList.toggle('hidden', !guardOn);
  if (guardOn) $('guard-alert-reason').textContent = tel?.stateReason || 'Batas drawdown tercapai.';

  const diagEl = $('diag-banner');
  if (spBlocked) {
    diagEl.className = 'alert-strip danger';
    $('diag-banner-text').textContent = `SPREAD TINGGI (${spNow.toFixed(0)} > ${spMax.toFixed(0)}) — ORDER DITAHAN`;
  } else if (cfg.targetModule !== activeMod) {
    diagEl.className = 'alert-strip warn';
    $('diag-banner-text').textContent = `Menunggu pindah ke ${MOD_NAMES[cfg.targetModule] || cfg.targetModule} (0 posisi)`;
  } else {
    diagEl.className = 'alert-strip hidden';
  }

  // Engine MT5 Status Card
  let modeCls = 'running', modeText = 'Berjalan', dotChar = '✓';
  if (guardOn) { modeCls = 'locked'; modeText = 'Terkunci'; dotChar = '!'; }
  else if (!cfg.power) {
    modeCls = cfg.stopMode === 'HARD_LOCK' ? 'locked' : 'paused';
    modeText = cfg.stopMode === 'HARD_LOCK' ? 'Terkunci' : 'Mode Aman';
    dotChar = '⏸';
  } else if (!eaOnline) { modeCls = 'offline'; modeText = 'Menunggu'; dotChar = '•'; }

  $('radar-ring').className = `radar-ring ${modeCls}`;
  $('engine-status-text').className = `engine-state ${modeCls}`;
  $('engine-status-text').textContent = modeText;
  $('engine-check').className = `engine-dot ${modeCls}`;
  $('engine-check').textContent = dotChar;
  $('engine-bar-fill').className = `engine-bar-fill ${modeCls}`;
  $('engine-mod-line').textContent = `${MOD_NAMES[activeMod] || activeMod} · ${openPos} posisi · ${tel?.stateReason || (eaOnline ? 'Aktif' : 'Offline')}`;

  const stBtn = $('status-toggle-btn');
  if (cfg.power && !guardOn) {
    stBtn.className = 'btn-pill danger';
    stBtn.innerHTML = '&#9632; Stop';
  } else {
    stBtn.className = 'btn-green';
    stBtn.innerHTML = '&#9654; Mulai';
  }

  // Saldo Strip
  $('val-balance').textContent = tel ? `${maskIfHidden(fmtMoney(tel.balance, cur.decimals))} ${cur.code}` : '--';
  $('val-equity').textContent = tel ? `${maskIfHidden(fmtMoney(tel.equity, cur.decimals))} ${cur.code}` : '--';

  // Quick Settings (only overwrite if user isn't editing)
  $('quick-mod-badge').textContent = MOD_NAMES[cfg.targetModule] || cfg.targetModule;
  if (!quickDirty) {
    const lotObj = getActiveLotField(cfg, cfg.targetModule);
    $('q-lot').value = lotObj.val;
    $('q-spread').value = cfg.maxSpreadPoints;
    $('q-qc-layer').value = cfg.dailyTarget?.layerCloseMinLayers ?? 5;
    $('q-qc-pct').value = cfg.dailyTarget?.layerClosePct ?? 10;
  }
  $('q-auto-spread-note').textContent = `Spread saat ini: ${spNow.toFixed(0)} pts · Batas ${pairId}: ${spMax.toFixed(0)} pts`;

  // Money Management Card
  $('val-mm-target').textContent = cfg.dailyTarget?.enabled
    ? `${fmtMoney(cfg.dailyTarget.targetUSC, cur.decimals)} ${cur.code}`
    : 'Mati';
  $('val-mm-dd').textContent = egOn ? `${maxDD}%` : 'Mati';
  $('sum-pair-title').textContent = `Setelan ${pairId}`;
  $('sum-pair-sub').textContent = `${MOD_NAMES[cfg.targetModule] || cfg.targetModule} · Quick-Close ${cfg.dailyTarget?.layerCloseMinLayers ?? 5}L @ ${cfg.dailyTarget?.layerClosePct ?? 10}%`;
  $('conn-status').textContent = eaOnline
    ? `zsx_master v7.30 · data ${eaLastSeenSec} detik lalu`
    : (tel ? `zsx_master v7.30 · offline (${eaLastSeenSec}d lalu)` : 'zsx_master v7.30 · menunggu data MT5');

  // Chart Tab
  $('chart-pair-tag').textContent = pairId;
  renderEquityCurve(equityCurve);
  const allPL = tel ? Number(tel.allTimeProfit || 0) : 0;
  const allPct = startBal > 0 ? (allPL / startBal) * 100 : 0;
  const allTrades = tel ? Number(tel.allTimeTrades || 0) : 0;
  const allWins = tel ? Number(tel.allTimeWins || 0) : 0;
  const allWR = allTrades > 0 ? Math.round((allWins / allTrades) * 100) : 0;
  $('val-all-pl').textContent = maskIfHidden(fmtSignedMoney(allPL, cur.decimals));
  $('val-all-pl').className = allPL > 0 ? 'pos' : (allPL < 0 ? 'neg' : 'neutral');
  $('val-all-pct').textContent = `${allPct > 0 ? '+' : ''}${allPct.toFixed(2)}%`;
  $('val-all-pct').className = allPct > 0 ? 'pos' : (allPct < 0 ? 'neg' : 'neutral');
  $('val-all-trades').textContent = String(allTrades);
  $('val-all-meta').textContent = `Sejak ${tel?.startDate || '--'} · ${allTrades} order · menang ${allWR}%`;
  $('val-dd-text').textContent = `${dd.toFixed(1)}% / ${egOn ? `${maxDD}%` : 'OFF'}`;
  renderDdBars(dd, maxDD, egOn);
  const lossTxt = peakLoss < 0 ? ` (${fmtSignedMoney(peakLoss, cur.decimals)} ${cur.code})` : '';
  $('val-dd-peak').textContent = `${peakDD.toFixed(1)}%${lossTxt}`;
  $('val-spread').textContent = tel ? `${spNow.toFixed(0)} / ${spMax > 0 ? spMax.toFixed(0) : 'OFF'} pts` : '-- pts';
  renderSessionBars(cfg.schedule);

  // Trade Tab
  const isStopMod = activeMod === 'MOD_STOP_BREAKOUT';
  const isLimLike = activeMod === 'MOD_LIMIT_BOUNCE' || activeMod === 'MOD_OB_STAR' || activeMod === 'MOD_MACD_ZONE';
  $('engine-title').textContent = MOD_NAMES[activeMod] || 'Posisi & Order';
  const cd = tel ? Number(tel.cooldownLeftSec || 0) : 0;
  $('val-cooldown').textContent = cd > 0 ? `JEDA ${cd}d` : 'SIAP';
  $('pending-grid').classList.toggle('hidden', !isStopMod && !isLimLike);
  if (isStopMod || isLimLike) {
    $('lbl-pending-buy').textContent = isLimLike ? 'BUY LIMIT' : 'BUY STOP';
    $('lbl-pending-sell').textContent = isLimLike ? 'SELL LIMIT' : 'SELL STOP';
    const bp = Number(isLimLike ? (tel?.buyLimitPrice || 0) : (tel?.buyStopPrice || 0));
    const sp = Number(isLimLike ? (tel?.sellLimitPrice || 0) : (tel?.sellStopPrice || 0));
    $('val-buy-stop').textContent = bp > 0 ? fmt(bp, 2) : '-';
    $('val-buy-stop').className = bp > 0 ? 'armed' : '';
    $('val-sell-stop').textContent = sp > 0 ? fmt(sp, 2) : '-';
    $('val-sell-stop').className = sp > 0 ? 'armed' : '';
  }
  const posArr = Array.isArray(tel?.activePositions) ? tel.activePositions : [];
  $('active-pos-list').innerHTML = posArr.length === 0
    ? `<div class="daily-empty">Tidak ada posisi aktif (${pairId}).</div>`
    : posArr.map((p) => {
        const cls = p.profit > 0 ? 'pos' : (p.profit < 0 ? 'neg' : 'neutral');
        return `<div class="pos-strip"><span>${p.side === 'BUY' ? '▲' : '▼'} ${p.side} ${fmt(p.lot, 2)} @ ${fmt(p.price, 2)}</span><span class="${cls}">${fmtSignedMoney(p.profit, cur.decimals)}</span></div>`;
      }).join('');

  // History Tab
  renderHistoryTab(data.dailyHistory || [], data.todayDate || '', data.activityLog || [], cur, maxDD);

  // Setting Title
  $('setting-pair-title').textContent = `Pengaturan · ${pairId}`;
}

function renderHistoryTab(history, todayDate, logs, cur, maxDD) {
  const sumEl = $('hist-summary');
  const listEl = $('daily-history-list');
  if (history.length === 0) {
    sumEl.innerHTML = '';
    listEl.innerHTML = `<div class="daily-empty">Belum ada riwayat harian. Data otomatis tercatat saat MT5 terhubung.</div>`;
  } else {
    const totalPL = history.reduce((a, d) => a + (Number(d.profit) || 0), 0);
    const peakDD = history.reduce((a, d) => Math.max(a, Number(d.maxDrawdownPct) || 0), 0);
    const winDays = history.filter((d) => Number(d.profit || 0) > 0).length;
    sumEl.innerHTML = `
      <div class="stat-box"><span>Total (${history.length}h)</span><strong class="${totalPL > 0 ? 'pos' : (totalPL < 0 ? 'neg' : '')}">${fmtSignedMoney(totalPL, cur.decimals)}</strong></div>
      <div class="stat-box"><span>Hari Profit</span><strong class="pos">${winDays}/${history.length}</strong></div>
      <div class="stat-box"><span>DD Tertinggi</span><strong class="${peakDD >= maxDD * 0.8 ? 'neg' : 'amber'}">${peakDD.toFixed(1)}%</strong></div>
    `;
    const head = `<div class="daily-head"><span>TANGGAL</span><span>PROFIT</span><span>MAX DD</span><span>ORDER/WR</span></div>`;
    listEl.innerHTML = head + history.map((d) => {
      const pl = Number(d.profit || 0);
      const ddV = Number(d.maxDrawdownPct || 0);
      const tr = Number(d.trades || 0);
      const wr = tr > 0 ? Math.round((Number(d.wins || 0) / tr) * 100) : 0;
      return `<div class="daily-row ${d.date === todayDate ? 'today' : ''}">
        <span>${fmtShortDate(d.date)}${d.date === todayDate ? ' *' : ''}</span>
        <span class="${pl > 0 ? 'pos' : (pl < 0 ? 'neg' : '')}">${fmtSignedMoney(pl, cur.decimals)}</span>
        <span class="${ddV >= maxDD * 0.8 ? 'neg' : (ddV > 0 ? 'amber' : '')}">${ddV.toFixed(1)}%</span>
        <span>${tr} · ${wr}%</span>
      </div>`;
    }).join('');
  }

  const logWrap = $('activity-log-list');
  if (!Array.isArray(logs) || logs.length === 0) {
    logWrap.innerHTML = `<div class="daily-empty">Belum ada aktivitas.</div>`;
  } else {
    logWrap.innerHTML = logs.slice(0, 15).map((l) => {
      const t = l.time ? new Date(l.time).toLocaleTimeString('id-ID', { hour12: false }) : '--';
      return `<div class="log-row"><small>${t}</small>${l.message || ''}</div>`;
    }).join('');
  }
}

/* ---------- SETTINGS FORMS (USED IN SETTING TAB & MODAL) ---------- */
function buildSettingsContent(tab) {
  const cfg = currentState.config;
  const cur = getCurrencyInfo(currentState.telemetry?.accountCurrency);
  const sb = cfg.params.MOD_STOP_BREAKOUT || {};
  const lb = cfg.params.MOD_LIMIT_BOUNCE || {};
  const r9 = cfg.params.MOD_RSI_99_9 || {};
  const zn = cfg.params.MOD_RSI_ZONE || {};
  const mc = cfg.params.MOD_MACD_ZONE || {};
  const ob = cfg.params.MOD_OB_STAR || {};
  const gr = cfg.params.MOD_GILINGAN_RECOVERY || {};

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

  let body = '';
  if (tab === 'engine') {
    body = `<form id="f-engine">
      <label class="toggle-row"><span>Jadikan Stop Grid Mesin Utama</span><input type="checkbox" name="useStop" ${cfg.targetModule === 'MOD_STOP_BREAKOUT' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT PER ORDER</label><input type="number" step="any" min="0.01" class="input-ui" name="lotSize" value="${sb.lotSize ?? 0.01}" required /></div>
        <div><label class="field-label">LAYER PER SISI</label><input type="number" step="1" min="1" max="30" class="input-ui" name="layersPerSide" value="${sb.layersPerSide ?? 10}" required /></div>
        <div><label class="field-label">OFFSET #1 (PIPS)</label><input type="number" step="any" min="0.5" class="input-ui" name="entryOffsetPips" value="${sb.entryOffsetPips ?? 5}" required /></div>
        <div><label class="field-label">STEP GRID (PIPS)</label><input type="number" step="any" min="0.5" class="input-ui" name="gridStepPips" value="${sb.gridStepPips ?? 3}" required /></div>
        <div><label class="field-label">SL/ORDER (0=OFF)</label><input type="number" step="any" min="0" class="input-ui" name="stopLossPips" value="${sb.stopLossPips ?? 0}" required /></div>
        <div><label class="field-label">TP/ORDER (0=OFF)</label><input type="number" step="any" min="0" class="input-ui" name="takeProfitPips" value="${sb.takeProfitPips ?? 0}" required /></div>
        <div><label class="field-label">BASKET TP (${cur.code})</label><input type="number" step="any" min="0" class="input-ui" name="basketTpMoney" value="${sb.basketTpMoney ?? 0}" required /></div>
        <div><label class="field-label">BASKET SL (${cur.code})</label><input type="number" step="any" min="0" class="input-ui" name="basketSlMoney" value="${sb.basketSlMoney ?? 0}" required /></div>
        <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="trailStartPips" value="${sb.trailStartPips ?? 8}" required /></div>
        <div><label class="field-label">KUNCI BE (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="beLockPips" value="${sb.beLockPips ?? 2}" required /></div>
        <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="trailStepPips" value="${sb.trailStepPips ?? 4}" required /></div>
        <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" class="input-ui" name="cooldownSec" value="${sb.cooldownSec ?? 10}" required /></div>
        <div><label class="field-label">EXPIRE GRID (DTK)</label><input type="number" step="1" min="0" class="input-ui" name="maxPendingAgeSec" value="${sb.maxPendingAgeSec ?? 180}" required /></div>
        <div><label class="field-label">H1 OPEN (MENIT)</label><input type="number" step="1" min="0" max="58" class="input-ui" name="h1OpenMinute" value="${sb.h1OpenMinute ?? 1}" required /></div>
        <div><label class="field-label">H1 CLOSE (MENIT)</label><input type="number" step="1" min="1" max="59" class="input-ui" name="h1CloseMinute" value="${sb.h1CloseMinute ?? 49}" required /></div>
      </div>
      <label class="toggle-row"><span>OCO (Hapus Grid Lawan Otomatis)</span><input type="checkbox" name="ocoEnabled" ${sb.ocoEnabled !== false ? 'checked' : ''} /></label>
      <label class="toggle-row"><span>Siklus H1 (Close M${sb.h1CloseMinute ?? 49} • Open M${sb.h1OpenMinute ?? 1})</span><input type="checkbox" name="h1CycleEnabled" ${sb.h1CycleEnabled !== false ? 'checked' : ''} /></label>
      <button type="submit" class="btn-green full">Simpan Stop Grid</button>
    </form>`;
  } else if (tab === 'limit') {
    body = `<form id="f-limit">
      <label class="toggle-row"><span>Jadikan Buy/Sell Limit Mesin Utama</span><input type="checkbox" name="useLimit" ${cfg.targetModule === 'MOD_LIMIT_BOUNCE' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT TETAP</label><input type="number" step="any" min="0.01" class="input-ui" name="lotSize" value="${lb.lotSize ?? 0.01}" required /></div>
        <div><label class="field-label">JARAK ORDER (PIPS)</label><input type="number" step="any" min="1" class="input-ui" name="entryOffsetPips" value="${lb.entryOffsetPips ?? 15}" required /></div>
        <div><label class="field-label">STOP LOSS (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="stopLossPips" value="${lb.stopLossPips ?? 20}" required /></div>
        <div><label class="field-label">TAKE PROFIT (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="takeProfitPips" value="${lb.takeProfitPips ?? 35}" required /></div>
        <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="trailStartPips" value="${lb.trailStartPips ?? 12}" required /></div>
        <div><label class="field-label">KUNCI BE (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="beLockPips" value="${lb.beLockPips ?? 3}" required /></div>
        <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="0" class="input-ui" name="trailStepPips" value="${lb.trailStepPips ?? 8}" required /></div>
        <div><label class="field-label">JEDA ORDER (DTK)</label><input type="number" step="1" min="0" class="input-ui" name="cooldownSec" value="${lb.cooldownSec ?? 15}" required /></div>
        <div><label class="field-label">MAKS ORDER/HARI</label><input type="number" step="1" min="0" class="input-ui" name="maxTradesPerDay" value="${lb.maxTradesPerDay ?? 0}" required /></div>
        <div><label class="field-label">EXPIRE (DTK)</label><input type="number" step="1" min="0" class="input-ui" name="maxPendingAgeSec" value="${lb.maxPendingAgeSec ?? 180}" required /></div>
      </div>
      <label class="toggle-row"><span>OCO (Hapus Lawan Otomatis)</span><input type="checkbox" name="ocoEnabled" ${lb.ocoEnabled ? 'checked' : ''} /></label>
      <label class="toggle-row"><span>Pending Ikuti Harga Otomatis</span><input type="checkbox" name="followPrice" ${lb.followPrice ? 'checked' : ''} /></label>
      <button type="submit" class="btn-green full">Simpan Buy/Sell Limit</button>
    </form>`;
  } else if (tab === 'r9') {
    body = `<form id="f-r9">
      <label class="toggle-row"><span>Jadikan RSI 99-9 Mesin Utama</span><input type="checkbox" name="useR9" ${cfg.targetModule === 'MOD_RSI_99_9' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT PER POSISI</label><input type="number" step="any" min="0.01" class="input-ui" name="baseLot" value="${r9.baseLot ?? 0.01}" required /></div>
        <div><label class="field-label">TF RSI</label><select class="select-ui" name="timeframeMinutes">${[1,5,15,30,60,240].map((tf) => `<option value="${tf}" ${r9.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
        <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" class="input-ui" name="rsiPeriod" value="${r9.rsiPeriod ?? 3}" required /></div>
        <div><label class="field-label">MAKS LAYER</label><input type="number" step="1" min="1" max="30" class="input-ui" name="maxLayers" value="${r9.maxLayers ?? 5}" required /></div>
        <div><label class="field-label">RSI BUY #1</label><input type="number" step="any" min="1" max="99" class="input-ui" name="rsiBuyLevel" value="${r9.rsiBuyLevel ?? 5}" required /></div>
        <div><label class="field-label">RSI BUY #2</label><input type="number" step="any" min="0.1" max="99" class="input-ui" name="rsiBuyReentryLevel" value="${r9.rsiBuyReentryLevel ?? 1}" required /></div>
        <div><label class="field-label">RSI RESET</label><input type="number" step="any" min="1" max="99" class="input-ui" name="rsiResetLevel" value="${r9.rsiResetLevel ?? 50}" required /></div>
        <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" class="input-ui" name="cooldownSec" value="${r9.cooldownSec ?? 3}" required /></div>
        <div><label class="field-label">RSI SELL #1</label><input type="number" step="any" min="1" max="99" class="input-ui" name="rsiSellLevel" value="${r9.rsiSellLevel ?? 95}" required /></div>
        <div><label class="field-label">RSI SELL #2</label><input type="number" step="any" min="1" max="99.9" class="input-ui" name="rsiSellReentryLevel" value="${r9.rsiSellReentryLevel ?? 99}" required /></div>
        <div><label class="field-label">HOOK PANTUL</label><input type="number" step="any" min="0" max="20" class="input-ui" name="rsiHookDelta" value="${r9.rsiHookDelta ?? 2}" required /></div>
        <div><label class="field-label">JEDA LAYER (DTK)</label><input type="number" step="1" min="0" max="600" class="input-ui" name="layerCooldownSec" value="${r9.layerCooldownSec ?? 60}" required /></div>
        <div><label class="field-label">STEP AWAL (USD)</label><input type="number" step="any" min="0.05" class="input-ui" name="layerStepUSD" value="${r9.layerStepUSD ?? 0.55}" required /></div>
        <div><label class="field-label">PENGALI STEP (x)</label><input type="number" step="any" min="1" max="3" class="input-ui" name="stepMultiplier" value="${r9.stepMultiplier ?? 1.5}" required /></div>
        <div><label class="field-label">DEEP STEP (USD)</label><input type="number" step="any" min="0" class="input-ui" name="deepStepUSD" value="${r9.deepStepUSD ?? 2.5}" required /></div>
        <div><label class="field-label">MULAI TRAIL (PIPS)</label><input type="number" step="any" min="1" class="input-ui" name="trailStartPips" value="${r9.trailStartPips ?? 10}" required /></div>
        <div><label class="field-label">JARAK TRAIL (PIPS)</label><input type="number" step="any" min="1" class="input-ui" name="trailDistancePips" value="${r9.trailDistancePips ?? 5}" required /></div>
      </div>
      <button type="submit" class="btn-green full">Simpan RSI 99-9</button>
    </form>`;
  } else if (tab === 'zone') {
    body = `<form id="f-zone">
      <label class="toggle-row"><span>Jadikan RSI Zone 15/85 Mesin Utama</span><input type="checkbox" name="useZone" ${cfg.targetModule === 'MOD_RSI_ZONE' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT PER LAYER</label><input type="number" step="any" min="0.01" class="input-ui" name="baseLot" value="${zn.baseLot ?? 0.01}" required /></div>
        <div><label class="field-label">TF RSI</label><select class="select-ui" name="timeframeMinutes">${[1,5,15,30,60,240].map((tf) => `<option value="${tf}" ${zn.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
        <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" max="100" class="input-ui" name="rsiPeriod" value="${zn.rsiPeriod ?? 14}" required /></div>
        <div><label class="field-label">TP GARIS TENGAH</label><input type="number" step="any" min="20" max="80" class="input-ui" name="tpLevel" value="${zn.tpLevel ?? 50}" required /></div>
        <div><label class="field-label">ZONA BUY (&le;15)</label><input type="number" step="any" min="1" max="49" class="input-ui" name="buyLevel" value="${zn.buyLevel ?? 15}" required /></div>
        <div><label class="field-label">FULL BUY (&le;10)</label><input type="number" step="any" min="0.5" max="49" class="input-ui" name="fullBuyLevel" value="${zn.fullBuyLevel ?? 10}" required /></div>
        <div><label class="field-label">ZONA SELL (&ge;85)</label><input type="number" step="any" min="51" max="99" class="input-ui" name="sellLevel" value="${zn.sellLevel ?? 85}" required /></div>
        <div><label class="field-label">FULL SELL (&ge;90)</label><input type="number" step="any" min="51" max="99.5" class="input-ui" name="fullSellLevel" value="${zn.fullSellLevel ?? 90}" required /></div>
        <div><label class="field-label">MAKS NORMAL</label><input type="number" step="1" min="1" max="30" class="input-ui" name="maxNormalLayers" value="${zn.maxNormalLayers ?? 4}" required /></div>
        <div><label class="field-label">MAKS FULL</label><input type="number" step="1" min="1" max="30" class="input-ui" name="maxTotalLayers" value="${zn.maxTotalLayers ?? 8}" required /></div>
        <div><label class="field-label">STEP LAYER (USD)</label><input type="number" step="any" min="0.05" class="input-ui" name="layerStepUSD" value="${zn.layerStepUSD ?? 1}" required /></div>
        <div><label class="field-label">JEDA LAYER (DTK)</label><input type="number" step="1" min="0" max="600" class="input-ui" name="layerCooldownSec" value="${zn.layerCooldownSec ?? 15}" required /></div>
        <div><label class="field-label">MIN PROFIT TP</label><input type="number" step="any" min="0" class="input-ui" name="minProfitMoney" value="${zn.minProfitMoney ?? 0}" required /></div>
        <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" max="300" class="input-ui" name="cooldownSec" value="${zn.cooldownSec ?? 5}" required /></div>
      </div>
      <button type="submit" class="btn-green full">Simpan RSI Zone</button>
    </form>`;
  } else if (tab === 'macd') {
    body = `<form id="f-macd">
      <label class="toggle-row"><span>Jadikan MACD 5/10/85/90 Mesin Utama</span><input type="checkbox" name="useMacd" ${cfg.targetModule === 'MOD_MACD_ZONE' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT PER ORDER</label><input type="number" step="any" min="0.01" class="input-ui" name="baseLot" value="${mc.baseLot ?? 0.01}" required /></div>
        <div><label class="field-label">TF MACD</label><select class="select-ui" name="timeframeMinutes">${[1,5,15,30,60,240].map((tf) => `<option value="${tf}" ${mc.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
        <div><label class="field-label">FAST EMA</label><input type="number" step="1" min="2" max="100" class="input-ui" name="fastEMA" value="${mc.fastEMA ?? 12}" required /></div>
        <div><label class="field-label">SLOW EMA</label><input type="number" step="1" min="3" max="200" class="input-ui" name="slowEMA" value="${mc.slowEMA ?? 26}" required /></div>
        <div><label class="field-label">SIGNAL SMA</label><input type="number" step="1" min="2" max="100" class="input-ui" name="signalSMA" value="${mc.signalSMA ?? 9}" required /></div>
        <div><label class="field-label">LOOKBACK SKALA</label><input type="number" step="1" min="20" max="500" class="input-ui" name="normBars" value="${mc.normBars ?? 120}" required /></div>
        <div><label class="field-label">GARIS BUY (&le;10)</label><input type="number" step="any" min="1" max="49" class="input-ui" name="buyLevel" value="${mc.buyLevel ?? 10}" required /></div>
        <div><label class="field-label">BUY DALAM (&le;5)</label><input type="number" step="any" min="0.5" max="49" class="input-ui" name="deepBuyLevel" value="${mc.deepBuyLevel ?? 5}" required /></div>
        <div><label class="field-label">GARIS SELL (&ge;85)</label><input type="number" step="any" min="51" max="99" class="input-ui" name="sellLevel" value="${mc.sellLevel ?? 85}" required /></div>
        <div><label class="field-label">SELL DALAM (&ge;90)</label><input type="number" step="any" min="51" max="99.5" class="input-ui" name="deepSellLevel" value="${mc.deepSellLevel ?? 90}" required /></div>
        <div><label class="field-label">GARIS TP (50)</label><input type="number" step="any" min="20" max="80" class="input-ui" name="tpLevel" value="${mc.tpLevel ?? 50}" required /></div>
        <div><label class="field-label">JML LIMIT</label><input type="number" step="1" min="0" max="15" class="input-ui" name="limitLayers" value="${mc.limitLayers ?? 4}" required /></div>
        <div><label class="field-label">STEP LIMIT (USD)</label><input type="number" step="any" min="0.05" class="input-ui" name="limitStepUSD" value="${mc.limitStepUSD ?? 1}" required /></div>
        <div><label class="field-label">MAKS LAYER</label><input type="number" step="1" min="1" max="30" class="input-ui" name="maxTotalLayers" value="${mc.maxTotalLayers ?? 10}" required /></div>
        <div><label class="field-label">MIN PROFIT TP</label><input type="number" step="any" min="0" class="input-ui" name="minProfitMoney" value="${mc.minProfitMoney ?? 0}" required /></div>
        <div><label class="field-label">JEDA CLOSE (DTK)</label><input type="number" step="1" min="0" max="300" class="input-ui" name="cooldownSec" value="${mc.cooldownSec ?? 5}" required /></div>
      </div>
      <button type="submit" class="btn-green full">Simpan MACD Zone</button>
    </form>`;
  } else if (tab === 'ob') {
    body = `<form id="f-ob">
      <label class="toggle-row"><span>Jadikan OB Star (SMC) Mesin Utama</span><input type="checkbox" name="useOb" ${cfg.targetModule === 'MOD_OB_STAR' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">TF ANALISIS</label><select class="select-ui" name="timeframeMinutes">${[1,5,15,30,60,240].map((tf) => `<option value="${tf}" ${ob.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
        <div><label class="field-label">MIN BINTANG (1-3)</label><input type="number" step="1" min="1" max="3" class="input-ui" name="minStars" value="${ob.minStars ?? 2}" required /></div>
        <div><label class="field-label">PANJANG SWING</label><input type="number" step="1" min="1" max="20" class="input-ui" name="swingLen" value="${ob.swingLen ?? 5}" required /></div>
        <div><label class="field-label">LOOKBACK BAR</label><input type="number" step="1" min="50" max="500" class="input-ui" name="lookbackBars" value="${ob.lookbackBars ?? 200}" required /></div>
        <div><label class="field-label">RISK (% BALANCE)</label><input type="number" step="any" min="0.1" max="10" class="input-ui" name="riskPct" value="${ob.riskPct ?? 1}" required /></div>
        <div><label class="field-label">FIXED LOT (0=RISK%)</label><input type="number" step="any" min="0" class="input-ui" name="fixedLot" value="${ob.fixedLot ?? 0}" required /></div>
        <div><label class="field-label">MIN RR TARGET</label><input type="number" step="any" min="0.5" max="10" class="input-ui" name="minRR" value="${ob.minRR ?? 2}" required /></div>
        <div><label class="field-label">SL BUFFER (xATR)</label><input type="number" step="any" min="0" max="2" class="input-ui" name="slBufferATR" value="${ob.slBufferATR ?? 0.1}" required /></div>
        <div><label class="field-label">EXPIRE (BAR)</label><input type="number" step="1" min="1" max="200" class="input-ui" name="expiryBars" value="${ob.expiryBars ?? 32}" required /></div>
        <div><label class="field-label">BE+ SAAT R</label><input type="number" step="any" min="0" max="10" class="input-ui" name="beAtRR" value="${ob.beAtRR ?? 1}" required /></div>
      </div>
      <label class="toggle-row"><span>Fallback TP minRR saat ATH</span><input type="checkbox" name="rrFallback" ${ob.rrFallback !== false ? 'checked' : ''} /></label>
      <button type="submit" class="btn-green full">Simpan OB Star</button>
    </form>`;
  } else if (tab === 'giling') {
    body = `<form id="f-giling">
      <label class="toggle-row"><span>Jadikan Gilingan Recovery Mesin Utama</span><input type="checkbox" name="useGil" ${cfg.targetModule === 'MOD_GILINGAN_RECOVERY' ? 'checked' : ''} /></label>
      <div class="form-grid-2">
        <div><label class="field-label">LOT AWAL</label><input type="number" step="any" min="0.01" class="input-ui" name="baseLot" value="${gr.baseLot ?? 0.01}" required /></div>
        <div><label class="field-label">TF RSI</label><select class="select-ui" name="timeframeMinutes">${[1,5,15,30,60,240].map((tf) => `<option value="${tf}" ${gr.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
        <div><label class="field-label">PERIODE RSI</label><input type="number" step="1" min="2" class="input-ui" name="rsiPeriod" value="${gr.rsiPeriod ?? 3}" required /></div>
        <div><label class="field-label">MAKS LAYER</label><input type="number" step="1" min="1" class="input-ui" name="maxLayers" value="${gr.maxLayers ?? 5}" required /></div>
        <div><label class="field-label">RSI BUY</label><input type="number" step="any" class="input-ui" name="rsiBuyLevel" value="${gr.rsiBuyLevel ?? 20}" required /></div>
        <div><label class="field-label">RSI SELL</label><input type="number" step="any" class="input-ui" name="rsiSellLevel" value="${gr.rsiSellLevel ?? 75}" required /></div>
        <div><label class="field-label">OFFSET (PIPS)</label><input type="number" step="any" min="1" class="input-ui" name="pendingOffsetPips" value="${gr.pendingOffsetPips ?? 5}" required /></div>
        <div><label class="field-label">STEP NORMAL (USD)</label><input type="number" step="any" class="input-ui" name="layerStepUSD" value="${gr.layerStepUSD ?? 0.55}" required /></div>
        <div><label class="field-label">STEP REC (USD)</label><input type="number" step="any" class="input-ui" name="recoveryLayerStepUSD" value="${gr.recoveryLayerStepUSD ?? 1.1}" required /></div>
        <div><label class="field-label">MAKS LOT</label><input type="number" step="any" class="input-ui" name="maxLot" value="${gr.maxLot ?? 1}" required /></div>
        <div><label class="field-label">CUT LOSS (USD)</label><input type="number" step="any" class="input-ui" name="cutLossStepUSD" value="${gr.cutLossStepUSD ?? 1.1}" required /></div>
        <div><label class="field-label">PEMICU REC (PIPS)</label><input type="number" step="any" class="input-ui" name="recoveryTriggerPips" value="${gr.recoveryTriggerPips ?? 6}" required /></div>
        <div><label class="field-label">TP BERSIH (PIPS)</label><input type="number" step="any" class="input-ui" name="tpPips" value="${gr.tpPips ?? 10}" required /></div>
        <div><label class="field-label">KUNCI SL+ (PIPS)</label><input type="number" step="any" class="input-ui" name="slPlusLockPips" value="${gr.slPlusLockPips ?? 2}" required /></div>
        <div><label class="field-label">TRAIL SL+ (PIPS)</label><input type="number" step="any" class="input-ui" name="slPlusTrailPips" value="${gr.slPlusTrailPips ?? 4}" required /></div>
      </div>
      <button type="submit" class="btn-green full">Simpan Gilingan Recovery</button>
    </form>`;
  } else {
    body = `<form id="f-guard">
      <div class="form-grid-2">
        <div><label class="field-label">MAKS SPREAD (PTS)</label><input type="number" step="1" min="0" class="input-ui" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required /></div>
        <div><label class="field-label">TARGET HARIAN (${cur.code})</label><input type="number" step="any" min="10" class="input-ui" name="targetUSC" value="${cfg.dailyTarget.targetUSC}" required /></div>
        <div><label class="field-label">MAKS DD RISIKO (%)</label><input type="number" step="any" min="1" max="95" class="input-ui" name="maxDDPct" value="${cfg.equityGuard.maxDDPct}" required /></div>
        <div><label class="field-label">AKSI PROTEKSI</label><select class="select-ui" name="action"><option value="CLOSE_AND_LOCK" ${cfg.equityGuard.action === 'CLOSE_AND_LOCK' ? 'selected' : ''}>Tutup &amp; Kunci</option><option value="HARD_LOCK_ONLY" ${cfg.equityGuard.action === 'HARD_LOCK_ONLY' ? 'selected' : ''}>Kunci Saja</option></select></div>
        <div><label class="field-label">QUICK-CLOSE LAYER</label><input type="number" step="1" min="0" max="30" class="input-ui" name="layerCloseMinLayers" value="${cfg.dailyTarget.layerCloseMinLayers ?? 5}" required /></div>
        <div><label class="field-label">QUICK-CLOSE (%)</label><input type="number" step="any" min="0" max="100" class="input-ui" name="layerClosePct" value="${cfg.dailyTarget.layerClosePct ?? 10}" required /></div>
        <div><label class="field-label">JAM MULAI</label><input type="time" class="input-ui" name="startTime" value="${cfg.schedule.startTime}" required /></div>
        <div><label class="field-label">JAM SELESAI</label><input type="time" class="input-ui" name="endTime" value="${cfg.schedule.endTime}" required /></div>
      </div>
      <label class="toggle-row"><span>Aktifkan Proteksi Risiko (Max DD)</span><input type="checkbox" name="guardOn" ${cfg.equityGuard.enabled ? 'checked' : ''} /></label>
      <label class="toggle-row"><span>Aktifkan Target Profit Harian</span><input type="checkbox" name="targetOn" ${cfg.dailyTarget.enabled ? 'checked' : ''} /></label>
      <label class="toggle-row"><span>Aktifkan Filter Jadwal Sesi</span><input type="checkbox" name="schedOn" ${cfg.schedule.enabled ? 'checked' : ''} /></label>
      <button type="submit" class="btn-green full">Simpan Proteksi Risiko</button>
    </form>`;
  }

  return tabsHtml + body;
}

function bindSettingsHandlers(container, onDone) {
  const pairId = currentState.pairId || activePairId;
  const cfg = currentState.config;
  const sb = cfg.params.MOD_STOP_BREAKOUT || {};
  const lb = cfg.params.MOD_LIMIT_BOUNCE || {};
  const r9 = cfg.params.MOD_RSI_99_9 || {};
  const zn = cfg.params.MOD_RSI_ZONE || {};
  const mc = cfg.params.MOD_MACD_ZONE || {};
  const ob = cfg.params.MOD_OB_STAR || {};
  const gr = cfg.params.MOD_GILINGAN_RECOVERY || {};

  container.querySelectorAll('.m-tab').forEach((btn) => {
    btn.onclick = () => {
      activeSettingTab = btn.dataset.t;
      if (onDone === 'modal') openSettingsModal(activeSettingTab);
      else renderInlineSettings(activeSettingTab);
    };
  });

  const wire = (id, fn) => {
    const form = container.querySelector(id);
    if (!form) return;
    form.onsubmit = async (ev) => {
      ev.preventDefault();
      await fn(new FormData(form));
      if (onDone === 'modal') closeModal();
    };
  };

  wire('#f-engine', async (f) => {
    const patch = { params: { MOD_STOP_BREAKOUT: {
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
    }}};
    if (f.get('useStop')) patch.targetModule = 'MOD_STOP_BREAKOUT';
    await patchConfig(patch, `[${pairId}] Stop Grid disimpan!`);
  });

  wire('#f-limit', async (f) => {
    const patch = { params: { MOD_LIMIT_BOUNCE: {
      lotSize: parseNum(f.get('lotSize'), lb.lotSize ?? 0.01),
      entryOffsetPips: parseNum(f.get('entryOffsetPips'), lb.entryOffsetPips ?? 15),
      stopLossPips: parseNum(f.get('stopLossPips'), lb.stopLossPips ?? 20),
      takeProfitPips: parseNum(f.get('takeProfitPips'), lb.takeProfitPips ?? 35),
      trailStartPips: parseNum(f.get('trailStartPips'), lb.trailStartPips ?? 12),
      beLockPips: parseNum(f.get('beLockPips'), lb.beLockPips ?? 3),
      trailStepPips: parseNum(f.get('trailStepPips'), lb.trailStepPips ?? 8),
      cooldownSec: Math.round(parseNum(f.get('cooldownSec'), lb.cooldownSec ?? 15)),
      maxTradesPerDay: Math.round(parseNum(f.get('maxTradesPerDay'), lb.maxTradesPerDay ?? 0)),
      maxPendingAgeSec: Math.round(parseNum(f.get('maxPendingAgeSec'), lb.maxPendingAgeSec ?? 180)),
      ocoEnabled: Boolean(f.get('ocoEnabled')),
      followPrice: Boolean(f.get('followPrice'))
    }}};
    if (f.get('useLimit')) patch.targetModule = 'MOD_LIMIT_BOUNCE';
    await patchConfig(patch, `[${pairId}] Buy/Sell Limit disimpan!`);
  });

  wire('#f-r9', async (f) => {
    const patch = { params: { MOD_RSI_99_9: {
      baseLot: parseNum(f.get('baseLot'), r9.baseLot ?? 0.01),
      timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), r9.timeframeMinutes ?? 1)),
      rsiPeriod: Math.round(parseNum(f.get('rsiPeriod'), r9.rsiPeriod ?? 3)),
      maxLayers: Math.round(parseNum(f.get('maxLayers'), r9.maxLayers ?? 5)),
      rsiBuyLevel: parseNum(f.get('rsiBuyLevel'), r9.rsiBuyLevel ?? 5),
      rsiBuyReentryLevel: parseNum(f.get('rsiBuyReentryLevel'), r9.rsiBuyReentryLevel ?? 1),
      rsiResetLevel: parseNum(f.get('rsiResetLevel'), r9.rsiResetLevel ?? 50),
      rsiSellLevel: parseNum(f.get('rsiSellLevel'), r9.rsiSellLevel ?? 95),
      rsiSellReentryLevel: parseNum(f.get('rsiSellReentryLevel'), r9.rsiSellReentryLevel ?? 99),
      rsiHookDelta: parseNum(f.get('rsiHookDelta'), r9.rsiHookDelta ?? 2),
      layerStepUSD: parseNum(f.get('layerStepUSD'), r9.layerStepUSD ?? 0.55),
      stepMultiplier: parseNum(f.get('stepMultiplier'), r9.stepMultiplier ?? 1.5),
      deepStepUSD: parseNum(f.get('deepStepUSD'), r9.deepStepUSD ?? 2.5),
      layerCooldownSec: Math.round(parseNum(f.get('layerCooldownSec'), r9.layerCooldownSec ?? 60)),
      trailStartPips: parseNum(f.get('trailStartPips'), r9.trailStartPips ?? 10),
      trailDistancePips: parseNum(f.get('trailDistancePips'), r9.trailDistancePips ?? 5),
      cooldownSec: Math.round(parseNum(f.get('cooldownSec'), r9.cooldownSec ?? 3))
    }}};
    if (f.get('useR9')) patch.targetModule = 'MOD_RSI_99_9';
    await patchConfig(patch, `[${pairId}] RSI 99-9 disimpan!`);
  });

  wire('#f-zone', async (f) => {
    const patch = { params: { MOD_RSI_ZONE: {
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
    }}};
    if (f.get('useZone')) patch.targetModule = 'MOD_RSI_ZONE';
    await patchConfig(patch, `[${pairId}] RSI Zone disimpan!`);
  });

  wire('#f-macd', async (f) => {
    const patch = { params: { MOD_MACD_ZONE: {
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
    }}};
    if (f.get('useMacd')) patch.targetModule = 'MOD_MACD_ZONE';
    await patchConfig(patch, `[${pairId}] MACD Zone disimpan!`);
  });

  wire('#f-ob', async (f) => {
    const patch = { params: { MOD_OB_STAR: {
      timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), ob.timeframeMinutes ?? 15)),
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
    }}};
    if (f.get('useOb')) patch.targetModule = 'MOD_OB_STAR';
    await patchConfig(patch, `[${pairId}] OB Star disimpan!`);
  });

  wire('#f-giling', async (f) => {
    const patch = { params: { MOD_GILINGAN_RECOVERY: {
      baseLot: parseNum(f.get('baseLot'), gr.baseLot ?? 0.01),
      timeframeMinutes: Math.round(parseNum(f.get('timeframeMinutes'), gr.timeframeMinutes ?? 1)),
      rsiPeriod: Math.round(parseNum(f.get('rsiPeriod'), gr.rsiPeriod ?? 3)),
      maxLayers: Math.round(parseNum(f.get('maxLayers'), gr.maxLayers ?? 5)),
      rsiBuyLevel: parseNum(f.get('rsiBuyLevel'), gr.rsiBuyLevel ?? 20),
      rsiSellLevel: parseNum(f.get('rsiSellLevel'), gr.rsiSellLevel ?? 75),
      pendingOffsetPips: parseNum(f.get('pendingOffsetPips'), gr.pendingOffsetPips ?? 5),
      layerStepUSD: parseNum(f.get('layerStepUSD'), gr.layerStepUSD ?? 0.55),
      recoveryLayerStepUSD: parseNum(f.get('recoveryLayerStepUSD'), gr.recoveryLayerStepUSD ?? 1.1),
      maxLot: parseNum(f.get('maxLot'), gr.maxLot ?? 1),
      cutLossStepUSD: parseNum(f.get('cutLossStepUSD'), gr.cutLossStepUSD ?? 1.1),
      recoveryTriggerPips: parseNum(f.get('recoveryTriggerPips'), gr.recoveryTriggerPips ?? 6),
      tpPips: parseNum(f.get('tpPips'), gr.tpPips ?? 10),
      slPlusLockPips: parseNum(f.get('slPlusLockPips'), gr.slPlusLockPips ?? 2),
      slPlusTrailPips: parseNum(f.get('slPlusTrailPips'), gr.slPlusTrailPips ?? 4),
      cooldownSec: gr.cooldownSec ?? 3
    }}};
    if (f.get('useGil')) patch.targetModule = 'MOD_GILINGAN_RECOVERY';
    await patchConfig(patch, `[${pairId}] Gilingan Recovery disimpan!`);
  });

  wire('#f-guard', async (f) => {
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
    }, `[${pairId}] Proteksi risiko disimpan!`);
  });
}

function renderInlineSettings(tab = activeSettingTab) {
  if (!currentState) return;
  activeSettingTab = tab;
  const host = $('inline-settings-host');
  host.innerHTML = buildSettingsContent(tab);
  bindSettingsHandlers(host, 'inline');
}

/* ---------- MODALS ---------- */
function openModal(title, html, bind) {
  $('modal-title').textContent = title;
  $('modal-body').innerHTML = html;
  $('modal-overlay').classList.remove('hidden');
  if (typeof bind === 'function') bind($('modal-body'));
}
function closeModal() { $('modal-overlay').classList.add('hidden'); }

function openSettingsModal(tab = 'guard') {
  if (!currentState) return;
  activeSettingTab = tab;
  openModal(`PENGATURAN · ${currentState.pairId || activePairId}`, buildSettingsContent(tab), (b) => {
    bindSettingsHandlers(b, 'modal');
  });
}

function openConnectModal() {
  const info = currentState?.connectionInfo || { serverUrl: window.location.origin, maskedApiKey: '****' };
  openModal('INFO SINKRON MT5', `
    <div><label class="field-label">InpServerUrl</label><div class="code-block">${info.serverUrl}</div></div>
    <div><label class="field-label">InpApiKey</label><div class="code-block">${info.maskedApiKey}</div></div>
    <p class="helper-note">Pastikan URL di atas sudah ditambahkan ke <strong>Tools → Options → Expert Advisors → Allow WebRequest</strong> di MT5. Gunakan EA <strong>ZSX_MasterEA.ex5 v7.20</strong>.</p>
    <button type="button" class="btn-pill dark full" id="m-cancel">Tutup</button>
  `, (b) => { b.querySelector('#m-cancel').onclick = closeModal; });
}

function openCloseAllModal() {
  const pairId = currentState?.pairId || activePairId;
  openModal(`TUTUP SEMUA · ${pairId}`, `
    <p class="helper-note" style="border-color:rgba(255,59,48,0.5);color:#ffd0cc;">
      Hapus semua pending order dan tutup semua posisi aktif <strong>${pairId}</strong>, lalu kunci EA ke status Terkunci.
    </p>
    <div class="modal-actions">
      <button type="button" class="btn-pill dark" id="m-cancel">Batal</button>
      <button type="button" class="btn-pill danger" id="m-confirm">Tutup Semua</button>
    </div>
  `, (b) => {
    b.querySelector('#m-cancel').onclick = closeModal;
    b.querySelector('#m-confirm').onclick = async () => { await sendCommand('CLOSE_ALL'); closeModal(); };
  });
}

/* ---------- EVENTS ---------- */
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

document.querySelectorAll('.nav-item').forEach((btn) => {
  btn.addEventListener('click', () => switchNav(btn.dataset.nav));
});

$('pill-xau').addEventListener('click', () => switchPair('XAUUSD'));
$('pill-btc').addEventListener('click', () => switchPair('BTCUSD'));

$('quick-mode-select').addEventListener('change', (e) => {
  const mod = String(e.target.value);
  patchConfig({ targetModule: mod }, `Mesin beralih ke ${MOD_NAMES[mod] || mod}`);
});

$('btn-toggle-eye').addEventListener('click', () => {
  hideAmounts = !hideAmounts;
  try { localStorage.setItem('zsx_hide_amounts', hideAmounts ? '1' : '0'); } catch {}
  if (currentState) renderDashboard(currentState);
});

$('status-toggle-btn').addEventListener('click', () => {
  if (!currentState) return;
  const next = !currentState.config.power;
  patchConfig({ power: next }, next ? 'EA Berjalan' : 'EA Mode Aman');
});

$('btn-view-trade').addEventListener('click', () => switchNav('trade'));
$('btn-open-close-all').addEventListener('click', openCloseAllModal);
$('btn-trade-close-all').addEventListener('click', openCloseAllModal);
$('btn-reset-guard').addEventListener('click', () => sendCommand('RESET_GUARD'));
$('btn-open-connect').addEventListener('click', openConnectModal);
$('btn-mm-refresh').addEventListener('click', () => fetchState().then(() => showToast('Data diperbarui', 'info')));
$('btn-mm-guard').addEventListener('click', () => openSettingsModal('guard'));
$('btn-mm-target').addEventListener('click', () => openSettingsModal('guard'));
$('btn-pair-summary').addEventListener('click', () => {
  activeSettingTab = MOD_TO_TAB[currentState?.config?.targetModule] || 'engine';
  switchNav('setting');
});
$('btn-open-full-settings').addEventListener('click', () => {
  activeSettingTab = MOD_TO_TAB[currentState?.config?.targetModule] || 'engine';
  switchNav('setting');
});

// Steppers
document.querySelectorAll('.step-btn').forEach((btn) => {
  btn.addEventListener('click', () => {
    const input = $(btn.dataset.target);
    if (!input) return;
    const step = Number(btn.dataset.step || 1);
    const min = input.min !== '' ? Number(input.min) : -Infinity;
    const max = input.max !== '' ? Number(input.max) : Infinity;
    const curVal = parseNum(input.value, 0);
    const next = Math.min(max, Math.max(min, Math.round((curVal + step) * 100) / 100));
    input.value = String(next);
    quickDirty = true;
  });
});

['q-lot', 'q-spread', 'q-qc-layer', 'q-qc-pct'].forEach((id) => {
  $(id).addEventListener('input', () => { quickDirty = true; });
});

$('quick-trade-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  if (!currentState) return;
  const mod = currentState.config.targetModule;
  const lotObj = getActiveLotField(currentState.config, mod);
  const newLot = parseNum($('q-lot').value, lotObj.val);
  const patch = {
    maxSpreadPoints: Math.round(parseNum($('q-spread').value, currentState.config.maxSpreadPoints)),
    dailyTarget: {
      enabled: currentState.config.dailyTarget.enabled,
      targetUSC: currentState.config.dailyTarget.targetUSC,
      layerCloseMinLayers: Math.round(parseNum($('q-qc-layer').value, 5)),
      layerClosePct: parseNum($('q-qc-pct').value, 10)
    },
    params: { [mod]: { ...currentState.config.params[mod], [lotObj.key]: newLot } }
  };
  await patchConfig(patch, 'Pengaturan cepat disimpan!');
});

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
