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

function fmt(val, dec = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '--';
  return n.toFixed(dec);
}

function fmtSigned(val, dec = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '0.00';
  return `${n > 0 ? '+' : ''}${n.toFixed(dec)}`;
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
    throw new Error('Sesi berakhir.');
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
    showToast(type === 'CLOSE_ALL' ? `[${reqPair}] CLOSE ALL dikirim.` : `[${reqPair}] RESET GUARD dikirim.`, type === 'CLOSE_ALL' ? 'warn' : 'success');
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
  $('session-title').textContent = `SESSION · 24H · ${tzLabel}`;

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

  // Header & Pair Pills
  $('hdr-pair-label').textContent = `BY ZS-X · ${tel?.symbol || pairId}`;
  $('pill-xau').classList.toggle('active', pairId === 'XAUUSD');
  $('pill-btc').classList.toggle('active', pairId === 'BTCUSD');

  // Status Badge
  const stBtn = $('status-toggle-btn');
  const guardOn = Boolean(tel?.equityGuardTriggered || tel?.state === 'EQUITY_GUARD');
  stBtn.className = 'status-badge';
  if (guardOn) { stBtn.textContent = 'LOCKED'; stBtn.classList.add('locked'); }
  else if (!cfg.power) {
    stBtn.textContent = cfg.stopMode === 'HARD_LOCK' ? 'LOCKED' : 'SAFE STOP';
    stBtn.classList.add(cfg.stopMode === 'HARD_LOCK' ? 'locked' : 'paused');
  } else if (!eaOnline) {
    stBtn.textContent = 'WAITING';
    stBtn.classList.add('offline');
  } else {
    stBtn.textContent = 'RUNNING';
    stBtn.classList.add('running');
  }

  // Guard alert
  $('guard-alert').classList.toggle('hidden', !guardOn);
  if (guardOn) $('guard-alert-reason').textContent = tel?.stateReason || 'Batas Max DD tercapai.';

  // Spread & Diagnostic Banner (deteksi otomatis EA lama / spread tinggi / switch engine)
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
      diagTxt.textContent = `MENUNGGU SWITCH KE ${cfg.targetModule === 'MOD_STOP_BREAKOUT' ? 'BUY/SELL STOP' : 'GILINGAN RECOVERY'}`;
    } else {
      diagEl.className = 'diag-banner hidden';
    }
  }

  // Today P/L & Equity Curve
  const todayPL = tel ? Number(tel.todayProfit || 0) : 0;
  const bal = tel ? Number(tel.balance || 0) : 0;
  const startBal = tel && tel.startBalance > 0 ? Number(tel.startBalance) : (bal || 1);
  const todayPct = startBal > 0 ? (todayPL / startBal) * 100 : 0;
  const plEl = $('val-today-pl');
  const pctEl = $('val-today-pct');
  plEl.textContent = fmtSigned(todayPL, 2);
  plEl.className = `big-num ${todayPL > 0 ? 'pos' : (todayPL < 0 ? 'neg' : 'neutral')}`;
  pctEl.textContent = `${todayPct > 0 ? '+' : ''}${todayPct.toFixed(2)}%`;
  pctEl.className = `sub-num ${todayPct > 0 ? 'pos' : (todayPct < 0 ? 'neg' : 'neutral')}`;
  renderEquityCurve(equityCurve);

  // Balance / Equity / Floating
  $('val-balance').textContent = tel ? fmt(tel.balance, 2) : '--';
  $('val-equity').textContent = tel ? fmt(tel.equity, 2) : '--';
  const flt = tel ? Number(tel.floatingPL || 0) : 0;
  const fltEl = $('val-floating');
  fltEl.textContent = fmtSigned(flt, 2);
  fltEl.className = `med-num ${flt > 0 ? 'pos' : (flt < 0 ? 'neg' : 'neutral')}`;

  // Risk Guard
  const dd = tel ? Number(tel.drawdownPct || 0) : 0;
  const maxDD = Number(cfg.equityGuard?.maxDDPct || 25);
  const egOn = Boolean(cfg.equityGuard?.enabled);
  $('val-dd-text').textContent = `${dd.toFixed(1)}% / ${egOn ? `${maxDD}%` : 'OFF'}`;
  renderDdBars(dd, maxDD, egOn);
  const lotLabel = activeMod === 'MOD_STOP_BREAKOUT'
    ? `Fixed · ${fmt(cfg.params.MOD_STOP_BREAKOUT.lotSize, 2)} lot`
    : `Split · ${fmt(cfg.params.MOD_GILINGAN_RECOVERY.baseLot, 2)} lot`;
  $('val-risk-trade').textContent = lotLabel;

  // All-Time Gain
  const allPL = tel ? Number(tel.allTimeProfit || 0) : 0;
  const allPct = startBal > 0 ? (allPL / startBal) * 100 : 0;
  const allTrades = tel ? Number(tel.allTimeTrades || 0) : 0;
  const allWins = tel ? Number(tel.allTimeWins || 0) : 0;
  const allWR = allTrades > 0 ? Math.round((allWins / allTrades) * 100) : 0;
  const allEl = $('val-all-pl');
  const allPctEl = $('val-all-pct');
  allEl.textContent = fmtSigned(allPL, 2);
  allEl.className = `big-num ${allPL > 0 ? 'pos' : (allPL < 0 ? 'neg' : 'neutral')}`;
  allPctEl.textContent = `${allPct > 0 ? '+' : ''}${allPct.toFixed(2)}% from start balance`;
  allPctEl.className = `sub-num ${allPct > 0 ? 'pos' : (allPct < 0 ? 'neg' : 'neutral')}`;
  $('val-all-meta').textContent = `Since ${tel?.startDate || '--'} · ${allTrades} trades · win ${allWR}%`;

  // Session 24H
  renderSessionBars(cfg.schedule);

  // Order Engine
  const isStopMod = activeMod === 'MOD_STOP_BREAKOUT';
  $('engine-title').textContent = isStopMod ? 'ORDER ENGINE · BUY/SELL STOP' : 'ORDER ENGINE · GILINGAN SPLIT';
  $('pending-grid').classList.toggle('hidden', !isStopMod);
  if (isStopMod) {
    const bs = Number(tel?.buyStopPrice || 0);
    const ss = Number(tel?.sellStopPrice || 0);
    const bsEl = $('val-buy-stop');
    const ssEl = $('val-sell-stop');
    bsEl.textContent = bs > 0 ? fmt(bs, 2) : '-';
    bsEl.className = `pending-price ${bs > 0 ? 'armed' : ''}`;
    ssEl.textContent = ss > 0 ? fmt(ss, 2) : '-';
    ssEl.className = `pending-price ${ss > 0 ? 'armed' : ''}`;
  }

  const posWrap = $('active-pos-list');
  const posArr = Array.isArray(tel?.activePositions) ? tel.activePositions : [];
  if (posArr.length === 0) {
    posWrap.innerHTML = `<div class="pos-strip empty"><span>NO ACTIVE POSITION</span><span>0.00</span></div>`;
  } else {
    posWrap.innerHTML = posArr.map((p) => {
      const arrow = p.side === 'BUY' ? '▲' : '▼';
      const pCls = p.profit > 0 ? 'pos' : (p.profit < 0 ? 'neg' : 'neutral');
      return `<div class="pos-strip"><span>${arrow} ${p.side} ${fmt(p.lot, 2)} @ ${fmt(p.price, 2)}</span><span class="${pCls}">${fmtSigned(p.profit, 2)}</span></div>`;
    }).join('');
  }

  // Performance Today
  const tTrades = tel ? Number(tel.todayTrades || 0) : 0;
  const tWins = tel ? Number(tel.todayWins || 0) : 0;
  const tWR = tTrades > 0 ? Math.round((tWins / tTrades) * 100) : 0;
  $('val-today-trades').textContent = String(tTrades);
  $('val-today-wr').textContent = `${tWR}%`;
  const cd = tel ? Number(tel.cooldownLeftSec || 0) : 0;
  const cdEl = $('val-cooldown');
  cdEl.textContent = cd > 0 ? `${cd}s` : 'READY';
  cdEl.className = `med-num ${cd > 0 ? 'coral' : 'mint'}`;

  // Connection footer
  const conn = $('conn-status');
  conn.className = `conn-text ${eaOnline ? 'online' : ''}`;
  conn.innerHTML = `<span class="conn-dot"></span>${eaOnline ? `MT5 LIVE (${eaLastSeenSec}s)` : (tel ? `OFFLINE (${eaLastSeenSec}s)` : 'WAITING MT5')}`;
}

