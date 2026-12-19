'use strict';

let currentState = null;
let pollTimer = null;
let activePairId = (localStorage.getItem('zsx_active_pair') === 'BTCUSD') ? 'BTCUSD' : 'XAUUSD';
let fetchSeq = 0;

const $ = (id) => document.getElementById(id);

function showToast(message, type = 'info') {
  const container = $('toast-container');
  const el = document.createElement('div');
  el.className = `toast ${type}`;
  el.textContent = message;
  container.appendChild(el);
  setTimeout(() => el.remove(), 3400);
}

function fmtNum(val, decimals = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return '--';
  return n.toLocaleString('id-ID', {
    minimumFractionDigits: decimals,
    maximumFractionDigits: decimals
  });
}

function fmtTimeWIB(iso) {
  try {
    return new Date(iso).toLocaleTimeString('id-ID', {
      hour: '2-digit',
      minute: '2-digit',
      second: '2-digit',
      hour12: false
    });
  } catch {
    return '--:--';
  }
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
  if (!res.ok) {
    throw new Error(data.error || `HTTP ${res.status}`);
  }
  return data;
}

function showLoginView() {
  if (pollTimer) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
  $('app-view').classList.add('hidden');
  $('login-view').classList.remove('hidden');
  $('login-password').focus();
}

function showAppView() {
  $('login-view').classList.add('hidden');
  $('app-view').classList.remove('hidden');
  fetchState();
  if (!pollTimer) {
    pollTimer = setInterval(fetchState, 2500);
  }
}

function switchPair(pairId) {
  const next = pairId === 'BTCUSD' ? 'BTCUSD' : 'XAUUSD';
  if (next === activePairId) return;
  activePairId = next;
  try {
    localStorage.setItem('zsx_active_pair', activePairId);
  } catch {}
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
  } catch (err) {
    // Abaikan error sementara saat polling
  }
}

async function patchConfig(patch, toastText) {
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
    if (toastText) showToast(toastText, 'success');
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
        ? `[${reqPair}] Perintah CLOSE ALL dikirim! EA ${reqPair} akan menutup semua posisi & mengunci sistem.`
        : `[${reqPair}] Perintah RESET EQUITY GUARD dikirim ke MT5.`,
      type === 'CLOSE_ALL' ? 'warn' : 'success'
    );
  } catch (err) {
    showToast(err.message, 'danger');
  }
}

function summarizeActiveParams(cfg) {
  const gr = cfg.params.MOD_GILINGAN_RECOVERY;
  const zone = gr.useRsiZoneCap ? `Zona ${gr.rsiSellMin}-${gr.rsiBuyMax}` : `${gr.rsiBuyLevel}/${gr.rsiSellLevel}`;
  const pipsLock = gr.usePipsPartialLock ? ` • PipsLock +${gr.pipsPartialTrigger}p` : '';
  const reset = gr.useDebtResetGuard ? ` • Reset ${gr.maxRecoveryCutCycles}x` : '';
  return `Lot ${gr.baseLot} • M${gr.timeframeMinutes} Step ${gr.layerStepUSD} • RSI(${gr.rsiPeriod}) ${zone}${pipsLock}${reset}`;
}

function renderPairSwitcher(data) {
  const nav = $('pair-switcher');
  if (!nav) return;
  const pairs = data.pairs || [];
  nav.innerHTML = '';
  for (const p of pairs) {
    const isActive = p.id === (data.pairId || activePairId);
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `pair-tab ${isActive ? `active ${p.accent || 'gold'}` : ''}`;
    btn.setAttribute('aria-pressed', String(isActive));
    const plSign = p.floatingPL > 0 ? '+' : '';
    const plCls = p.floatingPL > 0 ? 'positive' : p.floatingPL < 0 ? 'negative' : '';
    const plTxt = p.online ? `${plSign}${fmtNum(p.floatingPL, 1)}` : (p.power ? 'SIAP' : 'OFF');
    btn.innerHTML = `
      <div class="pair-tab-top">
        <span class="pair-tab-name">${p.label}</span>
        <span class="pair-tab-status ${p.online ? 'online' : ''}">
          <span class="pair-tab-dot"></span>
          <span>${p.online ? 'LIVE' : 'WAIT'}</span>
        </span>
      </div>
      <div class="pair-tab-sub">${p.subLabel}</div>
      <div class="pair-tab-meta">
        <span>${p.openCount} POS</span>
        <span class="pair-tab-pl ${plCls}">${plTxt}</span>
      </div>
    `;
    btn.addEventListener('click', () => switchPair(p.id));
    nav.appendChild(btn);
  }
}

function renderDashboard(data) {
  const { pairId = activePairId, pairMeta, config: cfg, telemetry: tel, eaOnline, eaLastSeenSec, activityLog } = data;
  const currency = tel?.accountCurrency || 'USC';
  const pipScale = pairMeta?.pipScaleUSD || (pairId === 'BTCUSD' ? 1.0 : 0.1);

  // 0. Pair Switcher Tabs
  renderPairSwitcher(data);

  // 1. Connection Pill
  const pill = $('ea-conn-pill');
  pill.className = `conn-pill ${eaOnline ? 'online' : 'offline'}`;
  $('ea-conn-text').textContent = eaOnline
    ? `${pairId} ONLINE (${eaLastSeenSec}s)`
    : (tel ? `${pairId} OFFLINE (${eaLastSeenSec}s)` : `MENUNGGU ${pairId}...`);

  // 2. Telemetry
  $('tel-symbol').textContent = tel?.symbol || pairMeta?.defaultSymbol || (pairId === 'BTCUSD' ? 'BTCUSDm' : 'XAUUSDm');
  const scaleEl = $('tel-scale');
  if (scaleEl) scaleEl.textContent = `1p=${pipScale.toFixed(2)}`;
  $('tel-price').textContent = tel?.bid ? `${fmtNum(tel.bid, 2)} / ${fmtNum(tel.ask, 2)}` : '--';
  $('tel-spread').textContent = tel ? `SPREAD ${fmtNum(tel.spreadPoints, 1)} pts` : 'SPREAD -- pts';

  const closeAllBtn = $('btn-open-close-all');
  if (closeAllBtn) closeAllBtn.textContent = `CLOSE ALL ${pairId} & KUNCI (DARURAT)`;

  $('tel-balance').textContent = tel ? `${fmtNum(tel.balance, 2)} ${currency}` : '--';
  $('tel-equity').textContent = tel ? `Eq: ${fmtNum(tel.equity, 2)} ${currency}` : 'Eq: --';

  const fltEl = $('tel-floating');
  if (tel) {
    const sign = tel.floatingPL > 0 ? '+' : '';
    fltEl.textContent = `${sign}${fmtNum(tel.floatingPL, 2)} ${currency}`;
    fltEl.className = `metric-value ${tel.floatingPL > 0 ? 'positive' : tel.floatingPL < 0 ? 'negative' : ''}`;
    $('tel-dd').textContent = `DD: ${fmtNum(tel.drawdownPct, 2)}%`;
  } else {
    fltEl.textContent = '--';
    fltEl.className = 'metric-value';
    $('tel-dd').textContent = 'DD: 0.00%';
  }

  const totalOpen = tel ? (tel.openBuyCount + tel.openSellCount) : 0;
  $('tel-positions').textContent = `${totalOpen} POS`;
  $('tel-lots').textContent = tel
    ? `B:${tel.openBuyCount} (${fmtNum(tel.openBuyLots, 2)}) • S:${tel.openSellCount} • P:${tel.pendingCount}`
    : 'B: 0 • S: 0 • P: 0';

  const today = tel ? tel.todayProfit : 0;
  const todayEl = $('tel-today');
  todayEl.textContent = `${today >= 0 ? '+' : ''}${fmtNum(today, 2)} ${currency}`;
  todayEl.className = `metric-value ${today >= 0 ? 'positive' : 'negative'}`;

  const targetVal = cfg.dailyTarget.targetUSC || 1000;
  $('tel-target-sub').textContent = cfg.dailyTarget.enabled
    ? `Target: ${fmtNum(targetVal, 0)} ${currency}`
    : 'Target Harian: OFF';

  const pct = cfg.dailyTarget.enabled && targetVal > 0
    ? Math.max(0, Math.min(100, (today / targetVal) * 100))
    : 0;
  $('tel-target-pct').textContent = cfg.dailyTarget.enabled ? `${Math.round(pct)}%` : 'OFF';
  $('tel-target-bar').style.width = `${pct}%`;

  // 3. Alert: Equity Guard
  const guardTriggered = Boolean(tel?.equityGuardTriggered || tel?.state === 'EQUITY_GUARD');
  $('guard-alert').classList.toggle('hidden', !guardTriggered);
  if (guardTriggered) {
    $('guard-alert-reason').textContent = tel?.stateReason || 'Batas drawdown tercapai. EA terkunci.';
  }

  // 4. Active Algorithm Card (Single-Engine Fokus: ZS-X GILINGAN RECOVERY)
  $('active-mod-name').textContent = 'ZS-X GILINGAN RECOVERY';
  $('active-mod-summary').textContent = summarizeActiveParams(cfg);

  // 5. System Core Card
  const coreCard = $('core-card');
  const toggleBtn = $('power-toggle');
  toggleBtn.classList.toggle('on', cfg.power);
  toggleBtn.setAttribute('aria-checked', String(cfg.power));

  coreCard.classList.remove('online', 'safe-mode', 'locked-mode');
  if (guardTriggered || tel?.state === 'DAILY_LOSS' || (!cfg.power && cfg.stopMode === 'HARD_LOCK')) {
    coreCard.classList.add('locked-mode');
  } else if (!cfg.power || tel?.state === 'TARGET_HIT' || tel?.state === 'SCHEDULE_PAUSE' || tel?.state === 'SAFE_STOP') {
    coreCard.classList.add('safe-mode');
  } else {
    coreCard.classList.add('online');
  }

  if (guardTriggered) {
    $('core-status-title').textContent = 'LOCKED (GUARD)';
    $('core-status-sub').textContent = tel?.stateReason || 'Equity Guard aktif';
  } else if (tel?.state === 'DAILY_LOSS') {
    $('core-status-title').textContent = 'BATAS RUGI HARIAN';
    $('core-status-sub').textContent = tel.stateReason || 'Auto Close All & Stop sampai besok';
  } else if (!cfg.power) {
    $('core-status-title').textContent = cfg.stopMode === 'HARD_LOCK' ? 'KUNCI PENUH' : 'MODE AMAN';
    $('core-status-sub').textContent = cfg.stopMode === 'HARD_LOCK'
      ? 'Semua pending dihapus • Eksekusi dikunci instan'
      : (totalOpen > 0 ? `Mengawal ${totalOpen} posisi tersisa hingga TP` : 'Standby • 0 posisi terbuka');
  } else if (tel?.state === 'TARGET_HIT') {
    $('core-status-title').textContent = 'TARGET TERCAPAI';
    $('core-status-sub').textContent = tel.stateReason || 'Auto Mode Aman hingga besok';
  } else if (tel?.state === 'SCHEDULE_PAUSE') {
    $('core-status-title').textContent = 'JADWAL PAUSE';
    $('core-status-sub').textContent = tel.stateReason || 'Di luar jam aktif';
  } else {
    $('core-status-title').textContent = 'ONLINE';
    $('core-status-sub').textContent = tel?.stateReason || 'Siap menerima sinyal & mengelola order';
  }

  $('btn-mode-safe').classList.toggle('selected', cfg.stopMode === 'SAFE');
  $('btn-mode-lock').classList.toggle('selected', cfg.stopMode === 'HARD_LOCK');

  // 6. Automation Summaries
  $('sched-summary').textContent = cfg.schedule.enabled
    ? `AKTIF • ${cfg.schedule.startTime} – ${cfg.schedule.endTime} (UTC+${cfg.schedule.utcOffsetHours})`
    : 'NONAKTIF (24 JAM)';

  $('target-summary').textContent = cfg.dailyTarget.enabled
    ? `AKTIF • ${fmtNum(cfg.dailyTarget.targetUSC, 0)} ${currency} / HARI`
    : 'NONAKTIF';

  const ddTxt = cfg.equityGuard.enabled
    ? `DD ${cfg.equityGuard.maxDDPct}% (${cfg.equityGuard.usePeakEquityDD ? 'PeakEq' : 'Float'})`
    : 'DD OFF';
  const dlTxt = cfg.equityGuard.dailyLossEnabled
    ? `Rugi/Hari -${cfg.equityGuard.dailyLossPct}%`
    : 'Rugi/Hari OFF';
  $('guard-summary').textContent = (cfg.equityGuard.enabled || cfg.equityGuard.dailyLossEnabled)
    ? `AKTIF • ${ddTxt} • ${dlTxt}`
    : 'NONAKTIF (TIDAK DISARANKAN)';

  // 7. Activity Log
  const logEl = $('activity-log');
  logEl.innerHTML = '';
  for (const item of (activityLog || []).slice(0, 15)) {
    const row = document.createElement('div');
    row.className = `log-item ${item.level || 'info'}`;
    row.innerHTML = `<span class="log-time">${fmtTimeWIB(item.time)}</span><span class="log-msg"></span>`;
    row.querySelector('.log-msg').textContent = item.message;
    logEl.appendChild(row);
  }
}