/* ---------- MODALS ---------- */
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
  const gr = cfg.params.MOD_GILINGAN_RECOVERY;

  const renderTab = (tab) => {
    const tabsHtml = `
      <div class="modal-tabs">
        <button type="button" class="m-tab ${tab === 'engine' ? 'active' : ''}" data-t="engine">STOP ENGINE</button>
        <button type="button" class="m-tab ${tab === 'giling' ? 'active' : ''}" data-t="giling">RECOVERY</button>
        <button type="button" class="m-tab ${tab === 'guard' ? 'active' : ''}" data-t="guard">RISK/JAM</button>
      </div>
    `;

    let bodyHtml = '';
    if (tab === 'engine') {
      bodyHtml = `
        <form id="f-engine" class="modal-body" style="padding:0">
          <label class="toggle-row">
            <span>Gunakan Engine BUY/SELL STOP sebagai Utama</span>
            <input type="checkbox" name="useStop" ${cfg.targetModule === 'MOD_STOP_BREAKOUT' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">FIXED LOT</label><input type="number" step="any" min="0.01" class="input-hud" name="lotSize" value="${sb.lotSize}" required /></div>
            <div><label class="field-label">OFFSET (PIPS)</label><input type="number" step="any" min="1" class="input-hud" name="entryOffsetPips" value="${sb.entryOffsetPips}" required /></div>
            <div><label class="field-label">STOP LOSS (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="stopLossPips" value="${sb.stopLossPips}" required /></div>
            <div><label class="field-label">TAKE PROFIT (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="takeProfitPips" value="${sb.takeProfitPips}" required /></div>
            <div><label class="field-label">TRAIL START (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStartPips" value="${sb.trailStartPips}" required /></div>
            <div><label class="field-label">BE LOCK (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="beLockPips" value="${sb.beLockPips}" required /></div>
            <div><label class="field-label">TRAIL STEP (PIPS)</label><input type="number" step="any" min="0" class="input-hud" name="trailStepPips" value="${sb.trailStepPips}" required /></div>
            <div><label class="field-label">COOLDOWN (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="cooldownSec" value="${sb.cooldownSec}" required /></div>
            <div><label class="field-label">MAX TRADE/HARI (0=∞)</label><input type="number" step="1" min="0" class="input-hud" name="maxTradesPerDay" value="${sb.maxTradesPerDay}" required /></div>
            <div><label class="field-label">AUTO EXPIRE (DTK)</label><input type="number" step="1" min="0" class="input-hud" name="maxPendingAgeSec" value="${sb.maxPendingAgeSec}" required /></div>
          </div>
          <label class="toggle-row"><span>OCO (Hapus Pending Lawan Otomatis)</span><input type="checkbox" name="ocoEnabled" ${sb.ocoEnabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Smart Pending Trailing (Ikuti Harga)</span><input type="checkbox" name="followPrice" ${sb.followPrice ? 'checked' : ''} /></label>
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
            <span>Gunakan GILINGAN RECOVERY sebagai Utama</span>
            <input type="checkbox" name="useGil" ${cfg.targetModule === 'MOD_GILINGAN_RECOVERY' ? 'checked' : ''} />
          </label>
          <div class="form-grid-2">
            <div><label class="field-label">BASE LOT</label><input type="number" step="any" min="0.01" class="input-hud" name="baseLot" value="${gr.baseLot}" required /></div>
            <div><label class="field-label">TF RSI (MENIT)</label><select class="select-hud" name="timeframeMinutes">${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${gr.timeframeMinutes === tf ? 'selected' : ''}>M${tf}</option>`).join('')}</select></div>
            <div><label class="field-label">RSI PERIOD</label><input type="number" step="1" min="2" class="input-hud" name="rsiPeriod" value="${gr.rsiPeriod}" required /></div>
            <div><label class="field-label">MAX LAYER</label><input type="number" step="1" min="1" class="input-hud" name="maxLayers" value="${gr.maxLayers}" required /></div>
            <div><label class="field-label">RSI BUY (&ge;)</label><input type="number" step="any" class="input-hud" name="rsiBuyLevel" value="${gr.rsiBuyLevel}" required /></div>
            <div><label class="field-label">RSI SELL (&le;)</label><input type="number" step="any" class="input-hud" name="rsiSellLevel" value="${gr.rsiSellLevel}" required /></div>
            <div><label class="field-label">STEP NORMAL (USD)</label><input type="number" step="any" class="input-hud" name="layerStepUSD" value="${gr.layerStepUSD}" required /></div>
            <div><label class="field-label">STEP REC (USD)</label><input type="number" step="any" class="input-hud" name="recoveryLayerStepUSD" value="${gr.recoveryLayerStepUSD}" required /></div>
            <div><label class="field-label">MAX LOT</label><input type="number" step="any" class="input-hud" name="maxLot" value="${gr.maxLot}" required /></div>
            <div><label class="field-label">CUT LOSS (USD)</label><input type="number" step="any" class="input-hud" name="cutLossStepUSD" value="${gr.cutLossStepUSD}" required /></div>
            <div><label class="field-label">TRIG REC (PIPS)</label><input type="number" step="any" class="input-hud" name="recoveryTriggerPips" value="${gr.recoveryTriggerPips}" required /></div>
            <div><label class="field-label">TP BERSIH (PIPS)</label><input type="number" step="any" class="input-hud" name="tpPips" value="${gr.tpPips}" required /></div>
            <div><label class="field-label">SL+ LOCK (PIPS)</label><input type="number" step="any" class="input-hud" name="slPlusLockPips" value="${gr.slPlusLockPips}" required /></div>
            <div><label class="field-label">SL+ TRAIL (PIPS)</label><input type="number" step="any" class="input-hud" name="slPlusTrailPips" value="${gr.slPlusTrailPips}" required /></div>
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
            <div><label class="field-label">MAX SPREAD (PTS · BTC:6000)</label><input type="number" step="1" min="0" class="input-hud" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required /></div>
            <div><label class="field-label">TARGET HARIAN</label><input type="number" step="any" min="10" class="input-hud" name="targetUSC" value="${cfg.dailyTarget.targetUSC}" required /></div>
            <div><label class="field-label">MAX DD GUARD (%)</label><input type="number" step="any" min="1" max="95" class="input-hud" name="maxDDPct" value="${cfg.equityGuard.maxDDPct}" required /></div>
            <div><label class="field-label">AKSI GUARD</label><select class="select-hud" name="action"><option value="CLOSE_AND_LOCK" ${cfg.equityGuard.action === 'CLOSE_AND_LOCK' ? 'selected' : ''}>CLOSE &amp; LOCK</option><option value="HARD_LOCK_ONLY" ${cfg.equityGuard.action === 'HARD_LOCK_ONLY' ? 'selected' : ''}>LOCK ONLY</option></select></div>
            <div><label class="field-label">JAM MULAI</label><input type="time" class="input-hud" name="startTime" value="${cfg.schedule.startTime}" required /></div>
            <div><label class="field-label">JAM SELESAI</label><input type="time" class="input-hud" name="endTime" value="${cfg.schedule.endTime}" required /></div>
          </div>
          <label class="toggle-row"><span>Aktifkan Risk Guard (Max DD)</span><input type="checkbox" name="guardOn" ${cfg.equityGuard.enabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Aktifkan Target Profit Harian</span><input type="checkbox" name="targetOn" ${cfg.dailyTarget.enabled ? 'checked' : ''} /></label>
          <label class="toggle-row"><span>Aktifkan Filter Jadwal Session</span><input type="checkbox" name="schedOn" ${cfg.schedule.enabled ? 'checked' : ''} /></label>
          <div class="modal-actions">
            <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
            <button type="submit" class="btn-hud primary">SIMPAN</button>
          </div>
        </form>
      `;
    }

    openModal(`SETTINGS · ${pairId}`, tabsHtml + bodyHtml, (body) => {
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
                lotSize: parseNum(f.get('lotSize'), sb.lotSize),
                entryOffsetPips: parseNum(f.get('entryOffsetPips'), sb.entryOffsetPips),
                stopLossPips: parseNum(f.get('stopLossPips'), sb.stopLossPips),
                takeProfitPips: parseNum(f.get('takeProfitPips'), sb.takeProfitPips),
                trailStartPips: parseNum(f.get('trailStartPips'), sb.trailStartPips),
                beLockPips: parseNum(f.get('beLockPips'), sb.beLockPips),
                trailStepPips: parseNum(f.get('trailStepPips'), sb.trailStepPips),
                cooldownSec: Math.round(parseNum(f.get('cooldownSec'), sb.cooldownSec)),
                maxTradesPerDay: Math.round(parseNum(f.get('maxTradesPerDay'), sb.maxTradesPerDay)),
                maxPendingAgeSec: Math.round(parseNum(f.get('maxPendingAgeSec'), sb.maxPendingAgeSec)),
                ocoEnabled: Boolean(f.get('ocoEnabled')),
                followPrice: Boolean(f.get('followPrice'))
              }
            }
          };
          if (f.get('useStop')) patch.targetModule = 'MOD_STOP_BREAKOUT';
          await patchConfig(patch, `[${pairId}] Order Engine disimpan!`);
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
          await patchConfig(patch, `[${pairId}] Gilingan Recovery disimpan!`);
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
            dailyTarget: { enabled: Boolean(f.get('targetOn')), targetUSC: parseNum(f.get('targetUSC'), cfg.dailyTarget.targetUSC) },
            equityGuard: { enabled: Boolean(f.get('guardOn')), maxDDPct: parseNum(f.get('maxDDPct'), cfg.equityGuard.maxDDPct), action: String(f.get('action')) },
            schedule: { enabled: Boolean(f.get('schedOn')), startTime: String(f.get('startTime')), endTime: String(f.get('endTime')), utcOffsetHours: cfg.schedule.utcOffsetHours }
          }, `[${pairId}] Risk & Jadwal disimpan!`);
          closeModal();
        };
      }
    });
  };

  renderTab(initialTab);
}

function openConnectModal() {
  const info = currentState?.connectionInfo || { serverUrl: window.location.origin, maskedApiKey: '****' };
  openModal('MT5 SYNC CONFIG', `
    <div><label class="field-label">InpServerUrl</label><div class="code-block">${info.serverUrl}</div></div>
    <div><label class="field-label">InpApiKey</label><div class="code-block">${info.maskedApiKey}</div></div>
    <p class="helper-note">Pastikan URL di atas sudah ditambahkan ke <strong>Tools → Options → Expert Advisors → Allow WebRequest</strong> di MT5. Gunakan EA <strong>ZSX_MasterEA.ex5 v6.00</strong>.</p>
    <button type="button" class="btn-hud" id="m-cancel">TUTUP</button>
  `, (b) => { b.querySelector('#m-cancel').onclick = closeModal; });
}

function openCloseAllModal() {
  const pairId = currentState?.pairId || activePairId;
  openModal(`CLOSE ALL · ${pairId}`, `
    <p class="helper-note" style="border-color:rgba(255,127,107,0.5);color:#ffd5cf;">
      Hapus semua pending order (Buy Stop / Sell Stop), tutup semua posisi aktif <strong>${pairId}</strong>, dan kunci EA ke status LOCKED.
    </p>
    <div class="modal-actions">
      <button type="button" class="btn-hud" id="m-cancel">BATAL</button>
      <button type="button" class="btn-hud danger" id="m-confirm">CLOSE ALL ${pairId}</button>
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

$('pill-xau').addEventListener('click', () => switchPair('XAUUSD'));
$('pill-btc').addEventListener('click', () => switchPair('BTCUSD'));
$('status-toggle-btn').addEventListener('click', () => {
  if (!currentState) return;
  const next = !currentState.config.power;
  patchConfig({ power: next }, next ? 'EA RUNNING' : 'EA SAFE STOP');
});
$('btn-open-settings').addEventListener('click', () => openSettingsModal('engine'));
$('btn-open-close-all').addEventListener('click', openCloseAllModal);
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