/* ---------- MODALS ---------- */
function openModal(title, htmlContent, bindEvents) {
  $('modal-title').textContent = title;
  $('modal-body').innerHTML = htmlContent;
  $('modal-overlay').classList.remove('hidden');
  if (typeof bindEvents === 'function') bindEvents($('modal-body'));
}

function closeModal() {
  $('modal-overlay').classList.add('hidden');
}

function openTuneModal() {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const isBtc = pairId === 'BTCUSD';
  const pipHint = isBtc ? 'Skala BTCUSD: 1 Pip = 1.00 USD' : 'Skala XAUUSD: 1 Pip = 0.10 USD';
  const cfg = currentState.config;
  const gr = cfg.params.MOD_GILINGAN_RECOVERY;
  const currency = currentState.telemetry?.accountCurrency || 'USC';

  openModal(`TUNE [${pairId}] • GILINGAN RECOVERY`, `
    <form id="tune-form" class="modal-body">
      <div class="form-grid-2">
        <div>
          <label class="field-label">BASE LOT (LAYER 1)</label>
          <input type="number" step="any" min="0.01" max="50" class="input-dark" name="baseLot" value="${gr.baseLot}" required />
        </div>
        <div>
          <label class="field-label">TIMEFRAME RSI</label>
          <select class="select-dark" name="timeframeMinutes">
            ${[1, 5, 15, 30, 60, 240].map((tf) => `<option value="${tf}" ${gr.timeframeMinutes === tf ? 'selected' : ''}>${tf >= 60 ? 'H' + (tf / 60) : 'M' + tf}</option>`).join('')}
          </select>
        </div>
        <div>
          <label class="field-label">PERIODE RSI (DEFAULT 3)</label>
          <input type="number" step="1" min="2" max="100" class="input-dark" name="rsiPeriod" value="${gr.rsiPeriod}" required />
        </div>
        <div>
          <label class="field-label">LEVEL RSI BUY (&ge; 51)</label>
          <input type="number" step="any" min="1" max="99" class="input-dark" name="rsiBuyLevel" value="${gr.rsiBuyLevel}" required />
        </div>
        <div>
          <label class="field-label">LEVEL RSI SELL (&le; 49)</label>
          <input type="number" step="any" min="1" max="99" class="input-dark" name="rsiSellLevel" value="${gr.rsiSellLevel}" required />
        </div>
        <div>
          <label class="field-label">JARAK LAYER (USD${isBtc ? ', BTC cth: 60' : ', XAU cth: 0.55'})</label>
          <input type="number" step="any" min="0.05" max="10000" class="input-dark" name="layerStepUSD" value="${gr.layerStepUSD}" required />
        </div>
        <div>
          <label class="field-label">MULTIPLIER LOT (1.0=TETAP / &gt;1 MARTI)</label>
          <input type="number" step="any" min="1" max="3" class="input-dark" name="lotMultiplier" value="${gr.lotMultiplier}" required />
        </div>
        <div>
          <label class="field-label">MAX LAYER MENGGILING</label>
          <input type="number" step="1" min="1" max="30" class="input-dark" name="maxLayers" value="${gr.maxLayers}" required />
        </div>
        <div>
          <label class="field-label">BATAS AMAN MAX LOT (CAP REOPEN)</label>
          <input type="number" step="any" min="0.01" max="100" class="input-dark" name="maxLot" value="${gr.maxLot}" required />
        </div>
        <div>
          <label class="field-label">CUT LOSS JARAK STLH MAX LAYER (USD, 0=OFF)</label>
          <input type="number" step="any" min="0" max="10000" class="input-dark" name="cutLossStepUSD" value="${gr.cutLossStepUSD}" required />
        </div>
        <div>
          <label class="field-label">CUT LOSS UANG FLOATING (${currency}, 0=OFF)</label>
          <input type="number" step="any" min="0" max="100000000" class="input-dark" name="cutLossMoney" value="${gr.cutLossMoney}" required />
        </div>
        <div>
          <label class="field-label">TRIGGER RECOVERY -&gt; MUNCUL TP/SL+ (PIPS)</label>
          <input type="number" step="any" min="1" max="10000" class="input-dark" name="recoveryTriggerPips" value="${gr.recoveryTriggerPips}" required />
        </div>
        <div>
          <label class="field-label">TARGET TP BERSIH STLH REC (PIPS, 0=TRAIL)</label>
          <input type="number" step="any" min="0" max="10000" class="input-dark" name="tpPips" value="${gr.tpPips}" required />
        </div>
        <div>
          <label class="field-label">KUNCI SL+ MINIMAL DI ATAS REC (PIPS)</label>
          <input type="number" step="any" min="0.5" max="10000" class="input-dark" name="slPlusLockPips" value="${gr.slPlusLockPips}" required />
        </div>
        <div>
          <label class="field-label">TRAILING SL+ IKUT HARGA (PIPS, 0=OFF)</label>
          <input type="number" step="any" min="0" max="10000" class="input-dark" name="slPlusTrailPips" value="${gr.slPlusTrailPips}" required />
        </div>
        <div>
          <label class="field-label">BATAS ATAS BUY ANTI-PUCUK (RSI MAX)</label>
          <input type="number" step="any" min="52" max="99.9" class="input-dark" name="rsiBuyMax" value="${gr.rsiBuyMax}" required />
        </div>
        <div>
          <label class="field-label">BATAS BAWAH SELL ANTI-DASAR (RSI MIN)</label>
          <input type="number" step="any" min="0.1" max="48" class="input-dark" name="rsiSellMin" value="${gr.rsiSellMin}" required />
        </div>
        <div>
          <label class="field-label">BASKET TP UANG (${currency}, 0=OFF/PIPS)</label>
          <input type="number" step="any" min="0" max="100000000" class="input-dark" name="basketTpMoney" value="${gr.basketTpMoney}" required />
        </div>
        <div>
          <label class="field-label">KECEPATAN CANDLE NGEBUT (PIPS/10 DTK)</label>
          <input type="number" step="any" min="0.5" max="5000" class="input-dark" name="velocityPips10s" value="${gr.velocityPips10s}" required />
        </div>
        <div>
          <label class="field-label">SNAP-TP SAAT BALIK ARAH (PIPS)</label>
          <input type="number" step="any" min="0.5" max="5000" class="input-dark" name="reversalSnapPips" value="${gr.reversalSnapPips}" required />
        </div>
        <div>
          <label class="field-label">PERIODE EMA RECOVERY (OPSIONAL)</label>
          <input type="number" step="1" min="2" max="500" class="input-dark" name="recoveryEmaPeriod" value="${gr.recoveryEmaPeriod}" required />
        </div>
        <div>
          <label class="field-label">JARAK LAYER SAAT RECOVERY (USD)</label>
          <input type="number" step="any" min="0.05" max="10000" class="input-dark" name="recoveryStepUSD" value="${gr.recoveryStepUSD}" required />
        </div>
        <div>
          <label class="field-label">TRIGGER CICIL RECOVERY (% HUTANG)</label>
          <input type="number" step="any" min="10" max="95" class="input-dark" name="partialRecTriggerPct" value="${gr.partialRecTriggerPct}" required />
        </div>
        <div>
          <label class="field-label">KUNCI SL+ CICIL MINIMAL (% HUTANG)</label>
          <input type="number" step="any" min="5" max="90" class="input-dark" name="partialRecLockPct" value="${gr.partialRecLockPct}" required />
        </div>
        <div>
          <label class="field-label">MAX LAYER KHUSUS RECOVERY</label>
          <input type="number" step="1" min="1" max="30" class="input-dark" name="maxRecoveryLayers" value="${gr.maxRecoveryLayers}" required />
        </div>
        <div>
          <label class="field-label">JEDA WAJIB STLH CUT LOSS (DTK)</label>
          <input type="number" step="1" min="0" max="3600" class="input-dark" name="cutLossCooldownSec" value="${gr.cutLossCooldownSec}" required />
        </div>
        <div>
          <label class="field-label">MAX CUT LOSS BERUNTUN (KALI)</label>
          <input type="number" step="1" min="1" max="10" class="input-dark" name="maxConsecCutLoss" value="${gr.maxConsecCutLoss}" required />
        </div>
        <div>
          <label class="field-label">PAUSE BADAI PING-PONG (MENIT)</label>
          <input type="number" step="1" min="1" max="240" class="input-dark" name="whipsawPauseMin" value="${gr.whipsawPauseMin}" required />
        </div>
        <div>
          <label class="field-label">CICIL PIPS PASTI RECOVERY (PIPS)</label>
          <input type="number" step="any" min="1" max="10000" class="input-dark" name="pipsPartialTrigger" value="${gr.pipsPartialTrigger}" required />
        </div>
        <div>
          <label class="field-label">MAX CUT LOSS -&gt; RESET HUTANG (KALI)</label>
          <input type="number" step="1" min="1" max="20" class="input-dark" name="maxRecoveryCutCycles" value="${gr.maxRecoveryCutCycles}" required />
        </div>
        <div>
          <label class="field-label">JEDA SETELAH PROFIT (DTK)</label>
          <input type="number" step="1" min="0" max="300" class="input-dark" name="cooldownSec" value="${gr.cooldownSec}" required />
        </div>
        <div>
          <label class="field-label">MAX SPREAD GLOBAL (PTS)</label>
          <input type="number" step="1" min="0" max="50000" class="input-dark" name="maxSpreadPoints" value="${cfg.maxSpreadPoints}" required />
        </div>
      </div>
      <label class="toggle-row">
        <span>Reopen Cut Loss = Jumlah Total Lot Semua Layer Terbuka (cth: ${gr.maxLayers}x${gr.baseLot} = ${(gr.baseLot * gr.maxLayers).toFixed(2)} lot)</span>
        <input type="checkbox" name="reopenSameTotalLot" ${gr.reopenSameTotalLot ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #1 — Filter Tren EMA(${gr.recoveryEmaPeriod}) Khusus Saat Recovery (OFF = Murni RSI)</span>
        <input type="checkbox" name="useRecoveryEmaFilter" ${gr.useRecoveryEmaFilter ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #2 — Auto-Lebar Jarak Layer (${gr.recoveryStepUSD} USD) Saat Recovery (OFF = Tetap ${gr.layerStepUSD} USD)</span>
        <input type="checkbox" name="useRecoveryStep" ${gr.useRecoveryStep ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #3 — Batas Jenuh Anti-Pucuk / Anti-Dasar (BUY ${gr.rsiBuyLevel}–${gr.rsiBuyMax}, SELL ${gr.rsiSellMin}–${gr.rsiSellLevel})</span>
        <input type="checkbox" name="useRsiZoneCap" ${gr.useRsiZoneCap ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Booster #4 — Momentum Rider (Tahan TP saat Candle Ngebut &ge; ${gr.velocityPips10s}p/10dtk &rarr; Snap-TP saat Balik ${gr.reversalSnapPips}p)</span>
        <input type="checkbox" name="useMomentumRide" ${gr.useMomentumRide ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #5 — Kunci Cicil Recovery (Profit &ge; ${gr.partialRecTriggerPct}% Hutang &rarr; Pasang SL+ Kunci &ge; ${gr.partialRecLockPct}% &amp; Trailing!)</span>
        <input type="checkbox" name="usePartialRecLock" ${gr.usePartialRecLock ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #6 — Anti-Ledakan Lot Recovery (Max ${gr.maxRecoveryLayers} Layer saat Recovery + Auto-Kecilkan Lot saat Hutang Dicicil!)</span>
        <input type="checkbox" name="useRecoveryLayerCap" ${gr.useRecoveryLayerCap ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #7 — Anti-Ping-Pong (Jeda ${gr.cutLossCooldownSec} dtk stlh Cut Loss + ${gr.maxConsecCutLoss}x Cut Beruntun &rarr; Pause ${gr.whipsawPauseMin} mnt!)</span>
        <input type="checkbox" name="useAntiPingPong" ${gr.useAntiPingPong ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #8A — Cicil SL+ Pips Pasti Saat Recovery (Profit &ge; +${gr.pipsPartialTrigger}p &rarr; Kunci SL+ &amp; Trail, Anti MFE Hangus!)</span>
        <input type="checkbox" name="usePipsPartialLock" ${gr.usePipsPartialLock ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Pengaman #8B — Stop Balas Dendam (Setelah ${gr.maxRecoveryCutCycles}x Cut Loss dlm 1 Siklus &rarr; Reset Hutang &amp; Kembali Base Lot!)</span>
        <input type="checkbox" name="useDebtResetGuard" ${gr.useDebtResetGuard ? 'checked' : ''} />
      </label>
      <p class="helper-note">
        <strong>[${pairId} • ${pipHint}]</strong><br/>
        <strong>Pengaman #8A</strong> langsung mengunci SL+ begitu profit recovery menyentuh <strong>+${gr.pipsPartialTrigger} pips</strong> tanpa menunggu 50% hutang (anti profit MFE hangus!). Jika badai ekstrem tembus <strong>${gr.maxRecoveryCutCycles}x Cut Loss</strong> dalam 1 siklus, <strong>Pengaman #8B</strong> otomatis <strong>Reset Hutang</strong> &amp; kembali ke Base Lot.
      </p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TUNE</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#tune-form').onsubmit = async (ev) => {
      ev.preventDefault();
      const f = new FormData(ev.target);
      await patchConfig({
        maxSpreadPoints: Number(f.get('maxSpreadPoints')),
        params: {
          MOD_GILINGAN_RECOVERY: {
            baseLot: Number(f.get('baseLot')),
            timeframeMinutes: Number(f.get('timeframeMinutes')),
            rsiPeriod: Number(f.get('rsiPeriod')),
            rsiBuyLevel: Number(f.get('rsiBuyLevel')),
            rsiSellLevel: Number(f.get('rsiSellLevel')),
            layerStepUSD: Number(f.get('layerStepUSD')),
            lotMultiplier: Number(f.get('lotMultiplier')),
            maxLayers: Number(f.get('maxLayers')),
            maxLot: Number(f.get('maxLot')),
            cutLossStepUSD: Number(f.get('cutLossStepUSD')),
            cutLossMoney: Number(f.get('cutLossMoney')),
            reopenSameTotalLot: Boolean(f.get('reopenSameTotalLot')),
            recoveryTriggerPips: Number(f.get('recoveryTriggerPips')),
            tpPips: Number(f.get('tpPips')),
            slPlusLockPips: Number(f.get('slPlusLockPips')),
            slPlusTrailPips: Number(f.get('slPlusTrailPips')),
            cooldownSec: Number(f.get('cooldownSec')),
            useRecoveryEmaFilter: Boolean(f.get('useRecoveryEmaFilter')),
            recoveryEmaPeriod: Number(f.get('recoveryEmaPeriod')),
            useRecoveryStep: Boolean(f.get('useRecoveryStep')),
            recoveryStepUSD: Number(f.get('recoveryStepUSD')),
            useRsiZoneCap: Boolean(f.get('useRsiZoneCap')),
            rsiBuyMax: Number(f.get('rsiBuyMax')),
            rsiSellMin: Number(f.get('rsiSellMin')),
            basketTpMoney: Number(f.get('basketTpMoney')),
            useMomentumRide: Boolean(f.get('useMomentumRide')),
            velocityPips10s: Number(f.get('velocityPips10s')),
            reversalSnapPips: Number(f.get('reversalSnapPips')),
            usePartialRecLock: Boolean(f.get('usePartialRecLock')),
            partialRecTriggerPct: Number(f.get('partialRecTriggerPct')),
            partialRecLockPct: Number(f.get('partialRecLockPct')),
            useRecoveryLayerCap: Boolean(f.get('useRecoveryLayerCap')),
            maxRecoveryLayers: Number(f.get('maxRecoveryLayers')),
            useAntiPingPong: Boolean(f.get('useAntiPingPong')),
            cutLossCooldownSec: Number(f.get('cutLossCooldownSec')),
            maxConsecCutLoss: Number(f.get('maxConsecCutLoss')),
            whipsawPauseMin: Number(f.get('whipsawPauseMin')),
            usePipsPartialLock: Boolean(f.get('usePipsPartialLock')),
            pipsPartialTrigger: Number(f.get('pipsPartialTrigger')),
            useDebtResetGuard: Boolean(f.get('useDebtResetGuard')),
            maxRecoveryCutCycles: Number(f.get('maxRecoveryCutCycles'))
          }
        }
      }, `[${pairId}] Parameter ZS-X GILINGAN RECOVERY diperbarui!`);
      closeModal();
    };
  });
}

function openScheduleModal() {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const s = currentState.config.schedule;
  openModal(`JADWAL ON / OFF [${pairId}]`, `
    <form id="sched-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Filter Jam Trading (${pairId})</span>
        <input type="checkbox" name="enabled" ${s.enabled ? 'checked' : ''} />
      </label>
      <div class="form-grid-2">
        <div>
          <label class="field-label">JAM MULAI</label>
          <input type="time" class="input-dark" name="startTime" value="${s.startTime}" required />
        </div>
        <div>
          <label class="field-label">JAM SELESAI</label>
          <input type="time" class="input-dark" name="endTime" value="${s.endTime}" required />
        </div>
      </div>
      <div>
        <label class="field-label">ZONA WAKTU (UTC OFFSET)</label>
        <select class="select-dark" name="utcOffsetHours">
          <option value="7" ${s.utcOffsetHours === 7 ? 'selected' : ''}>WIB (UTC+7)</option>
          <option value="8" ${s.utcOffsetHours === 8 ? 'selected' : ''}>WITA (UTC+8)</option>
          <option value="9" ${s.utcOffsetHours === 9 ? 'selected' : ''}>WIT (UTC+9)</option>
          <option value="0" ${s.utcOffsetHours === 0 ? 'selected' : ''}>UTC+0</option>
        </select>
      </div>
      <p class="helper-note">Di luar jam aktif, EA <strong>${pairId}</strong> otomatis masuk <strong>Mode Aman (Kawal TP)</strong>: menghapus pending baru dan mengawal posisi tersisa hingga tutup.</p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN JADWAL</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#sched-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        schedule: {
          enabled: Boolean(f.get('enabled')),
          startTime: String(f.get('startTime')),
          endTime: String(f.get('endTime')),
          utcOffsetHours: Number(f.get('utcOffsetHours'))
        }
      }, `[${pairId}] Jadwal ON/OFF disimpan!`);
      closeModal();
    };
  });
}

function openTargetModal() {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const d = currentState.config.dailyTarget;
  const currency = currentState.telemetry?.accountCurrency || 'USC';
  openModal(`TARGET PROFIT HARIAN [${pairId}]`, `
    <form id="target-form" class="modal-body">
      <label class="toggle-row">
        <span>Auto Close All ${pairId} saat Target Tercapai</span>
        <input type="checkbox" name="enabled" ${d.enabled ? 'checked' : ''} />
      </label>
      <div>
        <label class="field-label">TARGET PROFIT (${currency})</label>
        <input type="number" step="any" min="10" class="input-dark" name="targetUSC" value="${d.targetUSC}" required />
      </div>
      <p class="helper-note">Begitu profit <strong>${pairId}</strong> hari ini menyentuh target, EA <strong>otomatis menutup SEMUA layer/posisi ${pairId}</strong> (pair lain tidak ikut terganggu), lalu berhenti hingga besok.</p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN TARGET</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#target-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        dailyTarget: {
          enabled: Boolean(f.get('enabled')),
          targetUSC: Number(f.get('targetUSC'))
        }
      }, `[${pairId}] Target profit harian disimpan!`);
      closeModal();
    };
  });
}

function openGuardModal() {
  if (!currentState) return;
  const pairId = currentState.pairId || activePairId;
  const eq = currentState.config.equityGuard;
  openModal(`EQUITY GUARD & DAILY LOSS [${pairId}]`, `
    <form id="guard-form" class="modal-body">
      <label class="toggle-row">
        <span>Aktifkan Equity Guard Max DD (${pairId})</span>
        <input type="checkbox" name="enabled" ${eq.enabled ? 'checked' : ''} />
      </label>
      <label class="toggle-row">
        <span>Hitung DD dari Puncak Equity / Peak-Equity (Tangkap Realized Loss Beruntun!)</span>
        <input type="checkbox" name="usePeakEquityDD" ${eq.usePeakEquityDD ? 'checked' : ''} />
      </label>
      <div class="form-grid-2">
        <div>
          <label class="field-label">BATAS MAX DRAWDOWN (%)</label>
          <input type="number" step="any" min="1" max="95" class="input-dark" name="maxDDPct" value="${eq.maxDDPct}" required />
        </div>
        <div>
          <label class="field-label">MAX RUGI HARIAN (%)</label>
          <input type="number" step="any" min="1" max="90" class="input-dark" name="dailyLossPct" value="${eq.dailyLossPct ?? 8}" required />
        </div>
      </div>
      <label class="toggle-row">
        <span>Aktifkan Batas Rugi Harian (Auto Close All, Reset Hutang &amp; Stop Besok!)</span>
        <input type="checkbox" name="dailyLossEnabled" ${eq.dailyLossEnabled !== false ? 'checked' : ''} />
      </label>
      <div>
        <label class="field-label">AKSI SAAT MAX DRAWDOWN TERCAPAI</label>
        <select class="select-dark" name="action">
          <option value="CLOSE_AND_LOCK" ${eq.action === 'CLOSE_AND_LOCK' ? 'selected' : ''}>Tutup Semua Posisi ${pairId} &amp; Kunci (Paling Aman)</option>
          <option value="HARD_LOCK_ONLY" ${eq.action === 'HARD_LOCK_ONLY' ? 'selected' : ''}>Hapus Pending &amp; Kunci ${pairId} (Tanpa Close)</option>
        </select>
      </div>
      <p class="helper-note">
        <strong>Proteksi Ganda Anti-MC (${pairId}):</strong><br/>
        &bull; <strong>Batas Rugi Harian (-${eq.dailyLossPct ?? 8}%):</strong> Jika total rugi hari ini (Realized + Floating) menyentuh batas, EA langsung tutup posisi <strong>${pairId}</strong>, <strong>reset hutang ke 0</strong>, lalu berhenti sampai besok.<br/>
        &bull; <strong>Peak-Equity DD:</strong> Dihitung khusus dari performa <strong>${pairId}</strong> sendiri (tidak ikut terganggu floating pair lain!), menangkap pendarahan cut-loss beruntun.
      </p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="submit" class="btn-primary-glow" style="margin-top:0;flex:1.4">SIMPAN PROTEKSI</button>
      </div>
    </form>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#guard-form').onsubmit = async (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      await patchConfig({
        equityGuard: {
          enabled: Boolean(f.get('enabled')),
          maxDDPct: Number(f.get('maxDDPct')),
          action: String(f.get('action')),
          dailyLossEnabled: Boolean(f.get('dailyLossEnabled')),
          dailyLossPct: Number(f.get('dailyLossPct')),
          usePeakEquityDD: Boolean(f.get('usePeakEquityDD'))
        }
      }, `[${pairId}] Pengaturan Equity Guard & Daily Loss disimpan!`);
      closeModal();
    };
  });
}

function openConnectModal() {
  const info = currentState?.connectionInfo || { serverUrl: window.location.origin, maskedApiKey: '****' };
  openModal('KONEKSI MT5 MASTER EA (MULTI-PAIR)', `
    <div class="modal-body">
      <div>
        <label class="field-label">URL UNTUK INPUT EA (InpServerUrl)</label>
        <div class="code-block">${info.serverUrl}</div>
      </div>
      <div>
        <label class="field-label">API KEY (InpApiKey — dari file .env)</label>
        <div class="code-block">${info.maskedApiKey}</div>
      </div>
      <div class="helper-note">
        <strong>Checklist Multi-Pair di MT5 (XAUUSD &amp; BTCUSD):</strong><br/>
        1. Buka <code>Tools &rarr; Options &rarr; Expert Advisors</code>.<br/>
        2. Centang <strong>Allow Algorithmic Trading</strong> &amp; <strong>Allow WebRequest for listed URL</strong>.<br/>
        3. Tambahkan URL <code>${info.serverUrl}</code> ke daftar.<br/>
        4. Pasang <code>ZSX_MasterEA.ex5</code> (v5.00 Fokus Gilingan Recovery) di chart <strong>XAUUSDm/c</strong> dan/atau <strong>BTCUSDm/c</strong> memakai URL &amp; API Key yang sama!
      </div>
      <button type="button" class="btn-cancel" id="m-cancel">TUTUP</button>
    </div>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
  });
}

function openCloseAllModal() {
  const pairId = currentState?.pairId || activePairId;
  const tel = currentState?.telemetry;
  const openPos = tel ? (tel.openBuyCount + tel.openSellCount) : 0;
  openModal(`KONFIRMASI DARURAT • CLOSE ALL ${pairId}`, `
    <div class="modal-body">
      <p class="helper-note" style="border:1px solid rgba(239,68,68,0.45);color:#fecaca;">
        Perintah ini akan <strong>menghapus semua pending order</strong>, <strong>menutup ${openPos} posisi aktif ${pairId}</strong> pada MT5 di harga market saat ini, dan mengunci System Core <strong>${pairId}</strong> ke <strong>KUNCI PENUH</strong> (pair lain tidak ikut ditutup).
      </p>
      <div class="modal-actions">
        <button type="button" class="btn-cancel" id="m-cancel">BATAL</button>
        <button type="button" class="btn-danger-solid" id="m-confirm-close">YA, CLOSE ALL ${pairId}</button>
      </div>
    </div>
  `, (body) => {
    body.querySelector('#m-cancel').onclick = closeModal;
    body.querySelector('#m-confirm-close').onclick = async () => {
      await sendCommand('CLOSE_ALL');
      closeModal();
    };
  });
}

/* ---------- EVENT BINDINGS ---------- */
$('login-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const pw = $('login-password').value;
  $('login-error').classList.add('hidden');
  $('login-btn').disabled = true;
  try {
    await apiFetch('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ password: pw })
    });
    $('login-password').value = '';
    showAppView();
  } catch (err) {
    $('login-error').textContent = err.message;
    $('login-error').classList.remove('hidden');
  } finally {
    $('login-btn').disabled = false;
  }
});

$('btn-logout').addEventListener('click', async () => {
  await apiFetch('/api/auth/logout', { method: 'POST' }).catch(() => {});
  showLoginView();
});

$('power-toggle').addEventListener('click', () => {
  if (!currentState) return;
  const nextPower = !currentState.config.power;
  patchConfig(
    { power: nextPower },
    nextPower
      ? 'System Core diaktifkan (ONLINE).'
      : `System Core dimatikan (${currentState.config.stopMode === 'HARD_LOCK' ? 'Kunci Penuh' : 'Mode Aman'}).`
  );
});

$('btn-mode-safe').addEventListener('click', () => {
  patchConfig({ stopMode: 'SAFE' }, 'Perilaku OFF diatur ke Mode Aman (Kawal TP).');
});

$('btn-mode-lock').addEventListener('click', () => {
  patchConfig({ stopMode: 'HARD_LOCK' }, 'Perilaku OFF diatur ke Kunci Penuh (Instan).');
});

$('btn-open-tune').addEventListener('click', openTuneModal);
$('btn-open-schedule').addEventListener('click', openScheduleModal);
$('btn-open-target').addEventListener('click', openTargetModal);
$('btn-open-guard').addEventListener('click', openGuardModal);
$('btn-open-connect').addEventListener('click', openConnectModal);
$('btn-open-close-all').addEventListener('click', openCloseAllModal);
$('btn-reset-guard').addEventListener('click', () => sendCommand('RESET_GUARD'));

$('modal-close-btn').addEventListener('click', closeModal);
$('modal-overlay').addEventListener('click', (e) => {
  if (e.target === $('modal-overlay')) closeModal();
});

// Boot
(async function init() {
  try {
    const auth = await apiFetch('/api/auth/me');
    if (auth.authenticated) showAppView();
    else showLoginView();
  } catch {
    showLoginView();
  }
})();
